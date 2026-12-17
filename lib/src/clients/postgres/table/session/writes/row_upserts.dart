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

part of '../table_session.dart';

/// The upserts of a [TableSession]: a row or several, replacing the row
/// that holds the same key, or the same value in a unique column.
///
/// An upsert replaces every column written except the key, the owner and
/// the group of a shared table, counts the write in the version and the
/// time of change, and never takes the row of another owner: the row-level
/// condition on the replacing branch passes over it, and the session
/// answers a `denied` failure.
base mixin _RowUpserts<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on _TableAccess<T, K, W, U, D>, _RowInserts<T, K, W, U, D> {
  /// Writes [value], replacing the row with the same key if it exists.
  ///
  /// Every column the generated writer writes replaces the stored one,
  /// null included, except the key and the owner; a column it leaves out
  /// keeps its stored value, or takes its default on an insert. In an owned
  /// table, a row with the same key that belongs to someone else is not
  /// replaced, and the answer is a `denied` failure.
  Future<WriteResult<T>> upsert(D value) => _upsertOn(table.keys, value);

  /// Writes [value], replacing the row that holds the same value in the
  /// unique [column], which keeps its key; [upsert] when [column] is the
  /// key.
  ///
  /// The conflict target carries `WHERE column IS NOT NULL`, so that a
  /// unique index limited to the values that are not null serves as well.
  @internal
  Future<WriteResult<T>> upsertOn(String column, D value) => _upsertOn([column], value);

  /// Writes [values], replacing the rows with the same key, all or none,
  /// and answers the rows as stored.
  ///
  /// Every column the generated writer writes replaces the stored one,
  /// except the key and the owner. A row with the same key that belongs to
  /// someone else refuses the whole list with a `denied` failure, and
  /// nothing is written.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values.
  Future<WriteResult<List<T>>> upsertAll(List<D> values) async {
    if (values.isEmpty) return const Written([]);
    try {
      return await Postgres.transaction(() async {
        final written = await _insert(values, conflict: InsertConflict.replace);
        if (written case Written(
          :final value,
        ) when value.length < values.length) {
          throw const _Refused(_notYours);
        }
        return written;
      });
    } on _Refused catch (refused) {
      return Rejected(refused.refusal);
    }
  }

  /// Writes [value], replacing the row that holds the same values in the
  /// [columns], the key or one unique column.
  Future<WriteResult<T>> _upsertOn(List<String> columns, D value) async {
    refuseView();
    final Map<String, Object?> owned;
    switch (_claimedRow(value)) {
      case Rejected(:final refusal):
        return Rejected(refusal);
      case Written(value: final row):
        owned = row;
    }
    final result = await _runWritten(
      table.access.upsert(caller, unscoped: system != null, conflict: columns, columns: _set([owned])),
      [TableSession.encodeJson(owned)],
      (result) => result,
      returning: ' RETURNING ${rowExpression()} AS row',
    );
    return switch (result) {
      Written(value: final rows) when rows.isEmpty => const Rejected(_notYours),
      Written(value: final rows) => Written(read(rows.first)),
      Rejected(:final refusal) => Rejected(refusal),
    };
  }
}
