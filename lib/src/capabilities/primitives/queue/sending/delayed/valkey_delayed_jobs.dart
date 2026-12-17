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

import 'package:engine/services.dart' show QueueSendingHandle, ValkeyDelayedSet, ValkeyQueueKeys;

import '../../../../../clients/valkey/connection/valkey_client.dart';
import '../../addressing/queue_keys.dart';
import '../../brokers/broker.dart';
import '../../job/envelope.dart';
import '../host/sending_host.dart';
import 'delayed_jobs.dart';

/// The jobs waiting for their time in a sorted set of Valkey, for queues
/// opened without a database.
///
/// A server always has a database, and parks in `PostgresDelayedJobs`,
/// whose jobs leave with a dump and survive a Valkey that restarts empty.
/// A test that opens the queues without a database has no table to write
/// to, and parks here instead; a job waiting here is lost with the Valkey
/// that holds it.
///
/// Every job waits in one sorted set scored by its due time, indexed by its
/// identifier so that [cancel] reaches it, and a loop of the engine
/// publishes the due ones. The set, its index and the debounce pointers are named by [keys],
/// whose prefix is that of `QUEUE_URL`: an environment sharing the Valkey
/// under another prefix never sees these jobs, and never publishes them to
/// its own broker. Four guards, each against a precise failure:
///
/// - the queue is written in the parked member, so any instance can publish
///   it, even one that does not declare that queue;
/// - a due member is leased, published, and only then removed: an instance
///   that dies in between leaves it to be published again once the lease
///   runs out, a duplicate rather than a loss;
/// - a member that cannot be read is removed, with its entry in the index,
///   or it would come back at every turn;
/// - a member that fails to publish does not stop the others, and a turn
///   logs its failures in one line with their count.
///
/// `QueueRuntime.open` builds one on the Valkey of scribe when the queues
/// open without a database.
///
/// ```dart
/// await delayed.park('reminders', body, const Duration(hours: 24));
/// await delayed.cancel(jobId);
/// ```
final class ValkeyDelayedJobs implements DelayedJobs {
  /// Parked jobs in [valkey] under [keys], published to [_broker].
  ValkeyDelayedJobs(ValkeyClient valkey, this._broker, this.keys)
    : _set = ValkeyDelayedSet(valkey, ValkeyQueueKeys(keys.prefix));

  /// The names of the sorted set, its index and the debounce pointers,
  /// all in the slot of `keys.delayed` so that the scripts that touch them
  /// together also run on a Valkey cluster.
  final QueueKeys keys;

  /// The delayed set in the Valkey this was made with, whose scripts, keys
  /// and members the services of the engine write the same for every
  /// language, one call per step.
  final ValkeyDelayedSet _set;

  /// The broker a due job is published to.
  final Broker _broker;

  /// The turns and the loop of the engine, opened at their first use.
  QueueSendingHandle? _handle;

  /// The handle of the engine, opened now when it is not.
  QueueSendingHandle get _sending => _handle ??= QueueSendingHandle(
    SendingHost(_broker, set: _set),
    isDurable: false,
    prefix: keys.prefix,
    turnTimeout: Duration.zero,
  );

  @override
  Future<void> park(String queue, String body, Duration delay) =>
      _set.park(queue, body, id: Envelope.decode(body).id, delay: delay);

  /// Parks [body] for [queue] for [quiet], removing the member the pointer
  /// `{<prefix>q:delayed}:debounce:<queue>:<debounceKey>` names, and points
  /// at the new one.
  ///
  /// The pointer lives for [quiet] and one more `DelayedJobs.lease`, so
  /// that it still names a member being published.
  @override
  Future<void> debounce(
    String queue,
    String debounceKey,
    String body,
    Duration quiet,
  ) => _set.debounce(
    queue,
    debounceKey,
    body,
    id: Envelope.decode(body).id,
    quiet: quiet,
    lease: DelayedJobs.lease,
  );

  @override
  Future<bool> cancel(String id) => _set.cancel(id);

  /// Publishes the due jobs, and answers how many were published.
  ///
  /// The due members are leased, published sixteen at a time, then removed
  /// in one call with their entries in the index. A member that cannot be
  /// read is removed along with them, logged in one warning with their
  /// count, and a member that fails to publish waits for the end of its
  /// lease.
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
