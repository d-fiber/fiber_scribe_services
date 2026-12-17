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

import 'package:meta/meta.dart';

/// How a cron tries a failed occurrence again: how many times, and how long it
/// waits before each try.
///
/// A cron that calls a provider or a database fails now and then for a reason
/// that passes in a few seconds. Trying again soon, a few times, saves the
/// occurrence; trying too often or too long would pile tries onto a service
/// that is down, or onto the next occurrence. Its name sets it apart from
/// `JobRetry`, the retries of a queue, which keep a job until it succeeds or
/// reaches the dead letters.
///
/// It allows up to [times] more tries, waiting [firstDelay] before the first
/// and twice as long before each next one, up to [maxDelay], the doubling of a
/// backoff. A try that would start at or after the next occurrence is not
/// made.
///
/// A cron sets it by cascade, and the engine plans each retry from it.
///
/// ```dart
/// c
///   ..schedule(Schedule.every(const Duration(hours: 1)))
///   ..retry(3); // tries at +10 s, +20 s, +40 s after each failure
/// ```
@immutable
final class CronRetry {
  /// A policy of [times] more tries.
  ///
  /// Throws an [ArgumentError] unless [times] is between 1 and 10: beyond that,
  /// the work belongs to a queue, with its dead letters.
  CronRetry(this.times) {
    if (times < 1 || times > 10) {
      throw ArgumentError.value(times, 'times', 'must be between 1 and 10');
    }
  }

  /// The wait before the first retry, ten seconds, doubled at each try after
  /// it.
  static const Duration firstDelay = Duration(seconds: 10);

  /// The longest wait between two tries, five minutes.
  static const Duration maxDelay = Duration(minutes: 5);

  /// How many more times a failed occurrence is tried, 1 to 10.
  final int times;
}
