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

import 'dart:convert';

import 'package:engine/kit.dart' as kit;

import '../../../../clients/postgres/database/database.dart';
import '../../../../clients/postgres/sql/raw/column.dart';
import '../run/cron_try.dart';
import '../run/outcome.dart';
import 'state_store.dart';
import 'stored_state.dart';

/// The state of the crons in `__cron_state__`, one row per cron, so that
/// it leaves with the data.
///
/// A pause is a decision a person took about a cron that misbehaves, and
/// the last try and the last success are what a monitor reads to say the
/// cron is healthy. Kept in Valkey, a Valkey that restarts without
/// persistence, or a move to another host by a dump of the database, would
/// set every paused cron running again and forget when each last ran. Kept
/// here, they move with the dump.
///
/// Each write is one upsert on the name, so no write reads first: a
/// failure overwrites the last try and keeps the last success, a pause
/// keeps the state, and the first write of a cron creates its row. The
/// locks stay in Valkey (`OccurrenceLock`, `RunningLease`): they hold for a
/// minute or two, expire on their own when an instance dies, and a lock
/// lost with Valkey costs at most one occurrence run twice, which a cron
/// must bear already.
///
/// `CronCapability.open` sets it as `StateStore.current` when the crons
/// open with a database, which `Services.initialize()` always opens.
///
/// ```dart
/// StateStore.current = const PostgresStateStore();
/// await StateStore.current.pause('nightly-report');
/// ```
final class PostgresStateStore implements StateStore {
  /// The store of the state in Postgres, which holds nothing itself.
  const PostgresStateStore();

  /// The name of the cron a row is about.
  /// The statements of `__cron_state__`, written by the kit of the
  /// engine.
  static kit.CronStateStatements get _statements => kit.cronStateTexts.statements;

  static const Column<String> _name = Column('name');

  /// Whether the cron of a row is paused.
  static const Column<bool> _paused = Column('paused');

  /// The last try of a row, as JSON text, or null when none ran.
  static const Column<String?> _lastTry = Column('last_try');

  /// The last success of a row, or null when none is recorded.
  static const Column<DateTime?> _lastSuccess = Column('last_success');

  @override
  Future<void> started(CronTry attempt, DateTime at) => Postgres.internalSql(
    _statements.started,
    [attempt.cron.name, StateStore.startedJson(attempt, at)],
  );

  @override
  Future<void> ended(CronTry attempt, Outcome outcome) {
    final kept = StateStore.endedTexts(attempt, outcome);
    return Postgres.internalSql(_statements.ended, [attempt.cron.name, kept.json, kept.success]);
  }

  @override
  Future<void> pause(String name) => Postgres.internalSql(_statements.pause, [name]);

  @override
  Future<void> resume(String name) => Postgres.internalSql(_statements.resume, [name]);

  @override
  Future<bool> isPaused(String name) async {
    final rows = await Postgres.internalSql(_statements.isPaused, [name]);
    return rows.isNotEmpty && rows.single.get(_paused);
  }

  @override
  Future<List<StoredState>> read(List<String> names) async {
    final rows = await Postgres.internalSql(_statements.read, [jsonEncode(names)]);
    final byName = {for (final row in rows) row.get(_name): row};
    return StateStore.decodedAll([
      for (final name in names)
        switch (byName[name]) {
          final row? => KeptState(
            name,
            lastTry: row.get(_lastTry),
            lastSuccess: row.get(_lastSuccess)?.toUtc().toIso8601String(),
            isPaused: row.get(_paused),
          ),
          null => KeptState(name, lastTry: null, lastSuccess: null, isPaused: false),
        },
    ]);
  }
}
