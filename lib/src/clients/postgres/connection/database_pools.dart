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

import 'package:engine/services.dart' show PostgresReactionSession, PostgresSetting, watchDatabaseHealth;

import 'database_session.dart';
import 'database_url.dart';

/// The settings a transaction sets with `SET LOCAL`, as pairs of name and
/// value.
typedef LocalSettings = List<PostgresSetting>;

/// The connection pools of an open database, opened together and closed
/// together.
///
/// A server talks to Postgres through up to three pools: the main one of
/// `DATABASE_URL`, the read replica of `DATABASE_READ_URL`, and the direct
/// connection of `DATABASE_DIRECT_URL` that keeps its session behind a
/// pooler in transaction mode. They only make sense together, so they live
/// in one value that is either fully open or absent, rather than in fields
/// that could be half set.
///
/// ```dart
/// final pools = await DatabasePools.open(DatabaseUrl.parse(url));
/// final read = pools.forRead(fromReplica: true);
/// await read.pool.execute('SELECT 1');
/// await pools.close();
/// ```
final class DatabasePools {
  /// The pools already opened.
  DatabasePools._({
    required this.main,
    required this.slowQuery,
    required LocalSettings mainSettings,
    DatabasePool? replica,
    LocalSettings replicaSettings = const [],
    this.direct,
  }) : _mainSettings = mainSettings,
       _replica = replica,
       _replicaSettings = replicaSettings;

  /// Opens a pool on [address], and on [direct] and [replica] when given,
  /// each checked with `SELECT 1`.
  ///
  /// When one does not answer, those already opened are closed and a
  /// [StateError] names the hosts of the address that did not answer.
  /// The main pool is the one the readiness probe of the engine checks
  /// with `SELECT 1` once it opened.
  static Future<DatabasePools> open(
    DatabaseUrl address, {
    DatabaseUrl? direct,
    DatabaseUrl? replica,
  }) async {
    final opened = <DatabasePool>[];
    try {
      for (final each in [address, ?direct, ?replica]) {
        opened.add(await _answering(each));
      }
    } on Object {
      for (final pool in opened) {
        pool.close();
      }
      rethrow;
    }
    watchDatabaseHealth(opened.first.engine);
    return DatabasePools._(
      main: opened.first,
      direct: direct == null ? null : opened[1],
      replica: replica == null ? null : opened.last,
      mainSettings: address.localSettings,
      replicaSettings: replica?.localSettings ?? const [],
      slowQuery: address.slowQuery,
    );
  }

  /// The pool every query runs on.
  final DatabasePool main;

  /// The pool on `DATABASE_DIRECT_URL`, null when [main] reaches Postgres
  /// itself.
  final DatabasePool? direct;

  /// The time from which a statement writes a `slow query` warning, the
  /// `slow_query_ms` of `DATABASE_URL`.
  final Duration slowQuery;

  /// The pool on the read replica, null when there is none.
  final DatabasePool? _replica;

  /// The settings of `DATABASE_URL` each transaction sets; empty when
  /// [main] keeps them on its connections.
  final LocalSettings _mainSettings;

  /// The settings of `DATABASE_READ_URL` set the same way on the replica.
  final LocalSettings _replicaSettings;

  /// The pool whose connections keep their session: [direct] behind a
  /// pooler in transaction mode, [main] otherwise.
  DatabasePool get sessionPool => direct ?? main;

  /// The settings each transaction on [main] sets.
  LocalSettings get mainSettings => _mainSettings;

  /// The pool, the settings and the threshold of slow statements of the
  /// statements the engine runs for itself on [main]: the outbox of the
  /// reactions, the delayed jobs and the outbox of the queues.
  PostgresReactionSession get engineSession => PostgresReactionSession(
    pool: main.engine,
    settings: _mainSettings,
    slowQuery: slowQuery,
  );

  /// The pool a read outside any transaction runs on, with the settings it
  /// sets: the replica when [fromReplica] and there is one, [main]
  /// otherwise.
  ReadPool forRead({
    required bool fromReplica,
  }) => switch (_replica) {
    final replica? when fromReplica => ReadPool(replica, settings: _replicaSettings),
    _ => ReadPool(main, settings: _mainSettings),
  };

  /// Closes every pool, letting the queries in flight finish.
  Future<void> close() async {
    main.close();
    _replica?.close();
    direct?.close();
  }

  /// A pool on [address] that answered `SELECT 1`.
  static Future<DatabasePool> _answering(DatabaseUrl address) async {
    final pool = DatabasePool(address.openPool());
    try {
      await pool.execute('SELECT 1');
    } on Object catch (error) {
      pool.close();
      throw StateError(
        'The database at ${address.hosts} did not answer: $error',
      );
    }
    return pool;
  }
}

/// The pool a read outside any transaction runs on, and the settings it
/// sets there, as `OpenPools.forRead` picks them.
final class ReadPool {
  /// The read on [pool], under [settings].
  const ReadPool(this.pool, {required this.settings});

  /// The pool the read runs on.
  final DatabasePool pool;

  /// The settings the read sets.
  final LocalSettings settings;
}
