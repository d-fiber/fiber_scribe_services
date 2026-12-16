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

import '../../../../clients/valkey/connection/valkey_client.dart';
import '../../../../process/policy/policy.dart';
import '../rate_decision.dart';
import '../rate_limit.dart';
import 'counted.dart';
import 'rate_limit_driver.dart';

/// Counts calls against limits in Valkey, shared by every instance.
///
/// A limit has to hold across every instance of the server, so the count
/// lives in Valkey, and the code that knows what it counts gives the bucket.
/// Each bucket is one key, `<prefix>rl:<key>:<bucket>`, after the `prefix`
/// of the address of the client, so that two projects, or the staging and
/// the production of one, that share a Valkey database never count each
/// other's calls.
/// `RateLimiter.open` builds one on `Valkey.client` and puts [hit], [peek]
/// and [refund] in `RateLimiter.port`, `RateLimiter.peekPort` and
/// `RateLimiter.refundPort`.
///
/// It never asks who is calling: the bucket is what the caller of [hit]
/// gives, an account, an address, a digest of an email, so the decision of
/// what is counted stays with the code that knows. The script is sent by
/// its SHA-1 (`EVALSHA`), and sent whole only the first time Valkey does not
/// know it, so a call costs a few dozen bytes on the wire. The engine
/// decides each call whole, a [RateCounter] of its services, so each count
/// is one call of the services.
///
/// A bucket Valkey has blocked is refused by this instance until the block
/// ends, without asking Valkey again. When Valkey fails, it is left alone for
/// [outagePause], then a single call probes it while the others keep being
/// answered without it: a limit that fails open counts on this instance
/// meanwhile, and one that fails closed refuses for its penalty. The log of
/// `rate_limit` says when Valkey stops and starts counting again.
///
/// A caller counts with [hit] and reads the decision, and gives the call
/// back with [refund] when only a failure should stay counted; [peek] says
/// whether the next call would pass without counting it.
///
/// ```dart
/// final limiter = ValkeyRateLimiter(Valkey.client);
/// const limit = RateLimit(
///   key: 'ping',
///   limit: 10,
///   window: Duration(minutes: 1),
/// );
/// final decision = await limiter.hit(limit, 'account:42');
/// if (decision case Limited(:final retryAfter)) print(retryAfter);
/// ```
final class ValkeyRateLimiter implements RateLimitDriver {
  /// A limiter that counts on the given Valkey client, under the `prefix`
  /// of its address.
  ValkeyRateLimiter(ValkeyClient client) : counter = RateCounter.valkey(client, onEvent: logRateEvent);

  /// The longest bucket accepted, so that a caller cannot grow keys at will.
  static int get maxBucketLength => Policy.count('rate_limit.max_bucket_length');

  /// How long Valkey is left alone after a failure, before one call tries it
  /// again.
  static Duration get outagePause => Policy.duration('rate_limit.outage_pause_ms');

  @override
  final RateCounter counter;

  /// Counts one call of [bucket] against [limit], and says whether it
  /// passes.
  ///
  /// Throws an [ArgumentError] for a bucket longer than [maxBucketLength]
  /// or a limit that cannot count ([RateLimit.check]).
  @override
  Future<RateDecision> hit(RateLimit limit, String bucket) async =>
      decisionOf(await counter.hit(limit.counted, bucket));

  /// The decision the next call of [bucket] under [limit] would meet,
  /// without counting it.
  @override
  Future<RateDecision> peek(RateLimit limit, String bucket) async =>
      decisionOf(await counter.peek(limit.counted, bucket));

  /// Gives back one call that [hit] let through on [bucket] under [limit];
  /// a bucket blocked stays blocked.
  @override
  Future<void> refund(RateLimit limit, String bucket) => counter.refund(limit.counted, bucket);
}
