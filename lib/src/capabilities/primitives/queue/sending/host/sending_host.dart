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

import 'package:engine/services.dart'
    show DelayedDone, PostgresReactionSession, QueueSendingHost, QueueSendingLevel, QueueSendingLine, ValkeyDelayedSet;
import 'package:meta/meta.dart';

import '../../../../../clients/postgres/database/open_pools.dart';
import '../../../../../clients/valkey/valkey.dart';
import '../../../../../process/logging/logger.dart';
import '../../../../shared/failure_log.dart';
import '../../../../storage/cache/drivers/valkey_cache_store.dart';
import '../../brokers/broker.dart';

/// Parks [body] for [queue] for [delay].
typedef ParkJob = Future<void> Function(String queue, String body, Duration delay);

/// Parks [body] for [queue] for [quiet] in place of the job of [key].
typedef DebounceJob = Future<void> Function(String queue, String key, String body, Duration quiet);

/// What the engine asks of the services while it publishes the delayed
/// jobs and relays the outbox: the broker, the locks of the unique jobs,
/// the sorted set of Valkey, and the lines to log.
///
/// The engine decides every turn, every wait and every line; this only
/// does what only the services can do. `PostgresDelayedJobs`,
/// `ValkeyDelayedJobs` and `QueueOutbox` each build one for their
/// `QueueSendingHandle`.
///
/// ```dart
/// final host = SendingHost(broker, set: delayedSet);
/// final sending = QueueSendingHandle(host, isDurable: false, prefix: '', turnTimeout: QueueOutbox.defaultTurnTimeout);
/// ```
@internal
final class SendingHost implements QueueSendingHost {
  /// The host publishing to [_broker], parking by [park] and [debounce]
  /// and claiming from [set] when given.
  SendingHost(this._broker, {ParkJob? park, DebounceJob? debounce, ValkeyDelayedSet? set})
    : _park = park,
      _debounce = debounce,
      _set = set;

  /// The broker a job is published to.
  final Broker _broker;

  /// How the relay of the outbox parks a delayed job in Valkey.
  final ParkJob? _park;

  /// How the relay of the outbox debounces a job in Valkey.
  final DebounceJob? _debounce;

  /// The sorted set of Valkey the delayed jobs wait in.
  final ValkeyDelayedSet? _set;

  @override
  PostgresReactionSession session() => OpenPools.require().engineSession;

  @override
  Future<void> publish(String queue, String body) => _broker.publish(queue, body);

  @override
  Future<bool> lock(String key, String token, Duration hold) =>
      ValkeyCacheStore(Valkey.client).claimOrKeep(key, token, hold);

  @override
  Future<void> unlock(String key, String token) => ValkeyCacheStore(Valkey.client).release(key, token);

  @override
  Future<List<String>> claim(int turn, Duration lease) => _set!.claim(turn: turn, lease: lease);

  @override
  Future<void> remove(List<String> members, List<String> ids) =>
      _set!.remove([for (var index = 0; index < members.length; index++) DelayedDone(members[index], id: ids[index])]);

  @override
  Future<void> park(String queue, String body, String id, Duration delay) => _park!(queue, body, delay);

  @override
  Future<void> debounce(String queue, String key, String body, String id, Duration quiet, Duration lease) =>
      _debounce!(queue, key, body, quiet);

  @override
  void log(QueueSendingLine line) {
    final log = Logger(line.scope);
    switch (line.level) {
      case QueueSendingLevel.info:
        log.info(line.message, fields: line.fields);
      case QueueSendingLevel.warning:
        log.warning(line.message, fields: line.fields);
      case QueueSendingLevel.error:
        log.error(line.message, fields: line.fields);
      case QueueSendingLevel.failure:
        log.failure(line.message, line.fields, line.error!, line.stackTrace ?? StackTrace.current);
    }
  }
}
