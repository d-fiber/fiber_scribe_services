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

import 'dart:async';

import 'package:engine/services.dart';
import 'package:meta/meta.dart';

import 'database_session.dart';

/// A transaction in progress, or a transaction opened inside one, carried by
/// the zone `Postgres.transaction` runs its body in.
///
/// Every query of the body, on a table or through `Postgres.unscopedSql`,
/// finds it here, so a call inside the body cannot run outside the
/// transaction by mistake.
///
/// The engine runs the transaction on a connection the pool lends it
/// ([PostgresTransaction]); this zone holds only its handle and the frame
/// of its body. The engine sends `BEGIN`, the settings and the savepoints
/// with the statement after them, in one round trip, and runs the
/// statements in the order they were started, each once the one before
/// ended. A transaction whose body sent nothing sends nothing.
///
/// Inside one, [nested] runs a body under a savepoint, rolled back to on its
/// own when the body throws, and [guarded] runs a write under one, so that
/// a constraint that refuses it undoes the write alone and leaves the
/// transaction usable. A body that fails, whatever it throws, is rolled back
/// and its connection goes back to the pool: only a connection whose state
/// is not known is closed.
///
/// `Postgres.transaction` opens one, and each statement of its body goes
/// through [statement]:
///
/// ```dart
/// await ZoneTransaction.open(pool, () async {
///   await ZoneTransaction.current!.statement(scope.settings, sql, parameters: parameters);
/// });
/// ```
@internal
final class ZoneTransaction {
  /// The [_frame] of [_transaction], whose committed callbacks are
  /// [_committed].
  ZoneTransaction._(this._transaction, this._frame, this._committed);

  /// The key of the zone value that holds the transaction; private, so no
  /// other code can set or replace it.
  static final Object _key = Object();

  /// The key of the zone value that says whether a write is guarded, set
  /// by [guarded].
  static final Object _guardKey = Object();

  /// The transaction in the engine, shared with the frames nested in it.
  final PostgresTransaction _transaction;

  /// The frame of the body this zone runs, [PostgresTransaction.root] for
  /// the outermost.
  final int _frame;

  /// What runs once the outermost transaction commits, shared with the
  /// frames nested in it.
  final Set<void Function()> _committed;

  /// Whether the transaction runs `SERIALIZABLE`.
  bool get serializable => _transaction.isSerializable;

  /// The transaction of the current zone, or null outside any.
  static ZoneTransaction? get current => Zone.current[_key] as ZoneTransaction?;

  /// Runs [body] in a transaction on a connection of [pool], with
  /// [settings] set for it, `SERIALIZABLE` when [serializable], and answers
  /// what [body] answers.
  ///
  /// The transaction commits when [body] returns and rolls back when it
  /// throws, then the connection goes back to the pool and the error is
  /// thrown again: a failed body keeps the connection, unless a failure left
  /// it in a state that is not known. A body that returns although a
  /// statement of its transaction failed outside a guarded write rolls back
  /// too, and throws the error of that statement.
  static Future<T> open<T>(
    DatabasePool pool,
    Future<T> Function() body, {
    List<(String, String)> settings = const [],
    bool serializable = false,
  }) async {
    final transaction = await PostgresTransaction.begin(
      pool.engine,
      settings: _settingsOf(settings),
      isSerializable: serializable,
    );
    final zone = ZoneTransaction._(transaction, PostgresTransaction.root, {});
    late T value;
    Object? failure;
    StackTrace? trace;
    try {
      value = await runZoned(body, zoneValues: {_key: zone, _guardKey: false});
    } on Object catch (error, stackTrace) {
      failure = error;
      trace = stackTrace;
    }
    try {
      await transaction.end(isCommitted: failure == null);
    } on Object catch (error, stackTrace) {
      if (failure == null) {
        failure = error;
        trace = stackTrace;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
    for (final callback in zone._committed) {
      callback();
    }
    return value;
  }

  /// What [sql] answers with [parameters], run with [settings] in a
  /// transaction of its own on a connection of [pool], in one round trip.
  ///
  /// A statement on a table under row-level security needs its settings
  /// in a transaction, and [open] would send its `BEGIN` and the settings
  /// with the statement, then wait for its answer to send `COMMIT`: two
  /// round trips. Here `BEGIN` and the settings leave just before the
  /// statement and `COMMIT` just after it, without waiting
  /// ([PostgresPoolHandle.once]).
  ///
  /// Answers null, sending nothing, when [settings] are empty or a value of
  /// them holds a character that is not written into the text, so that the
  /// caller goes through [open].
  ///
  /// ```dart
  /// await ZoneTransaction.once(pool, scope.settings, sql);
  /// ```
  static Future<PostgresAnswer?> once(
    DatabasePool pool,
    List<(String, String)> settings,
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool describe = false,
  }) => pool.engine.once(
    sql,
    settings: _settingsOf(settings),
    parameters: parameters,
    types: types,
    describe: describe,
  );

  /// Runs [callback] once the outermost transaction this one belongs to
  /// has committed, and never when it rolls back; a [callback] registered
  /// twice runs once.
  ///
  /// What a transaction wrote is invisible to every other connection until
  /// its `COMMIT`, so code that tells another part of the server to read
  /// it, such as the delivery of the reactions, waits for this moment. The
  /// callbacks run in the order they were registered, after the connection
  /// went back to the pool and before `Postgres.transaction` returns. A
  /// nested transaction rolled back to its savepoint keeps the callbacks it
  /// registered, so a [callback] tells to look, not that something is
  /// there. It must not throw: the transaction has committed by then, and
  /// its caller would receive an error for a write that succeeded.
  ///
  /// ```dart
  /// ZoneTransaction.current?.whenCommitted(Reactions.wake);
  /// ```
  void whenCommitted(void Function() callback) => _committed.add(callback);

  /// Runs [write], a write on a table, so that inside a transaction each of
  /// its statements runs under a savepoint, rolled back to when Postgres
  /// refuses it with an error that refuses a write (`sqlStateVerdict`).
  ///
  /// Postgres aborts the whole transaction at the first error of a
  /// statement, and refuses every statement after until it ends: a write
  /// answered as refused, a duplicate address that answers `409`, would
  /// leave the transaction unable to go on and to commit. Under its
  /// savepoint, only the refused write is undone. Any other error, a bug or
  /// a serialization failure, aborts the transaction as it would without a
  /// savepoint. Outside a transaction, the statement is a transaction of its
  /// own and needs none.
  ///
  /// The savepoint leaves with the settings of the statement, in the same
  /// exchange, and its release with the next exchange: a write that
  /// succeeds costs no round trip more.
  static Future<R> guarded<R>(Future<R> Function() write) => runZoned(write, zoneValues: {_guardKey: true});

  /// What [sql] answers with [parameters] in this transaction, once
  /// [settings] are in force and the statement before it ended; null
  /// [settings] leave those in force, for a statement that reads none.
  ///
  /// Two statements of the body started at once, under `Future.wait`, would
  /// otherwise each send their settings and then their statement, and the
  /// first statement could read the settings of the second, past the
  /// row-level security of its own caller. The engine runs each statement
  /// once the one before ended, and sends settings only when they differ
  /// from those in force, which saves a round trip on every statement
  /// after the first of a scope.
  ///
  /// [trusted] says whether the statement leaves the settings as they
  /// were: raw SQL may set them itself, so after it the next statement sets
  /// its own again.
  ///
  /// Throws a [StateError] once this transaction has ended, or while a
  /// transaction nested in it runs: a statement left running after its
  /// transaction would fail on a connection back in the pool, or run
  /// outside without anyone knowing, and one run beside a nested
  /// transaction would be rolled back with its savepoint.
  Future<PostgresAnswer> statement(
    List<(String, String)>? settings,
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
    bool trusted = true,
  }) => _transaction.execute(
    _frame,
    sql,
    parameters: parameters,
    types: types,
    simple: simple,
    describe: describe,
    timeout: timeout,
    settings: settings == null ? null : _settingsOf(settings),
    isGuarded: Zone.current[_guardKey] == true,
    isTrusted: trusted,
  );

  /// Runs [body] in a transaction nested in this one, under a savepoint,
  /// and answers what [body] answers.
  ///
  /// When [body] throws, or a statement of it failed outside a guarded
  /// write, the transaction rolls back to the savepoint, which undoes what
  /// [body] wrote and nothing before it, and the error is thrown again;
  /// otherwise what [body] wrote commits or rolls back with this one. A
  /// nested body that sends nothing sends no savepoint.
  ///
  /// Throws a [StateError] when a statement of this transaction runs while
  /// [body] does, or another nested one is opened beside it: the savepoint
  /// would take it along.
  Future<T> nested<T>(Future<T> Function() body) async {
    final frame = await _transaction.savepoint(_frame);
    final child = ZoneTransaction._(_transaction, frame, _committed);
    late T value;
    Object? failure;
    StackTrace? trace;
    try {
      value = await runZoned(body, zoneValues: {_key: child, _guardKey: false});
    } on Object catch (error, stackTrace) {
      failure = error;
      trace = stackTrace;
    }
    final aborted = await _transaction.release(frame, isFailed: failure != null);
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
    if (aborted != null) Error.throwWithStackTrace(aborted, StackTrace.current);
    return value;
  }

  /// A session whose statements run in this transaction through
  /// [statement], without settings and untrusted.
  ///
  /// Throws a [StateError] from a statement once the transaction has ended.
  DatabaseSession get session => _FrameSession(this);

  /// [settings] as the engine takes them.
  static List<PostgresSetting> _settingsOf(List<(String, String)> settings) => [
    for (final (name, value) in settings) PostgresSetting(name, value),
  ];
}

/// The session [ZoneTransaction.session] answers, whose statements run
/// through [ZoneTransaction.statement].
final class _FrameSession implements DatabaseSession {
  /// The session of [_transaction].
  _FrameSession(this._transaction);

  /// The transaction the statements run in.
  final ZoneTransaction _transaction;

  @override
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool simple = false,
    bool describe = false,
    Duration? timeout,
  }) => _transaction.statement(
    null,
    sql,
    parameters: parameters,
    types: types,
    simple: simple,
    describe: describe,
    timeout: timeout,
    trusted: false,
  );
}
