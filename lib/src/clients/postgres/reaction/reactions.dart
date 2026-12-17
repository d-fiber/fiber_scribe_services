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

import 'package:engine/kit.dart' show TableSchema, reactionParents, reactionRetryDelay;
import 'package:engine/services.dart'
    show
        PostgresChange,
        PostgresFollowLapsed,
        PostgresReactionEvent,
        PostgresReactionLevel,
        PostgresReactionLine,
        PostgresReactionSession,
        PostgresReactionTable,
        PostgresReactions,
        PostgresRowOperation,
        PostgresSetting;
import 'package:meta/meta.dart';

import '../../../process/logging/logger.dart';
import '../../../process/policy/policy.dart';
import '../../../types/scope/request_scope.dart';
import '../connection/transaction.dart';
import '../database/open_pools.dart';
import 'change_backlog.dart';
import 'row_operation.dart';
import 'table_reactions.dart';

/// The reactions of the server to the changes of its tables, and the
/// delivery that runs them from the outbox.
///
/// A reaction must not be lost when the server stops between a write and
/// its follow-up, and must not run for a write that rolled back. Postgres
/// captures each change in the same transaction as the write, into
/// `__trigger_outbox__`, so a change exists exactly when its write commits,
/// whatever code made it; the outbox, not memory nor a broker, is the only
/// place a change waits. Delivering straight from it keeps one place and
/// one hop, on Postgres alone, which travels with a dump.
///
/// Each instance claims a batch of due changes with `FOR UPDATE SKIP
/// LOCKED`, so two instances never take the same one, runs their reactions
/// together, deletes each change whose reaction succeeds, and gives a
/// failed one another attempt later, waiting [firstRetry] then twice as
/// long each time up to [maxRetry]. After [maxAttempts] the change is
/// marked failed and waits for [retryFailed]. A claim lasts [claimLease],
/// so a change whose instance stopped mid-reaction runs again elsewhere: a
/// reaction may run twice, and keys on the number of its change. An
/// instance claims only the changes it declares a reaction for, so during a
/// deployment the changes only the new release reacts to wait for it; and
/// an instance never removes the capture, nor the waiting changes, of a
/// reaction another release declared within `declarationLease`, so an
/// instance of the old release starting late deletes nothing of the new
/// one.
///
/// The engine installs the captures, claims the changes, runs the loop and
/// keeps the follows; this class keeps the reactions declared, runs the one
/// each change names, and logs what the engine tells.
///
/// A table declares its reactions, `Postgres.migrate` installs them and
/// the lifecycle runs the delivery:
///
/// ```dart
/// orderTable.onCreated((change) => receipts.push(Receipt(change.row.id)));
/// await Postgres.migrate();   // installs the Postgres triggers
/// ```
abstract final class Reactions {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _ReactionState _state = _ReactionState();

  /// The longest a change waits in the outbox when the delivery is idle
  /// and nothing woke it: the delay of a change written outside the
  /// server, since a write of the server wakes the delivery at its commit
  /// ([written]).
  static Duration get interval => Policy.duration('reactions.interval_ms');

  /// The longest the delivery waits after it failed several turns in a
  /// row, the wait doubling from [interval] at each failure.
  static Duration get maxInterval => Policy.duration('reactions.max_interval_ms');

  /// How many changes one turn claims; a full batch makes the delivery
  /// take the next one at once.
  static int get batchSize => Policy.count('reactions.batch_size');

  /// How long a claimed change is held by the instance that claimed it.
  static Duration get claimLease => Policy.duration('reactions.claim_lease_ms');

  /// How many times a reaction runs before its change is marked failed.
  static int get maxAttempts => Policy.count('reactions.max_attempts');

  /// The wait after the first failed attempt.
  static Duration get firstRetry => Policy.duration('reactions.first_retry_ms');

  /// The longest wait between two attempts.
  static Duration get maxRetry => Policy.duration('reactions.max_retry_ms');

  /// The count past which [backlog] stops counting.
  static int get backlogCountLimit => Policy.count('reactions.backlog_count_limit');

  /// The reactions of the table [table], whose [schema] it reads and
  /// whose rows [read] reads, declared at its first reaction or watcher; a
  /// table calls it from `onCreated`, `onUpdated` and `onDeleted`, and when
  /// it is built with a watcher.
  ///
  /// Throws an [ArgumentError] for a view, which Postgres fires no row
  /// trigger on, a table of the server, whose name starts with `__`, or a
  /// table whose name is longer than 51 characters.
  @internal
  static TableReactions<T> of<T>(
    String table,
    TableSchema schema,
    T Function(Map<String, Object?> json) read,
    List<String> textColumns,
  ) {
    final existing = _state.declared[table];
    if (existing != null) return existing as TableReactions<T>;
    final parents = reactionParents(table, schema);
    final reactions = TableReactions<T>(table, read);
    _state.declared[table] = reactions;
    _state.textColumns[table] = textColumns;
    _state.parents[table] = parents;
    return reactions;
  }

  /// Writes the function and the Postgres trigger of every table with a
  /// reaction, records the reactions of this instance as declared, drops
  /// the captures and the changes no release declared within
  /// `declarationLease`, and refuses any reaction added from now on.
  ///
  /// `Postgres.migrate` runs it once the tables exist. It writes nothing
  /// when the database already matches, so a start-up does not lock the
  /// watched tables.
  ///
  /// Throws a [StateError] naming the table when it does not exist.
  @internal
  static Future<void> install() async {
    final declared = [
      for (final reactions in _state.declared.values)
        if (reactions.operations.isNotEmpty)
          PostgresReactionTable(
            table: reactions.table,
            operations: _engineOperations(reactions.operations),
            reacted: _engineOperations(reactions.reacted),
            textColumns: _state.textColumns[reactions.table] ?? const [],
            parents: _state.parents[reactions.table] ?? const [],
          ),
    ];
    final installed = await _state.engine.install(_session(), declared, onEvent: _log);
    for (final reactions in _state.declared.values) {
      reactions.seal();
    }
    _state
      ..wakers = installed.wakers
      ..followable = installed.followable;
  }

  /// Wakes the delivery once the write just made on [table], or by raw
  /// SQL on a table not known when null, commits, when that write may have
  /// put a change in the outbox.
  ///
  /// The delivery otherwise sleeps up to [interval] between two turns, and
  /// a change waits that long for its reaction and its realtime event.
  /// Woken, the instance that wrote delivers the change as soon as others
  /// can read it, without `NOTIFY`, whose lock at commit would serialize
  /// every write on a watched table. A write may change a watched table
  /// without naming it, through a key that cascades, so a table that one
  /// of them references by such a key wakes it too, and raw SQL wakes it
  /// whatever its table. Inside a transaction it wakes once the outermost
  /// commits, since the change is invisible before, and never for one that
  /// rolls back. A write made outside the server, by `psql` or another
  /// program, still waits up to [interval].
  ///
  /// The tables call it after each write that succeeded, and
  /// `Postgres.unscopedSql` after each statement that is not a `SELECT`:
  ///
  /// ```dart
  /// Reactions.written('todos'); // the delivery takes a turn once committed
  /// ```
  @internal
  static void written(String? table) {
    if (_state.wakers.isEmpty || (table != null && !_state.wakers.contains(table))) {
      return;
    }
    final transaction = ZoneTransaction.current;
    if (transaction == null) {
      wake();
    } else {
      transaction.whenCommitted(wake);
    }
  }

  /// Takes the next turn of the delivery now, or right after the one
  /// running; does nothing while the delivery is stopped.
  @internal
  static void wake() => _state.opened?.wake();

  /// Makes the capture of [table] copy every change once the returned
  /// future completes, and keeps it so while [stillFollowed] says a client
  /// of this instance follows the table; [onLapse] runs when this instance
  /// could not keep it so.
  ///
  /// An operation only the realtime of a table watches is captured only
  /// while some instance follows the table, so a table nobody follows
  /// costs its writes nothing. The realtime of a table calls it before a
  /// socket that follows one of its topics opens. It completes at once
  /// for a table already followed, and for one every change of which a
  /// reaction of the project waits for; the first follow of a table waits
  /// for the writes in flight, five seconds at most.
  ///
  /// Answers whether the capture copied every change already, false when
  /// no instance followed the table until now.
  ///
  /// Throws what Postgres throws when the follow cannot be recorded.
  ///
  /// ```dart
  /// await Reactions.follow(
  ///   'todos',
  ///   stillFollowed: () => bus.follows('todos'),
  ///   onLapse: () => bus.endFollowersOf('todos'),
  /// );
  /// ```
  @internal
  static Future<bool> follow(
    String table, {
    required bool Function() stillFollowed,
    required void Function() onLapse,
  }) async {
    final state = _state;
    if (!state.followable.contains(table)) return true;
    final follow = await state.engine.follow(_session(), table, onEvent: (event) => _watched(state, event));
    if (follow.isStarted) state.followers[table] = _Followers(stillFollowed, onLapse);
    return follow.isFollowed;
  }

  /// Claims a batch of due changes, runs their reactions, deletes in one
  /// statement those whose reaction succeeded, and answers how many it
  /// claimed.
  ///
  /// A change is due when it is not failed, its next attempt has come and no
  /// live claim holds it, and this instance installed a reaction for its table
  /// and operation. A change only a watcher is told of is deleted by the claim
  /// itself, and told once: an instance that stops between the two loses it, as
  /// the realtime loses an event Valkey refuses. Every `declarationRefresh`, it
  /// first records again that this instance reacts to them, so that no other
  /// instance removes their capture while this one runs.
  @internal
  static Future<int> deliver() => _state.engine.deliver(_session(), onEvent: _log);

  /// How many changes wait, since when, and how many failed.
  static Future<ChangeBacklog> backlog() async {
    final backlog = await _measured(() => PostgresReactions.backlog(_session(), onEvent: _log));
    return ChangeBacklog(waiting: backlog.waiting, oldest: backlog.oldest, failed: backlog.failed);
  }

  /// Gives every failed change its attempts again, and answers how many.
  static Future<int> retryFailed() => _measured(() => PostgresReactions.retryFailed(_session(), onEvent: _log));

  /// The wait after the [attempt]th failed attempt: [firstRetry], doubled
  /// at each attempt, up to [maxRetry].
  ///
  /// ```dart
  /// Reactions.retryDelay(1); // 10 seconds
  /// Reactions.retryDelay(3); // 40 seconds
  /// ```
  static Duration retryDelay(int attempt) => reactionRetryDelay(attempt);

  /// Starts the delivery loop, once the reactions are installed; does
  /// nothing when it runs already.
  @internal
  static void start() {
    final state = _state;
    if (state.running != null) return;
    state.running = state.engine.run(_session(), onEvent: _log).whenComplete(() => state.running = null);
  }

  /// Stops the delivery loop, letting the reactions in flight finish, and
  /// stops extending the follows of the tables.
  @internal
  static Future<void> stop() async {
    final state = _state;
    state.opened?.stop();
    state.followers.clear();
    await state.running;
  }

  /// Follows the tables [lease] ahead, extended every [renewal], instead of
  /// two minutes and thirty seconds, for a test that watches a follow end.
  @visibleForTesting
  static void followFor(Duration lease, {required Duration renewal}) {
    _state.followers.clear();
    _state.engine.followFor(lease, renewal: renewal);
  }

  /// Forgets every reaction and stops the delivery, for tests.
  @visibleForTesting
  static Future<void> reset() async {
    await stop();
    _state.opened?.close();
    _state = _ReactionState();
  }

  /// The pool, the settings and the threshold of slow statements the
  /// statements of the reactions run with.
  static PostgresReactionSession _session() {
    final pools = OpenPools.require();
    return PostgresReactionSession(
      pool: pools.main.engine,
      settings: [for (final (name, value) in pools.mainSettings) PostgresSetting(name, value)],
      slowQuery: pools.slowQuery,
    );
  }

  /// Runs [call], one statement, and counts it in the tallies of the
  /// request it serves, as every statement of the database is.
  static Future<T> _measured<T>(Future<T> Function() call) async {
    final watch = Stopwatch()..start();
    try {
      return await call();
    } finally {
      final scope = RequestScope.current;
      scope?.tally('db_queries', 1);
      scope?.tally('db_ms', watch.elapsed.inMicroseconds / 1000);
    }
  }

  /// Runs the reaction declared on the table of [change].
  static Future<void> _react(PostgresChange change) {
    final reactions =
        _state.declared[change.table] ?? (throw StateError('No reaction is declared on ${change.table}.'));
    return reactions.react(
      RowOperation.values[change.operation.index],
      id: change.id,
      at: change.at,
      before: change.before as Map<String, Object?>?,
      after: change.after as Map<String, Object?>?,
    );
  }

  /// Whether a client of this instance still follows each of [tables],
  /// held for a table whose follow this instance did not start.
  static List<bool> _stillFollowed(List<String> tables) => [
    for (final table in tables) _state.followers[table]?.stillFollowed() ?? true,
  ];

  /// Logs [event] as the engine asked, or closes the followers of a table
  /// whose follow lapsed.
  static void _watched(_ReactionState state, PostgresReactionEvent event) {
    if (event case PostgresFollowLapsed(:final table)) {
      state.followers.remove(table)?.onLapse();
      return;
    }
    _log(event);
  }

  /// Writes the line [event] holds.
  static void _log(PostgresReactionEvent event) {
    if (event is! PostgresReactionLine) return;
    final logger = Logger(event.scope);
    switch (event.level) {
      case PostgresReactionLevel.info:
        logger.info(event.message, fields: event.fields);
      case PostgresReactionLevel.warning:
        logger.warning(event.message, fields: event.fields);
      case PostgresReactionLevel.error:
        logger.error(event.message, fields: event.fields);
    }
  }

  /// [operations] as the engine names them.
  static Set<PostgresRowOperation> _engineOperations(Set<RowOperation> operations) => {
    for (final operation in operations) PostgresRowOperation.values[operation.index],
  };
}

/// What [Reactions] holds between calls: the reactions declared, the
/// reactions of the engine, and the followers of the tables.
final class _ReactionState {
  /// The reactions declared, by table.
  final Map<String, TableReactions<Object?>> declared = {};

  /// The `numeric` columns of each table declared, which its capture
  /// copies as text.
  final Map<String, List<String>> textColumns = {};

  /// The tables each table declared references by a key whose delete or
  /// update changes its own rows, `CASCADE`, `SET NULL` or `SET DEFAULT`.
  final Map<String, List<String>> parents = {};

  /// The tables whose committed writes wake the delivery ([Reactions.written]):
  /// each table this instance captures, and each table one of them references
  /// by a key that reaches its rows.
  Set<String> wakers = const {};

  /// The tables whose capture copies an operation only while they are
  /// followed, which [Reactions.follow] extends.
  Set<String> followable = const {};

  /// The followers of each table whose follow this instance started.
  final Map<String, _Followers> followers = {};

  /// The delivery loop while it runs, which completes once it stopped.
  Future<void>? running;

  /// The reactions of the engine, once opened.
  PostgresReactions? opened;

  /// The reactions of the engine, opened at their first use.
  PostgresReactions get engine =>
      opened ??= PostgresReactions(onChange: Reactions._react, stillFollowed: Reactions._stillFollowed);
}

/// The clients of this instance that follow a table.
final class _Followers {
  /// The followers [stillFollowed] counts, [onLapse] closes.
  const _Followers(this.stillFollowed, this.onLapse);

  /// Whether a client of this instance still follows the table.
  final bool Function() stillFollowed;

  /// What closes the sockets of the followers once the lease ended.
  final void Function() onLapse;
}
