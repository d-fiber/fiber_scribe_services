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
import 'counted.dart';
import 'rate_limit_driver.dart';

/// The limits counted in the memory of this instance, by a process that
/// never opened Valkey.
///
/// The engine counts them with the algorithm of the Valkey script, on a
/// monotonic clock: a burst of [RateLimit.limit] calls refilled over the
/// window, and a block that doubles at each repeat offence. Each instance
/// counts on its own, so the limit a caller meets is multiplied by the
/// number of instances, which is still a limit where letting every call
/// through would be none.
///
/// Each limit counts its buckets apart, as on Valkey: a caller who spends
/// the quota of one route keeps the quota of the others. The engine keeps
/// at most ten thousand buckets, the least recently used going first, so a
/// flood of distinct callers cannot grow it.
final class LocalRateLimiter implements RateLimitDriver {
  @override
  final RateCounter counter = RateCounter.local(onEvent: logRateEvent);

  @override
  Future<RateDecision> hit(RateLimit limit, String bucket) async =>
      decisionOf(await counter.hit(limit.counted, bucket));

  @override
  Future<RateDecision> peek(RateLimit limit, String bucket) async =>
      decisionOf(await counter.peek(limit.counted, bucket));

  @override
  Future<void> refund(RateLimit limit, String bucket) => counter.refund(limit.counted, bucket);

  /// Forgets every bucket.
  void clear() => counter.clear();
}
