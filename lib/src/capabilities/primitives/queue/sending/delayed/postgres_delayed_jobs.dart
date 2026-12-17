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

import '../../../../../clients/postgres/database/database.dart';
import '../../../../../process/policy/policy.dart';
import '../../brokers/broker.dart';
import '../../job/envelope.dart';
import '../host/sending_host.dart';
import 'delayed_jobs.dart';

/// The jobs waiting for their time in `__queue_delayed__`, so that they
/// leave with the data.
///
/// A job pushed with a delay of thirty days, a retry in ten minutes, a
/// debounce: each is work the business counts on, and a Valkey that
/// restarts without persistence, or a move to another host by a dump of
/// the database, would lose it if it waited in Valkey. Written here, it
/// waits in the database, and the broker only ever carries a job that is
/// due. A restored dump needs nothing to arm its jobs again: the loop of
/// the new server reads the table, and publishes what is due.
///
/// Each job is one row, due at `due_at`, read on the clock of Postgres so
/// that instances whose clocks drift agree on what is due. The engine runs
/// [promote] every half second on each instance:
///
/// - the due rows are leased by one statement, `FOR UPDATE SKIP LOCKED`
///   with their `due_at` pushed by `DelayedJobs.lease`, so two instances
///   never publish the same row together, and no row stays locked while
///   the broker answers;
/// - each row is published, then deleted only while it still carries the
///   job it published: a debounce that replaced it meanwhile keeps its own;
/// - an instance that dies between the publishing and the delete leaves
///   the row to be published again once the lease runs out, a duplicate
///   rather than a loss; the queues promise at least once anyway;
/// - a row that fails to publish counts one more failure and waits thirty
///   seconds doubled at each up to an hour, so that a broker that refuses
///   it is not asked again every thirty seconds, and from its
///   [maxFailures]th failure on, one more buries it in the dead-letter
///   queue of its queue.
///
/// A job parked inside a transaction, the relay of the outbox for one,
/// is written in that transaction: the outbox row and this one change
/// hands together, exactly once.
///
/// `QueueRuntime.open` builds one when the queues open with a database,
/// which `Services.initialize()` always opens.
///
/// ```dart
/// final delayed = PostgresDelayedJobs(broker);
/// await delayed.park('reminders', body, const Duration(days: 30));
/// await delayed.promote(); // 0 until the thirty days have passed
/// ```
final class PostgresDelayedJobs implements DelayedJobs {
  /// Jobs waiting in `__queue_delayed__`, published to [_broker].
  PostgresDelayedJobs(this._broker);

  /// How many times a job fails to publish before its next failure buries
  /// it in the dead-letter queue of its queue, ten.
  ///
  /// With thirty seconds doubled between two tries, the failure that buries
  /// a job comes about four hours after its first, and an outage of the
  /// broker that long keeps the job anyway, since the dead-letter queue
  /// refuses it as well.
  static int get maxFailures => Policy.count('queue.delayed_max_failures');

  /// The broker a due job is published to.
  final Broker _broker;

  /// The turns and the loop of the engine, opened at their first use.
  QueueSendingHandle? _handle;

  /// The handle of the engine, opened now when it is not.
  QueueSendingHandle get _sending => _handle ??= QueueSendingHandle(
    SendingHost(_broker),
    isDurable: true,
    prefix: '',
    turnTimeout: Duration.zero,
  );

  /// Writes [body] for [queue], due after [delay] on the clock of Postgres,
  /// in the transaction of the current zone when there is one.
  ///
  /// The delay counts from this statement, `clock_timestamp()`, rather
  /// than from the start of the transaction, `now()`: the relay of the
  /// outbox parks inside a turn that may last thirty seconds.
  @override
  Future<void> park(String queue, String body, Duration delay) async {
    await Postgres.internalSql(
      'INSERT INTO __queue_delayed__ (queue, job_id, body, due_at) '
      r'VALUES ($1::text, $2::text, $3::text, '
      r"clock_timestamp() + $4::bigint * interval '1 ms')",
      [queue, Envelope.decode(body).id, body, delay.inMilliseconds],
    );
  }

  /// Writes [body] for [queue], due after [quiet], in place of the row of
  /// [debounceKey] still waiting, in one statement.
  ///
  /// The unique index on the queue and the key makes two pushes of a burst
  /// meet on one row, whichever instance writes them; a push that comes
  /// while another instance publishes the row waits for its lease to be
  /// written, then replaces it, and both jobs run.
  @override
  Future<void> debounce(
    String queue,
    String debounceKey,
    String body,
    Duration quiet,
  ) async {
    await Postgres.internalSql(
      'INSERT INTO __queue_delayed__ (queue, job_id, body, debounce_key, '
      'due_at) '
      r'VALUES ($1::text, $2::text, $3::text, $4::text, '
      r"clock_timestamp() + $5::bigint * interval '1 ms') "
      'ON CONFLICT (queue, debounce_key) WHERE debounce_key IS NOT NULL '
      'DO UPDATE SET job_id = excluded.job_id, body = excluded.body, '
      'due_at = excluded.due_at, failures = 0',
      [
        queue,
        Envelope.decode(body).id,
        body,
        debounceKey,
        quiet.inMilliseconds,
      ],
    );
  }

  @override
  Future<bool> cancel(String id) async {
    final rows = await Postgres.internalSql(
      r'DELETE FROM __queue_delayed__ WHERE job_id = $1::text RETURNING id',
      [id],
    );
    return rows.isNotEmpty;
  }

  /// Publishes the due jobs, and answers how many were published.
  ///
  /// A turn leases up to a hundred due rows, publishes them sixteen at a
  /// time, and deletes those published in one statement. A row that fails
  /// to publish counts one more failure and waits longer, and one that
  /// already failed [maxFailures] times is buried instead, when the
  /// dead-letter queue takes it. A full turn is followed by another at
  /// once. It runs on the pool of the database, outside any transaction of
  /// the caller.
  @override
  Future<int> promote() => _sending.promote();

  @override
  void start() => _sending.start(isOutbox: false);

  @override
  Future<void> stop() async => _handle?.stop(isOutbox: false);

  @override
  void close() {
    _handle?.close();
    _handle = null;
  }
}
