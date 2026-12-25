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

import 'package:engine/services.dart' show QueueJobGate, queueGateKeyRefusal;
import 'package:meta/meta.dart';

/// A rule a job passes when it leaves for the broker, and that may hold it
/// back.
///
/// Some work must not run twice in a window, a reminder to an account
/// for instance, and some must run once after a burst, an index rebuilt
/// after a series of edits. Applied when the job is pushed, inside a
/// transaction that then rolls back, such a rule would take a key for a
/// job that never existed and drop the real one that follows.
///
/// [UniqueGate] lets one job per key through within its span, and
/// [DebounceGate] holds a job for a quiet span and replaces it with the
/// next one of the same key. A gate is applied where the job really
/// departs, at push outside a transaction and at relay inside one, both in
/// the engine, which also writes it next to the job in the outbox.
///
/// `QueueClient.unique` and `QueueClient.debounce` give each job its gate, and a
/// `Departure` hands the job and its [engineGate] to the engine.
///
/// ```dart
/// const gate = UniqueGate('account-42', Duration(hours: 1));
/// gate.engineGate.isDebounce; // false
/// ```
@immutable
sealed class JobGate {
  /// A gate on [key], holding it for [span], built by a subclass.
  const JobGate(this.key, this.span);

  /// The longest key a project may give a gate, so that no job makes the
  /// keys of Valkey grow at will.
  static const int maxKeyLength = 200;

  /// The key the project gave for the job, which jobs of one queue share
  /// when they are the same work.
  final String key;

  /// How long the gate holds its key.
  final Duration span;

  /// This gate as the engine applies it.
  QueueJobGate get engineGate;

  /// The [key] given, once checked to be 1 to [maxKeyLength] characters
  /// without a NUL character.
  ///
  /// Postgres holds no NUL character, neither in the `jsonb` gate of an
  /// outbox row nor in the `debounce_key` of a delayed job: a key with one
  /// would fail inside the database with an error naming neither the key
  /// nor the queue, in a transaction and for every debounce, while the
  /// same push outside a transaction would pass. The engine refuses it
  /// here, the same way on every path.
  ///
  /// Throws an [ArgumentError] when [key] is empty, longer than
  /// [maxKeyLength], or holds U+0000.
  ///
  /// ```dart
  /// JobGate.checked('account 7'); // 'account 7'
  /// JobGate.checked('a\u0000b'); // throws an ArgumentError
  /// ```
  static String checked(String key) {
    if (queueGateKeyRefusal(key) case final refusal?) {
      throw ArgumentError.value(key, 'key', refusal);
    }
    return key;
  }
}

/// A gate that lets one job per [key] through within [span], and drops the
/// others.
///
/// The engine takes the Valkey key `<prefix>q:unique:<queue>:<key>` for
/// [span] under the identifier of the job, through the lock of the cache
/// store, so that a job sent again by a relay turn that rolled back is let
/// through again while any other job of the key is dropped, with a log
/// line. The key expires on its own once the job left, and is freed only
/// when the departure throws, so that the push tried again is not dropped
/// as a duplicate of a job that never left.
final class UniqueGate extends JobGate {
  /// A gate holding [key] for [span] once a job went through.
  const UniqueGate(super.key, super.span);

  @override
  QueueJobGate get engineGate => QueueJobGate.unique(key, span: span);
}

/// A gate that holds a job for [span] of quiet, and replaces it with the
/// next job of the same [key] pushed meanwhile; the delay of the push is
/// ignored, since [span] is the delay.
final class DebounceGate extends JobGate {
  /// A gate waiting [span] after the last job of [key].
  const DebounceGate(super.key, super.span);

  @override
  QueueJobGate get engineGate => QueueJobGate.debounce(key, span: span);
}
