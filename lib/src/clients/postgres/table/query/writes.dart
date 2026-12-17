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

part of 'query.dart';

/// The update and the delete of a query that names its rows.
///
/// Mixed only into [FilteredQuery] and [FilteredSortedQuery], so that a
/// write without a condition or `entireTable()` does not compile. Every
/// write answers a [WriteResult]: a value its column cannot hold, a caller who
/// may write no row, a constraint Postgres refuses and a database out of
/// reach come back as a refusal, never as an exception. A write on a view
/// throws a [StateError].
base mixin _Writes<T extends JsonModel, W extends Where<W>, U extends Updates<U>, Q extends QueryBase<T, W, U, Q>>
    on QueryBase<T, W, U, Q> {
  /// Sets the values [values] writes on the rows of this query, and answers
  /// how many changed.
  ///
  /// ```dart
  /// .update((o) => o.status(OrderStatus.shipped)..shippedAt(Clock.now()))
  /// ```
  ///
  /// Postgres casts each value to the type of its column. The key, the
  /// owner and the columns the database fills have no setter, so an update
  /// cannot move a row out of the caller's reach.
  ///
  /// A value its column cannot hold, a text longer than its `varchar`, is
  /// an `invalid` failure naming the field, before anything is sent.
  ///
  /// Throws an [ArgumentError] when [values] sets no column.
  Future<WriteResult<int>> update(U Function(U o) values) async => _count(_updateStatement(values));

  /// [update], answering the rows as stored.
  ///
  /// ```dart
  /// final shipped = await orderTable
  ///     .where((o) => o.status.eq('paid'))
  ///     .updateReturning((o) => o.status('shipped'));
  /// ```
  Future<WriteResult<List<T>>> updateReturning(U Function(U o) values) async =>
      _returning(_updateStatement(values, isReturning: true));

  /// Gives the rows of this query to the account [owner], and answers how
  /// many changed hands; the code a generated `transferTo` calls.
  ///
  /// The rows are those the query reaches to write: the caller's own, or
  /// every row on an unscoped session. The update itself runs past the
  /// owner filter, proved by [system], since the row-level security would
  /// refuse the caller a row that is no longer its own; it is journaled as
  /// a bypass.
  @internal
  Future<WriteResult<int>> transferOwner(System system, Object owner) async {
    final column = _session.table.owner;
    final values = [
      TableSession.encodeJson({?column: owner}),
    ];
    final statement = _writeStatement(const QueryWrites(AccessWrite.transfer), values);
    final past = _session.table.withoutOwnerFilter(system);
    return statement.then(
      (statement) => WriteFailure.capture(
        _session.table.name,
        () async => statement == null ? 0 : (await past.executeCompiled(statement)).affectedRows,
      ),
    );
  }

  /// The statement of [update], or the refusal of a value its column cannot
  /// hold or of a caller who owns nothing.
  ///
  /// Throws an [ArgumentError] when [values] sets no column.
  WriteResult<QueryCompiled?> _updateStatement(U Function(U o) values, {bool isReturning = false}) {
    _session.refuseView();
    final U updates;
    try {
      updates = values(_session.table.updates());
    } on ColumnValueError catch (error) {
      return Rejected(TableSession.refusalOf(error));
    }
    final assignments = updates.values;
    final increments = updates.increments;
    return _writeStatement(
      QueryWrites(
        AccessWrite.update,
        columns: assignments.keys.toList(growable: false),
        increments: increments.keys.toList(growable: false),
        isReturning: isReturning,
      ),
      [TableSession.encodeJson(assignments), ...increments.values],
    );
  }

  /// Deletes the rows of this query, and answers how many were deleted.
  ///
  /// On a table with a `deletedAt` column, the rows are marked deleted, with
  /// the time, and stay in the table: reads leave them out, [restore] gives
  /// them back, and [purge] removes them for good.
  Future<WriteResult<int>> delete() => _count(_writeStatement(const QueryWrites(AccessWrite.delete), const []));

  /// Removes the rows of this query from the table for good, and answers
  /// how many, those marked deleted included when it says [withDeleted].
  Future<WriteResult<int>> purge() => _count(_writeStatement(const QueryWrites(AccessWrite.purge), const []));

  /// [delete], answering the rows as they were, or as marked deleted on a
  /// table with a `deletedAt` column.
  ///
  /// ```dart
  /// final removed = await sessionTable
  ///     .where((o) => o.expiresAt.lt(Clock.now()))
  ///     .deleteReturning();
  /// ```
  Future<WriteResult<List<T>>> deleteReturning() async =>
      _returning(_writeStatement(const QueryWrites(AccessWrite.delete, isReturning: true), const []));

  /// The rows [statement] writes, read back as stored, or its refusal.
  Future<WriteResult<List<T>>> _returning(
    WriteResult<QueryCompiled?> statement,
  ) => statement.then(
    (statement) => WriteFailure.capture(
      _session.table.name,
      () async =>
          statement == null ? <T>[] : [for (final row in await _session.executeCompiled(statement)) _session.read(row)],
    ),
  );

  /// How many rows [statement] writes, or its refusal.
  Future<WriteResult<int>> _count(WriteResult<QueryCompiled?> statement) async => statement.then(
    (statement) => WriteFailure.capture(
      _session.table.name,
      () async => statement == null ? 0 : (await _session.executeCompiled(statement)).affectedRows,
    ),
  );

  /// Gives back the rows of this query that were marked deleted, and
  /// answers how many; nothing on a table without a `deletedAt` column.
  Future<WriteResult<int>> restore() => _count(_writeStatement(const QueryWrites(AccessWrite.restore), const []));

  /// The statement of [write] on the rows of this query, its values
  /// [values] named first, compiled by the kit in one call; the refusal of
  /// a caller who may write none of the rows, or null when it writes
  /// nothing.
  ///
  /// Throws a [StateError] for a write on a view or a transfer on a table
  /// without owner, an [ArgumentError] for a write that sets nothing, and
  /// an `UnscopedAccessError` for a table that belongs to its owners
  /// written outside a request by a session that proved nothing.
  WriteResult<QueryCompiled?> _writeStatement(QueryWrites write, List<Object?> values) =>
      switch (_compile(write, values: values)) {
        QueryDenied(:final message) => Rejected(Refusal.denied(message)),
        QueryNothing() => const Written(null),
        final answer => Written(compiledOf(answer)),
      };
}
