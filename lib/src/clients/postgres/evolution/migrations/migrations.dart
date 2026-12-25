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

import 'dart:io';

import 'package:engine/kit.dart'
    show
        MigrationEntry,
        MigrationEntryKind,
        MigrationFiles,
        MigrationOrder,
        MigrationOrderReading,
        MigrationRefused,
        MigrationVersion,
        TableSchema,
        readMigrationFiles,
        readMigrationVersions;
import 'package:path/path.dart' as p;

import '../../errors/migration_error.dart';
import 'migration.dart';

/// The migrations the project declares, by owner, and the owners of the
/// tables of scribe that a capability uses.
///
/// A project numbers its migrations in its `migrations/` folder and
/// registers them in `init`, before `Postgres.migrate`; they are applied in
/// the order owners registered, then in the order of their list. An owner
/// numbers its migrations on its own, so a package may still register a
/// list of its own beside the project's without either renumbering.
///
/// The tables scribe keeps for itself, `queue` its jobs and `auth` its
/// accounts, are no migrations: each capability registers its owner by
/// [registerOwn] when it opens, and `Postgres.migrate` creates their
/// tables with the statements of the kit (`ownTablesOf`) at each start,
/// before any migration, leaving a database that holds them as it is.
/// The tables given with either are the ones `Postgres.migrate` compares
/// with the database.
///
/// The project reads its list from its `migrations/` folder, registers it
/// with its tables, then migrates:
///
/// ```dart
/// Migrations.register(
///   'app',
///   Migrations.read('migrations'),
///   tables: modelTables,
/// );
/// await Postgres.migrate();
/// ```
abstract final class Migrations {
  /// What this class holds between calls, in one object, so that
  /// [reset] forgets all of it at once.
  static _Registered _state = _Registered();

  /// The registered migrations, by owner, in registration order.
  static Map<String, List<Migration>> get registered => Map.unmodifiable(_state.byOwner);

  /// The owners of tables of scribe registered by [registerOwn], in order.
  static List<String> get own => List.unmodifiable(_state.own);

  /// The tables registered with the migrations and with the owners of
  /// scribe, which `Postgres.migrate` compares with the database once they
  /// are created.
  static List<TableSchema> get tables => List.unmodifiable(_state.tables);

  /// Registers the [migrations] of [owner], and the [tables] they create,
  /// each the `schema` of a generated table.
  ///
  /// Throws a [MigrationError] when [owner] already registered.
  static void register(
    String owner,
    List<Migration> migrations, {
    List<TableSchema> tables = const [],
  }) {
    if (_state.byOwner.containsKey(owner)) {
      throw MigrationError.duplicate(owner);
    }
    _state.byOwner[owner] = List.unmodifiable(migrations);
    _state.tables.addAll(tables);
  }

  /// Registers [owner], one of the owners of tables of scribe (`mail`,
  /// `auth`, `storage`, `queue`, `cron`), whose tables `Postgres.migrate`
  /// creates before the migrations, and the [tables] to compare with the
  /// database, each the `schema` of a generated table.
  ///
  /// A second registration of the same owner does nothing, so a capability
  /// opened again, or registered by the database program of `scribe_cli`
  /// too, keeps its place.
  ///
  /// ```dart
  /// Migrations.registerOwn('cron');
  /// ```
  static void registerOwn(
    String owner, {
    List<TableSchema> tables = const [],
  }) {
    if (_state.own.contains(owner)) return;
    _state.own.add(owner);
    _state.tables.addAll(tables);
  }

  /// The migrations of the project in [folder], one per version folder
  /// `v1`, `v2`, `v3` and so on, in the order of their number.
  ///
  /// A version is the change a release brings, written as plain `.sql`
  /// files that an editor colors and `psql -f` runs alone. The server
  /// applies every version the database has not recorded, from the
  /// lowest, so a database left at `v1` while the project reached `v3`
  /// runs `v2` then `v3`, and a database already at `v3` runs nothing.
  ///
  /// The migration of a folder is named after it and runs its `.sql`
  /// files in the order of their names, in one transaction, so a version
  /// is applied whole or not at all. A file named `*.concurrently.sql`
  /// holds one statement that runs outside a transaction, such as `CREATE
  /// INDEX CONCURRENTLY IF NOT EXISTS ...`, and is then the only file of
  /// its folder, as [Migration.concurrently] says why. The files are
  /// joined by a line that holds a semicolon, so a file need not end its
  /// last statement with one, and a `--` comment on its last line cannot
  /// swallow the separator. Trailing blank lines do not count in the
  /// checksum, so a folder of one file is the migration of that file's
  /// text. A name that starts with a dot, such as
  /// `.DS_Store`, is left out.
  ///
  /// [folder] is read from the working directory: `backend/` under
  /// `scribe dev` and `scribe db`, which give `../services/migrations`, and
  /// `/` in the image `scribe build` writes, which copies the folder to
  /// `/services/migrations/`, so that the same path names it.
  ///
  /// Throws a [MigrationError] when [folder] does not exist, holds
  /// something else than version folders, skips a number, or when a
  /// version holds something else than `.sql` files, no file, an empty
  /// file, or a concurrent file beside another. A linked file or folder is
  /// refused too, so what runs is what the project holds.
  ///
  /// ```dart
  /// // services/migrations/v1/create_todos.sql
  /// // services/migrations/v2/add_todo_note.sql
  /// Migrations.read('../services/migrations').map((migration) => migration.name);
  /// // (v1, v2)
  /// ```
  static List<Migration> read(String folder) {
    final root = Directory(folder);
    final isPresent = root.existsSync();
    final entries = isPresent ? _entries(root) : const <MigrationEntry>[];
    final order = _order(
      readMigrationVersions(
        folder: folder,
        current: Directory.current.path,
        separator: p.separator,
        isPresent: isPresent,
        entries: entries,
      ),
    );
    final migrations = [for (final index in order.entries) _version(entries[index])];
    if (order.missing case final missing?) throw MigrationError.folder(missing);
    return migrations;
  }

  /// The migration of the version folder [folder], named after it.
  static Migration _version(MigrationEntry folder) {
    final entries = _entries(Directory(folder.path));
    final files = switch (readMigrationFiles(folder.path, entries: entries)) {
      final MigrationFiles files => files,
      MigrationRefused(:final message) => throw MigrationError.folder(message),
    };
    final texts = [
      for (final index in files.entries)
        if (File(entries[index].path).readAsStringSync().trimRight() case final text when text.isNotEmpty)
          text
        else
          throw MigrationError.folder('${entries[index].path} is empty.'),
    ];
    return switch (files.version) {
      MigrationVersion(:final joint, isTransactional: true) => Migration(folder.name, texts.join(joint)),
      MigrationVersion(:final joint) => Migration.concurrently(folder.name, texts.join(joint)),
      MigrationRefused(:final message) => throw MigrationError.folder(message),
    };
  }

  /// The order of the versions [reading] gives, or the error that refuses
  /// the folder.
  static MigrationOrder _order(MigrationOrderReading reading) => switch (reading) {
    final MigrationOrder order => order,
    MigrationRefused(:final message) => throw MigrationError.folder(message),
  };

  /// The entries of [folder], links left as links.
  static List<MigrationEntry> _entries(Directory folder) => [
    for (final entry in folder.listSync(followLinks: false))
      MigrationEntry(
        path: entry.path,
        name: p.basename(entry.path),
        kind: switch (entry) {
          File() => MigrationEntryKind.file,
          Directory() => MigrationEntryKind.folder,
          _ => MigrationEntryKind.link,
        },
      ),
  ];

  /// Forgets every registration, for tests.
  ///
  /// A test that opens a package twice calls it between the two, since a
  /// second [register] of the same owner throws.
  static void reset() {
    _state = _Registered();
  }
}

/// What [Migrations] holds between calls: the migrations of each owner,
/// the owners of scribe tables, and the tables of the project.
final class _Registered {
  /// The migrations of each owner, in the order owners registered.
  final Map<String, List<Migration>> byOwner = {};

  /// The owners of tables of scribe a capability registered, in the order
  /// they registered.
  final List<String> own = [];

  /// The tables of every owner, in the order they registered.
  final List<TableSchema> tables = [];
}
