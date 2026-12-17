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

import 'dart:convert';

import 'package:engine/services.dart' show QueueSendingHandle;

import '../../../../../clients/postgres/database/database.dart';
import '../../../../../process/policy/policy.dart';
import '../../job/envelope.dart';
import '../delayed/postgres_delayed_jobs.dart';
import '../departure.dart';
import '../host/sending_host.dart';
import '../outgoing_job.dart';

/// The jobs pushed inside a transaction, held in Postgres until it commits.
///
/// A job pushed to the broker from inside `Database.transaction` is
/// out before the transaction ends. If the transaction rolls back, the job
/// still runs, about rows that do not exist; if the job runs before the
/// commit, it does not see them yet. Writing the job in the same
/// transaction ties it to the rows: it exists exactly when they do.
///
/// [write] inserts the job in `__queue_outbox__`, inside the caller's
/// transaction. A loop of the engine on each instance, [relay], takes the
/// committed rows, sends each job through its gate, publishes it or parks
/// it in `DelayedJobs` for what is left of its delay, and deletes the rows
/// of the jobs that left, all in one transaction. A job parked in
/// `__queue_delayed__` is written by that same transaction, so it leaves
/// the outbox for the delayed jobs exactly once.
///
/// Nothing to call. `QueueClient.push` writes here on its own when a
/// transaction is open, and publishes at once otherwise.
///
/// ```dart
/// await Database.transaction(() async {
///   await Database.orders.insert(order);
///   await receipts.push(Receipt(orderId: order.id)); // sent once committed
/// });
/// ```
final class QueueOutbox {
  /// An outbox whose jobs leave by [_departure], one turn giving up
  /// after [turnTimeout].
  QueueOutbox(this._departure, {this.turnTimeout = defaultTurnTimeout});

  /// The [turnTimeout] of the outbox `QueueCapability.open` builds, thirty seconds.
  static const Duration defaultTurnTimeout = Duration(seconds: 30);

  /// How many times a job fails to leave before its next failure buries it
  /// in the dead-letter queue of its queue, ten.
  ///
  /// With a second doubled between two tries, up to five minutes, the
  /// failure that buries a job comes about thirteen minutes after its first.
  static int get maxFailures => Policy.count('queue.outbox_max_failures');

  /// The longest one turn may send before it stops, leaving the jobs it
  /// did not send to the next turn.
  final Duration turnTimeout;

  /// The way out of a relayed job: its gate, then the broker or the delayed
  /// jobs.
  final Departure _departure;

  /// The turns and the loop of the engine, opened at their first use.
  QueueSendingHandle? _handle;

  /// The handle of the engine, opened now when it is not.
  QueueSendingHandle get _sending => _handle ??= QueueSendingHandle(
    SendingHost(
      _departure.broker,
      park: _departure.delayed.park,
      debounce: _departure.delayed.debounce,
    ),
    isDurable: _departure.delayed is PostgresDelayedJobs,
    prefix: _departure.keys.prefix,
    turnTimeout: turnTimeout,
  );

  /// Whether this instance wrote to the outbox since its last relay.
  ///
  /// `QueueCapability.drain` relays only then: a test that never opens a
  /// transaction does not need a database to drain its queues.
  bool get written => _written;

  /// Whether [write] ran since the last [relay], which [written] reads.
  bool _written = false;

  /// Writes [jobs] for [queue], due after [delay], in the transaction of
  /// the current zone, in one statement and in their order.
  ///
  /// The delay counts from the push, on `clock_timestamp()`, the clock of
  /// Postgres when the statement runs: `now()` is the start of the
  /// transaction, and a transaction that pushes after a minute of work
  /// would otherwise lose that minute from the delay.
  ///
  /// Throws a [StateError] outside a transaction, where the job would be
  /// committed alone and the outbox would only add a delay.
  Future<void> write(
    String queue,
    List<OutgoingJob> jobs,
    Duration delay,
  ) async {
    if (!Postgres.inTransaction) {
      throw StateError('The outbox is written inside a transaction.');
    }
    await Postgres.internalSql(
      'INSERT INTO __queue_outbox__ (queue, body, gate, due_at) '
      r"SELECT $1::text, j.job->>'body', NULLIF(j.job->'gate', 'null'), "
      r"clock_timestamp() + $3::bigint * interval '1 ms' "
      r'FROM jsonb_array_elements($2::jsonb) WITH ORDINALITY AS j(job, n) '
      'ORDER BY j.n',
      [
        queue,
        jsonEncode([
          for (final job in jobs) {'body': job.body, 'gate': job.gate?.toJson()},
        ]),
        delay.inMilliseconds,
      ],
    );
    _written = true;
  }

  /// Removes the job [id] of [queue] from the outbox, and answers whether
  /// it was there.
  ///
  /// It sees the rows committed, and those of the current transaction
  /// when there is one. A row is matched by the start of its body,
  /// [Envelope.startOf], rather than by reading the body as JSON in
  /// Postgres: `jsonb` and `json` both refuse the escape `\u0000`, which
  /// any job whose data holds a NUL character carries, and one such row
  /// would make every cancel of its queue fail.
  Future<bool> cancel(String queue, String id) async {
    final rows = await Postgres.internalSql(
      'DELETE FROM __queue_outbox__ '
      r'WHERE queue = $1::text AND starts_with(body, $2::text) '
      'RETURNING id',
      [queue, Envelope.startOf(id)],
    );
    return rows.isNotEmpty;
  }

  /// Publishes the committed jobs, and answers how many left the outbox.
  ///
  /// Rows are taken with `FOR UPDATE SKIP LOCKED`, so two instances relay
  /// different rows, and the row of each job that left is deleted in the
  /// same transaction, its own, outside any transaction of the caller. A
  /// job that fails to leave does not hold the others back: the rows that
  /// left are deleted all the same, and the failed one counts one more
  /// failure and waits a second, doubled at each up to five minutes,
  /// before a turn takes it again. A job the broker refuses for good, one
  /// of a queue removed from the provider for instance, therefore neither
  /// blocks the outbox nor is sent again every half second.
  ///
  /// A job that already failed [maxFailures] times and fails once more is
  /// published to the dead-letter queue of its queue instead, and its row
  /// deleted, with an error in the log. A broker out of reach refuses the
  /// dead-letter queue as well, so an outage keeps the rows rather than
  /// burying them, and the first turn after it publishes them as usual.
  ///
  /// The jobs of a turn leave sixteen at a time. Once [turnTimeout] has
  /// passed, a turn sends no further group, and a job whose call to the
  /// broker, to the lock of its gate or to Valkey is still on its way
  /// counts as failed, though it may still reach the broker afterwards,
  /// which is a duplicate rather than a loss. A failure of the database
  /// rolls the whole turn back, and the next turn may publish again the
  /// jobs that went out.
  ///
  /// A turn in which no job left while some failed throws the first
  /// failure once the failures are written, so that the loop waits longer
  /// and logs the outage once.
  Future<int> relay() {
    _written = false;
    return _sending.relay();
  }

  /// Starts the loop that relays committed jobs.
  void start() => _sending.start(isOutbox: true);

  /// Stops the loop, once its current turn is over.
  Future<void> stop() async => _handle?.stop(isOutbox: true);

  /// Lets go of what the engine keeps for the relay; the loop must be
  /// stopped. A later [relay] or [start] opens it again.
  void close() {
    _handle?.close();
    _handle = null;
  }
}
