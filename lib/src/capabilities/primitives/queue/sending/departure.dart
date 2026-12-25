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

import 'package:engine/services.dart' show QueueSendingHandle;

import '../addressing/queue_keys.dart';
import '../brokers/broker.dart';
import 'delayed/delayed_jobs.dart';
import 'delayed/postgres_delayed_jobs.dart';
import 'delayed/valkey_delayed_jobs.dart';
import 'host/sending_host.dart';
import 'outgoing_job.dart';

/// The way out of the jobs of a push outside a transaction: through their
/// gate, then to the broker, or to the delayed jobs for their delay.
///
/// A job leaves from two places, a push outside a transaction and the
/// relay of the outbox once a transaction commits. Both must apply the
/// same rule, a gate first, then a delay that waits in [delayed] and the
/// rest to the broker, or a job would behave differently by where it was
/// pushed from: the engine applies it for both, and this hands it the jobs
/// of a push.
///
/// `QueueRuntime.open` builds one, and the outbox reads its [broker],
/// [delayed] and [keys].
///
/// ```dart
/// await departure.sendAll('receipts', [OutgoingJob(id, body, gate)], Duration.zero);
/// ```
final class Departure {
  /// The way out to [broker], parking delayed jobs in [delayed], with the
  /// keys of the gates named by [keys].
  Departure(this.broker, this.delayed, this.keys);

  /// The broker a job is published to.
  final Broker broker;

  /// Where a job waits for its delay.
  final DelayedJobs delayed;

  /// The names of the queue keys in Valkey, with the prefix of `QUEUE_URL`,
  /// under which a unique gate takes its key.
  final QueueKeys keys;

  /// A host publishing to [broker], parking in the sorted set of [delayed]
  /// when it waits in Valkey: a job parked in Postgres never reaches it.
  SendingHost get host => SendingHost(
    broker,
    set: switch (delayed) {
      final ValkeyDelayedJobs valkey => valkey.set,
      _ => null,
    },
  );

  /// The handle of the engine the jobs leave through, opened at its first
  /// use.
  QueueSendingHandle? _handle;

  /// The handle of the engine, opened now when it is not.
  QueueSendingHandle get _sending => _handle ??= QueueSendingHandle(
    host,
    isDurable: delayed is PostgresDelayedJobs,
    prefix: keys.prefix,
    turnTimeout: Duration.zero,
  );

  /// Sends [job] to [queue] after [delay], through its gate, or straight
  /// on when it has none.
  Future<void> send(String queue, OutgoingJob job, Duration delay) => sendAll(queue, [job], delay);

  /// Sends [jobs] to [queue] after [delay], each through its gate, sixteen
  /// at a time.
  ///
  /// A group in which a job fails throws the failure that came first, once
  /// the group is over, and the groups after it do not leave.
  Future<void> sendAll(String queue, List<OutgoingJob> jobs, Duration delay) =>
      _sending.depart(queue, [for (final job in jobs) job.departing], delay: delay);

  /// Lets go of what the engine keeps for the departures. A later [send]
  /// opens it again.
  void close() {
    _handle?.close();
    _handle = null;
  }
}
