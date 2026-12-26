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

import 'package:engine/kit.dart' as kit;
import 'package:meta/meta.dart';

import '../run/cron_status.dart';
import 'cron_state.dart';

/// What the store of the state holds about a cron, decoded: its last try, its
/// last success, and whether it is paused.
///
/// The store knows rows, keys and JSON, the loop knows schedules. This value sits
/// between them: the store decodes into it, and `ScheduledCron` adds what only
/// the loop knows, the next occurrence and whether the cron is late, to make
/// the public [CronState].
///
/// `StateStore.read` builds one per cron, and [stateOf] turns it into the state
/// shown.
///
/// ```dart
/// final stored = (await StateStore.current.read(['auth-sweep'])).single;
/// final state = stored.stateOf(name: 'auth-sweep', next: next, overdue: false);
/// ```
@immutable
final class StoredState {
  /// The state the kit read from the last try and the last success
  /// [read], with the pause flag [paused].
  factory StoredState.read(kit.CronStateRead read, {required bool paused}) => StoredState._(
    paused: paused,
    lastOccurrence: read.occurrence,
    lastAttempt: read.attempt,
    lastStatus: switch (read.status) {
      null => null,
      final status => CronStatus.values[status],
    },
    lastStartedAt: read.startedAt,
    lastFinishedAt: read.finishedAt,
    lastDuration: switch (read.durationMs) {
      null => null,
      final milliseconds => Duration(milliseconds: milliseconds),
    },
    lastError: read.error,
    lastSucceededAt: read.succeededAt,
  );

  /// The state of a cron no try was recorded for, every `last` field null,
  /// with the pause flag [paused].
  const StoredState.empty({required this.paused})
    : lastOccurrence = null,
      lastAttempt = null,
      lastStatus = null,
      lastStartedAt = null,
      lastFinishedAt = null,
      lastDuration = null,
      lastError = null,
      lastSucceededAt = null;

  const StoredState._({
    required this.paused,
    this.lastOccurrence,
    this.lastAttempt,
    this.lastStatus,
    this.lastStartedAt,
    this.lastFinishedAt,
    this.lastDuration,
    this.lastError,
    this.lastSucceededAt,
  });

  /// Whether the cron is paused across the fleet.
  final bool paused;

  /// The occurrence the last try ran, or null when none is recorded.
  final DateTime? lastOccurrence;

  /// The number of the last try within its occurrence.
  final int? lastAttempt;

  /// How the last try ended, or that it runs.
  final CronStatus? lastStatus;

  /// When the last try started.
  final DateTime? lastStartedAt;

  /// When the last try ended, null while it runs.
  final DateTime? lastFinishedAt;

  /// How long the last try ran, null while it runs.
  final Duration? lastDuration;

  /// The type of what the last try threw.
  final String? lastError;

  /// When a try last succeeded.
  final DateTime? lastSucceededAt;

  /// The state of the cron [name] this stored state makes, firing next at
  /// [next], [overdue] or not.
  CronState stateOf({
    required String name,
    required DateTime next,
    required bool overdue,
  }) => CronState(
    name: name,
    next: next,
    paused: paused,
    overdue: overdue,
    lastOccurrence: lastOccurrence,
    lastAttempt: lastAttempt,
    lastStatus: lastStatus,
    lastStartedAt: lastStartedAt,
    lastFinishedAt: lastFinishedAt,
    lastDuration: lastDuration,
    lastError: lastError,
    lastSucceededAt: lastSucceededAt,
  );
}
