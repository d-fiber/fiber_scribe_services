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

import 'package:engine/services.dart' show RateCounter;

import '../rate_decision.dart';
import '../rate_limit.dart';
import '../rate_limiter.dart';
import 'counted.dart';
import 'rate_limit_driver.dart';

/// A rate limiter that counts calls in memory and never refills, for tests.
///
/// The limiter of the server is `ValkeyRateLimiter`, on Valkey, with a
/// window that refills; this one only lets a test check that a route counts
/// its calls and answers `429`. A call past the limit is answered [Limited]
/// for the penalty of the limit, and every later call too. The engine
/// counts it, so the admission of a call counts on it too once
/// `RateLimiter.useMemory` put it in place.
///
/// ```dart
/// final limiter = RateLimiter.useMemory();
/// // ... calls ...
/// limiter.counts; // {TodoAdd:ip:127.0.0.1: 3}
/// ```
final class MemoryRateLimiter implements RateLimitDriver {
  @override
  final RateCounter counter = RateCounter.memory();

  /// The calls counted so far, by `<limit key>:<bucket>`.
  Map<String, int> get counts => Map.unmodifiable(counter.counts);

  /// Counts one call of [bucket] against [limit]; use as a [RateLimiterPort].
  @override
  Future<RateDecision> hit(RateLimit limit, String bucket) async =>
      decisionOf(await counter.hit(limit.counted, bucket));

  /// Whether the next call of [bucket] would pass, without counting it.
  @override
  Future<RateDecision> peek(RateLimit limit, String bucket) async =>
      decisionOf(await counter.peek(limit.counted, bucket));

  /// Gives back one call of [bucket], never past a refusal.
  @override
  Future<void> refund(RateLimit limit, String bucket) => counter.refund(limit.counted, bucket);
}
