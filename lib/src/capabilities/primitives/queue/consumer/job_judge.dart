// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:engine/kit.dart' as kit;
import 'package:engine/services.dart' show QueueBuried, QueueParked, QueueSettlement;

import '../../../../process/logging/logger.dart';
import '../../../../types/models/json_model.dart';
import '../../../shared/job_seal.dart';
import '../brokers/broker.dart';
import '../declaration/job_retry.dart';
import '../job/envelope.dart';
import '../job/job_id.dart';
import '../job/job_interruption.dart';
import '../job/queue_message.dart';
import '../queue_client.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The rules that decide what becomes of a message of one queue: whether it
/// can be read, whether its rate limit lets it run now, and how it ends when
/// its handler throws.
///
/// The consumer runs a loop, fills its slots and keeps leases, and none of
/// that depends on why a job is retried, parked or buried. The engine takes
/// each decision whole, with the line it is logged with; this runs the code
/// of the project it needs, the model and the `retryWhen`, and the consumer
/// only applies what it answers.
///
/// [read] decodes a delivery, or answers `null` for one to bury as
/// unreadable; [unopened] answers the end of one sealed under a key this
/// instance does not hold yet; [throttled] answers the parking of a job
/// over its rate limit, and whether the whole queue waits with it;
/// [failed] answers the end of a job whose handler threw, retried,
/// snoozed, discarded or out of attempts, and logs it.
///
/// `Worker` builds one for its queue.
///
/// ```dart
/// final judge = JobJudge(queue);
/// final message = judge.read(delivery);
/// final settlement = judge.failed(message!, error, stackTrace);
/// ```
final class JobJudge<T extends JsonModel> {
  /// The rules of [queue], whose retry policy is read once the queue is
  /// sealed.
  JobJudge(this.queue) : _retry = queue.retryPolicy;

  /// The queue whose messages are judged.
  final QueueClient<T> queue;

  /// How a failed job of [queue] is tried again.
  final JobRetry _retry;

  /// The message [delivery] carries, or `null` when it is not a job of this
  /// queue: not an envelope, or data its model refuses.
  ///
  /// Its attempt adds the redeliveries the broker counted to the attempt
  /// the envelope carries, so that a job that brings an instance down every
  /// time still runs out of attempts.
  ///
  /// Throws the [UnknownSealKey] the model throws for a job sealed under a
  /// key this instance does not hold, which [unopened] settles: the job is
  /// not unreadable, this instance is only behind the one that sealed it.
  QueueMessage<T>? read(ReceivedMessage delivery) {
    try {
      final envelope = Envelope.decode(delivery.body);
      return QueueMessage(
        id: JobId<T>.trusted(envelope.id),
        data: Models.read<T>(envelope.data! as Map<String, Object?>),
        attempt: envelope.attempt + delivery.redeliveries,
      );
    } on UnknownSealKey {
      rethrow;
    } on Object {
      return null;
    }
  }

  /// The settlement of [delivery], whose job [read] refused with [error]
  /// since it is sealed under a key this instance does not hold, logged.
  ///
  /// The engine parks the job at the next attempt for a wait long enough
  /// for a rolling deployment to add the key, and buries it once its
  /// attempts are spent: the key is not coming.
  QueueSettlement unopened(ReceivedMessage delivery, UnknownSealKey error) {
    final attempt = Envelope.decode(delivery.body).attempt + delivery.redeliveries;
    return _settled(
      kit.JobUnopenedCase(chosen: _chosen(error, attempt)),
      attempt,
      {'queue': queue.name, 'attempt': attempt},
    ).settlement;
  }

  /// The holding back of [message] when it is over the rate limit of the
  /// queue, or `null` when it may run.
  ///
  /// A queue without a limit answers without a call to Valkey. A limit
  /// that cannot be read, Valkey out of reach for instance, parks the job
  /// at the same attempt and holds the whole queue, with a warning: the
  /// job did not run, so an outage of the limiter must not burn its
  /// attempts and bury it, nor let it run past a limit nobody could count.
  ///
  /// The whole queue also waits with the job when every job counts in one
  /// bucket: the next job received would be held back the same way.
  Future<Throttle?> throttled(QueueMessage<T> message) async {
    final fields = {'queue': queue.name, 'job': message.id.value};
    final Duration? wait;
    try {
      wait = await queue.rateLimitOf?.waitFor(message.data);
    } on Object catch (error) {
      final ended = _settled(
        const kit.JobLimitUnreadableCase(),
        message.attempt,
        {...fields, 'reason': '${error.runtimeType}'},
      );
      return Throttle(ended.settlement as QueueParked, holdsQueue: ended.isHoldingQueue);
    }
    if (wait == null) return null;
    final ended = _settled(
      kit.JobThrottledCase(wait, isOneBucket: queue.rateLimitOf!.sharesOneBucket),
      message.attempt,
      fields,
    );
    return Throttle(ended.settlement as QueueParked, holdsQueue: ended.isHoldingQueue);
  }

  /// The settlement of [message] after its handler threw [error], logged.
  ///
  /// A `JobDiscarded` buries the job at once and a `JobSnoozed` parks it at
  /// the same attempt; any other error parks it at the next attempt for the
  /// retry wait, or buries it once its attempts are spent.
  QueueSettlement failed(
    QueueMessage<T> message,
    Object error,
    StackTrace stackTrace,
  ) {
    final fields = {
      'queue': queue.name,
      'job': message.id.value,
      'attempt': message.attempt,
    };
    return switch (error) {
      JobDiscarded(:final reason) => _settled(
        const kit.JobDiscardedCase(),
        message.attempt,
        {...fields, 'reason': reason},
      ).settlement,
      JobSnoozed(:final delay) => _settled(kit.JobSnoozedCase(delay), message.attempt, fields).settlement,
      _ => _settled(
        kit.JobFailedCase(chosen: _chosen(error, message.attempt)),
        message.attempt,
        {...fields, 'reason': '${error.runtimeType}'},
        error: error,
        stackTrace: stackTrace,
      ).settlement,
    };
  }

  /// The verdict of the engine on a job in [jobCase] at [attempt], logged
  /// with [fields] as the engine says, and [error] with [stackTrace] on a
  /// line of error.
  _Ended _settled(
    kit.JobCase jobCase,
    int attempt,
    Map<String, Object?> fields, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    final verdict = kit.jobVerdict(
      jobCase,
      attempt: attempt,
      retries: _retry.retries,
      first: _retry.first,
      max: _retry.max,
    );
    final settlement = verdict.isParked ? QueueParked(verdict.attempt, verdict.delay) : QueueBuried(verdict.reason);
    if (verdict.line case final line?) {
      final logged = {...fields, if (line.isWithWait) 'retry_in_ms': verdict.delay.inMilliseconds};
      if (line.severity == 'error') {
        final isFailure = jobCase is kit.JobFailedCase;
        _log.error(
          line.message,
          fields: isFailure ? (Map.of(logged)..remove('reason')) : logged,
          error: error,
          stackTrace: stackTrace,
        );
      } else {
        _log.warning(line.message, fields: logged);
      }
    }
    return _Ended(settlement, isHoldingQueue: verdict.isHoldingQueue);
  }

  /// The wait the `retryWhen` of the project chooses before a job that
  /// failed [attempt] with [error] is tried again, or `null` for the
  /// doubled wait of the engine.
  ///
  /// The `retryWhen` runs here, on the loop of the queue: one that throws
  /// would leave the error unhandled, which ends the isolate and with it
  /// the server, and the message would only come back once its lease ran
  /// out. Its error is logged instead, and the doubled wait applies.
  Duration? _chosen(Object error, int attempt) {
    try {
      return _retry.chosenAfter(error, attempt);
    } on Object catch (failure, stackTrace) {
      _log.error(
        'retry wait failed, the doubled wait is kept',
        fields: {'queue': queue.name, 'attempt': attempt},
        error: failure,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}

/// A settlement and whether the queue waits with it, as `JobJudge` reads
/// a verdict of the engine.
final class _Ended {
  /// The [settlement], the queue waiting with it when [isHoldingQueue].
  const _Ended(this.settlement, {required this.isHoldingQueue});

  /// How the job is settled.
  final QueueSettlement settlement;

  /// Whether the queue receives nothing more until the parking is over.
  final bool isHoldingQueue;
}

/// A job its rate limit holds back: how it is settled, and whether the
/// whole queue waits with it.
///
/// `JobJudge.throttled` answers one, and the consumer parks the job, then
/// stops receiving for the wait of the parking when [holdsQueue].
///
/// ```dart
/// if (await judge.throttled(message) case final throttle?) {
///   await throttle.parking.apply(delivery, actions);
/// }
/// ```
final class Throttle {
  /// The holding back of a job settled by [parking], the whole queue
  /// waiting with it when [holdsQueue].
  const Throttle(this.parking, {required this.holdsQueue});

  /// The parking of the job at the same attempt, for the wait until the
  /// limit comes back.
  final QueueParked parking;

  /// Whether the queue receives nothing more until [parking] is over.
  final bool holdsQueue;
}
