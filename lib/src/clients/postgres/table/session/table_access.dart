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

part of 'table_session.dart';

/// The logger of the tables, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// The refusal of a read whose values hold one its column cannot read,
/// which names no value; `pageAfter` turns it into the refusal of a forged
/// cursor.
@internal
const Refusal unreadableValueRefusal = Refusal.invalid(
  'a value cannot be read in the type of its column',
);

/// What a [TableSession] reaches and how it runs a statement: whose rows,
/// through which condition and which policies, on which pool.
///
/// Every query and every write of the session goes through it, so the owner
/// filter and the row-level security read the same scope.
abstract base class _TableAccess<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
> {
  /// The access of [table], past the owner filter when [system] is given.
  _TableAccess(this.table, this.system);

  /// The table this session reads and writes.
  final TableClient<T, K, W, U, D> table;

  /// The proof under which this session reads and writes past the owner
  /// filter, or null when the filter applies; a table read along with it
  /// follows it.
  @internal
  final System? system;

  /// Every row this session lets the caller reach.
  Query<T, W, U> get all;

  /// Who this session reads and writes for, as the owner filter reads it:
  /// the account of the request, or no account.
  @internal
  AccessCaller get caller => switch (RequestScope.current?.caller) {
    null => const AccessCaller.outside(),
    AuthenticatedCaller(:final id, :final role) => AccessCaller.account(id, role),
    _ => const AccessCaller.anonymous(),
  };

  /// Refuses a write on a view, which takes none.
  ///
  /// Throws a [StateError] naming the table when it is a view; does nothing
  /// otherwise.
  @internal
  void refuseView() {
    if (table.access.writeRefusal case final message?) throw StateError(message);
  }

  /// The condition every row this session reaches meets, to read, or to
  /// write when [write]; null when it reaches every row.
  ///
  /// It is the rows of the caller, or of its groups, together with those
  /// each policy granted to the caller adds; [MatchesNothing] when there
  /// are none. The row-level security of Postgres reads the same grants.
  ///
  /// Throws an [UnscopedAccessError] for a table that belongs to its owners
  /// reached outside a request by a session that proved nothing.
  @internal
  Condition? reach({required bool write}) =>
      switch (table.access.reach(caller, unscoped: system != null, write: write)) {
        EveryRow() => null,
        NoRow() => const MatchesNothing(),
        ReachedRows(:final condition) => AccessCondition(condition),
        UnscopedReach() => throw UnscopedAccessError(table.name),
      };

  /// The statement of a write the kit decided, [written], or the refusal of
  /// a caller who may write no row; null when it writes nothing.
  ///
  /// Throws a [StateError] for a write on a view or a transfer on a table
  /// without owner, an [ArgumentError] for a write that sets nothing, and
  /// an [UnscopedAccessError] for a table that belongs to its owners written
  /// outside a request by a session that proved nothing.
  @internal
  WriteResult<WriteStatement?> decided(AccessWritten written) => switch (written) {
    WriteStatement() => Written(written),
    WriteNothing() => const Written(null),
    WriteDenied(:final message) => Rejected(Refusal.denied(message)),
    WriteError(:final message) => throw StateError(message),
    WriteInvalid(:final message) => throw ArgumentError(message),
    WriteUnscoped() => throw UnscopedAccessError(table.name),
  };

  /// Runs [statement] where this session runs, counted and timed for the
  /// request it serves as `Postgres.measured` does.
  ///
  /// On an owned table, the row-level security of Postgres is told whose
  /// rows the statement may reach, from the same scope as the filter.
  ///
  /// A read that says [fromReplica] goes to the replica when one is open
  /// and no transaction runs.
  ///
  /// A statement with a text holding NUL fails with an `invalid` [Refusal]
  /// that names no value, before it reaches Postgres
  /// ([SqlStatement.holdsNul]): a read throws it, which the server answers
  /// with a `400`, and a write answers it as its `Rejected`.
  ///
  /// A read of a table that Postgres refuses with an error of class `22`
  /// throws [unreadableValueRefusal] in its place, and writes the code
  /// alone in a `warning` line. The statement of a table casts nothing it
  /// reads, so such an error comes from a value the caller gave that its
  /// column cannot read: a key that is not a uuid (`22P02`), a date out of
  /// range. As an error it would answer a `500` and an error line holding
  /// the value; refused, it is a `400` that names no value, as the same
  /// value is in a write (`WriteFailure`). A view is left out, since its
  /// own SQL may cast a stored value and fail on it, which is a defect of
  /// the view, not of the caller.
  ///
  /// A write that succeeds wakes the delivery of the reactions once it
  /// commits (`Reactions.written`), so the change it made leaves the
  /// outbox without waiting for the next turn.
  ///
  /// ```dart
  /// await orderTable.find(const OrderId('not-a-uuid')); // throws invalid
  /// ```
  @internal
  Future<PostgresAnswer> execute(
    SqlStatement statement, {
    bool fromReplica = false,
  }) async {
    if (statement.holdsNul) throw _nulText;
    final run = table.access.run(caller, system: system != null, scoped: statement.scoped, sql: statement.text);
    try {
      final result = await Postgres.measured(
        table.name,
        statement.text,
        () => _run(statement, run, fromReplica: fromReplica),
      );
      if (!run.isRead) Reactions.written(table.name);
      return result;
    } on PostgresServerError catch (error) {
      if (!table.access.isUnreadable(reads: run.isRead, code: error.code)) rethrow;
      _log.warning(
        'read refused for a value its column cannot read',
        fields: {'table': table.name, 'code': error.code},
      );
      throw unreadableValueRefusal;
    }
  }

  /// The refusal of a statement whose values hold NUL, which no column
  /// stores, so that no condition could match it.
  static const Refusal _nulText = Refusal.invalid(
    'a text holds the character U+0000, which no column stores',
  );

  /// Runs [statement] on the pool, or under the settings of the row-level
  /// security, as the kit decided in [run].
  ///
  /// A statement runs plain, in one round trip and without the settings of
  /// its caller, only when nothing it reaches reads them: a table without
  /// row-level security, and no condition on one that has it. A write on
  /// an audited table sends them too, since its trigger writes the account
  /// of `fiber.owner` and whether `fiber.scope` is `system` as the actor of
  /// the change; plain, it would name nobody, or whoever the transaction
  /// last ran a statement for.
  Future<PostgresAnswer> _run(
    SqlStatement statement,
    AccessRun run, {
    required bool fromReplica,
  }) {
    final settings = run.settings;
    if (settings == null) {
      return Postgres.plain(
        statement.text,
        statement.parameters,
        fromReplica: fromReplica,
      );
    }
    final past = system;
    if (run.isBypass && past != null) {
      Postgres.recordBypass(past, table.name, statement.text);
    }
    return Postgres.execute(
      statement.text,
      statement.parameters,
      fromReplica: fromReplica,
      scope: RowScope.of(settings),
    );
  }

  /// The JSON of a row of the table under its alias, `to_jsonb` with each
  /// `numeric` column replaced by its text, so that no digit is lost, and
  /// each column whose readers are limited null for any other caller.
  ///
  /// The database decides who reads, from the settings `Postgres.execute`
  /// sets for the statement, so the rule is the one the row-level security
  /// reads.
  @internal
  String rowExpression() => table.access.row;

  /// The model of a row, by the name of its columns, whose `row` column
  /// holds [rowExpression].
  @internal
  T read(PostgresRow row) => table.read(row.toColumnMap()['row']! as Map<String, Object?>);

  /// The row [value] writes, claimed for the scope of this session: its
  /// owner filled with the caller when it is empty.
  ///
  /// The refusal is `invalid`, naming the field, for a value its column
  /// cannot hold, and `denied` for a row that names another owner, or on a
  /// table where the caller may write no row; a policy that grants the
  /// caller rows to write lets a row of another owner through, and the
  /// row-level security still checks it against the policy.
  ///
  /// Throws an [UnscopedAccessError] for a table that belongs to its owners
  /// written outside a request by a session that proved nothing.
  WriteResult<Map<String, Object?>> _claimedRow(D value) {
    final Map<String, Object?> row;
    try {
      row = table.write(value);
    } on ColumnValueError catch (error) {
      return Rejected(TableSession.refusalOf(error));
    }
    final owner = table.owner;
    return switch (table.access.claim(caller, unscoped: system != null, owner: owner == null ? null : row[owner])) {
      KeptRow() => Written(row),
      FilledRow(:final column, :final owner) => Written({...row, column: owner}),
      RefusedRow(:final message) => Rejected(Refusal.denied(message)),
      UnscopedClaim() => throw UnscopedAccessError(table.name),
    };
  }

  /// Runs the statement of a write on keys or rows, [written], with the
  /// values [values] it names, and answers what [answer] reads of its
  /// result.
  Future<WriteResult<R>> _runWritten<R>(
    AccessWritten written,
    List<Object?> values,
    R Function(PostgresAnswer result) answer, {
    String returning = '',
  }) async {
    switch (decided(written)) {
      case Rejected(:final refusal):
        return Rejected(refusal);
      case Written(value: final decided):
        final statement = SqlStatement();
        writeTemplate(statement, decided!.head, values);
        statement.write(returning);
        return WriteFailure.capture(table.name, () async => answer(await execute(statement)));
    }
  }
}
