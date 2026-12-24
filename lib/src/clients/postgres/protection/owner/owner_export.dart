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

import 'package:engine/kit.dart' show TableExport, tableExport;

import '../../database/database.dart';
import '../../evolution/migrations/migrations.dart';
import '../encryption/column_keys.dart';
import 'row_scope.dart';

/// Every row that the account [ownerId] owns, table by table, a page at a
/// time in the order of the key, without its secrets and decrypted.
///
/// The caller, `Postgres.exportOwner`, holds the proof that the rows are
/// read past the owner filter, and journals it.
///
/// Only the tables registered with [Migrations] that have both an owner
/// column and a primary key are read; a table shared through `@Members`,
/// whose rows belong to a group, is not. The kit writes the statements of
/// each table (`tableExport`): each row comes as `to_jsonb`, with each
/// `numeric` column as text so that no digit is lost, and the pages follow
/// the whole primary key, compared as a row, so a composite key whose first
/// column repeats across a page boundary loses no row, and a row inserted
/// meanwhile with a key already passed is not exported.
///
/// ```dart
/// await for (final exported in exportOwnerRows(customerId)) {
///   archive.add(exported.table, exported.row);
/// }
/// ```
Stream<ExportedRow> exportOwnerRows(String ownerId) async* {
  for (final schema in Migrations.tables) {
    final export = tableExport(schema);
    if (export == null) continue;
    List<Object?>? after;
    while (true) {
      final rows = await Postgres.execute(
        after == null ? export.first : export.after,
        [ownerId, ...?after],
        scope: RowScope.system(),
      );
      for (final found in rows) {
        yield ExportedRow(schema.name, row: _exported(schema.name, export, found[0]! as Map<String, Object?>));
      }
      if (rows.length < export.page) break;
      after = rows.last.sublist(1);
    }
  }
}

/// [row] of [table] as [export] gives it: without its secrets, each column
/// the kit says decrypted with the key of its table and column, since the
/// person it is about receives it.
Map<String, Object?> _exported(String table, TableExport export, Map<String, Object?> row) => {
  for (final column in export.columns)
    column.name: column.isDecrypted && row[column.name] != null
        ? pgDecrypt(row[column.name], '$table.${column.name}')
        : row[column.name],
};

/// A row an account owns, as the export the GDPR gives a person reads it:
/// the name of its [table] and its columns, without its secrets and
/// decrypted.
///
/// ```dart
/// await for (final exported in Database.exportOwner(system, customerId)) {
///   archive.add(exported.table, exported.row);
/// }
/// ```
final class ExportedRow {
  /// The [row] of [table].
  const ExportedRow(this.table, {required this.row});

  /// The name of the table the row comes from.
  final String table;

  /// The columns of the row, by name.
  final Map<String, Object?> row;
}
