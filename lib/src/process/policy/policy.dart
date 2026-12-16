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

/// The fixed values of the background work of scribe: the waits, tries,
/// leases and batches of the reactions, the queues, the cache, the
/// presence, the mail, the SMS, the uploads and the sessions.
///
/// The engine holds them, so that every host of scribe applies the same
/// and a change reaches them all with the engine. They are read from it
/// once, on the first use of any of them, and kept for the life of the
/// isolate.
///
/// ```dart
/// await Future<void>.delayed(Policy.duration('reactions.interval_ms'));
/// Policy.count('reactions.batch_size'); // 50
/// ```
@internal
abstract final class Policy {
  /// The values by name, read from the engine on first use.
  static final Map<String, int> _values = kit.policyTable();

  /// The duration named [name], one whose name ends in `_ms`.
  ///
  /// Throws a [StateError] for a name the engine does not hold: a name is
  /// written in the code, so a wrong one is a mistake of scribe itself.
  static Duration duration(String name) => Duration(milliseconds: _value(name));

  /// The count named [name].
  ///
  /// Throws a [StateError] for a name the engine does not hold.
  static int count(String name) => _value(name);

  /// The value named [name].
  static int _value(String name) => _values[name] ?? (throw StateError('the engine holds no policy value $name'));
}
