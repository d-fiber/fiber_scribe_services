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

import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/src/capabilities/primitives/rate_limit/drivers/local_rate_limiter.dart';
import 'package:test/test.dart';

RateLimit _limit({
  int limit = 3,
  Duration window = const Duration(seconds: 10),
  Duration penalty = const Duration(milliseconds: 100),
  Duration maxPenalty = const Duration(seconds: 10),
}) => RateLimit(
  key: 'local',
  limit: limit,
  window: window,
  penalty: penalty,
  maxPenalty: maxPenalty,
);

Duration _retryAfter(RateDecision decision) => switch (decision) {
  Limited(:final retryAfter) => retryAfter,
  Allowed() => fail('expected a refusal, got an allowance'),
};

/// The most buckets the engine keeps in memory.
const _capacity = 10000;

void main() {
  late LocalRateLimiter limiter;

  setUp(() => limiter = LocalRateLimiter());

  test('allows a burst up to the limit, counting the calls left', () async {
    final limit = _limit();
    final remaining = [
      for (var call = 0; call < 3; call++)
        switch (await limiter.hit(limit, 'bucket')) {
          Allowed(:final remaining) => remaining,
          Limited() => -1,
        },
    ];
    expect(remaining, [2, 1, 0]);
    expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
  });

  test('blocks for the penalty, doubled at each repeat offence', () async {
    final limit = _limit(limit: 1);
    await limiter.hit(limit, 'bucket');
    final first = _retryAfter(await limiter.hit(limit, 'bucket'));
    expect(first, lessThanOrEqualTo(limit.penalty));
    await Future<void>.delayed(first + const Duration(milliseconds: 10));
    await limiter.hit(limit, 'bucket');
    final second = _retryAfter(await limiter.hit(limit, 'bucket'));
    expect(second, greaterThan(const Duration(milliseconds: 150)));
    expect(second, lessThanOrEqualTo(const Duration(milliseconds: 200)));
  });

  test('never blocks longer than the maximum penalty', () async {
    final limit = _limit(
      limit: 1,
      penalty: const Duration(seconds: 1),
      maxPenalty: const Duration(milliseconds: 1500),
    );
    await limiter.hit(limit, 'bucket');
    expect(
      _retryAfter(await limiter.hit(limit, 'bucket')),
      lessThanOrEqualTo(limit.maxPenalty),
    );
  });

  test('does not count calls made while blocked', () async {
    final limit = _limit(limit: 1, penalty: const Duration(seconds: 1));
    await limiter.hit(limit, 'bucket');
    final first = _retryAfter(await limiter.hit(limit, 'bucket'));
    for (var call = 0; call < 5; call++) {
      await limiter.hit(limit, 'bucket');
    }
    expect(_retryAfter(await limiter.hit(limit, 'bucket')), lessThan(first));
  });

  test('gives the allowance back over the window', () async {
    final limit = _limit(limit: 2, window: const Duration(milliseconds: 200));
    await limiter.hit(limit, 'bucket');
    await limiter.hit(limit, 'bucket');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
  });

  test('peeks without counting, and refuses a spent allowance', () async {
    final limit = _limit(limit: 2);
    for (var call = 0; call < 5; call++) {
      expect(await limiter.peek(limit, 'bucket'), isA<Allowed>());
    }
    await limiter.hit(limit, 'bucket');
    await limiter.hit(limit, 'bucket');
    expect(await limiter.peek(limit, 'bucket'), isA<Limited>());
  });

  test('gives back one call, never lifting a block', () async {
    final limit = _limit(limit: 2);
    await limiter.hit(limit, 'bucket');
    await limiter.hit(limit, 'bucket');
    await limiter.refund(limit, 'bucket');
    expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
    expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
    await limiter.refund(limit, 'bucket');
    expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
  });

  test('forgets the least recently used bucket once full', () async {
    final limit = _limit(limit: 1);
    await limiter.hit(limit, 'first');
    for (var index = 0; index < _capacity; index++) {
      await limiter.hit(limit, 'bucket $index');
    }
    expect(await limiter.hit(limit, 'first'), isA<Allowed>());
    expect(
      await limiter.hit(limit, 'bucket ${_capacity - 1}'),
      isA<Limited>(),
    );
  });

  test('forgets every bucket once cleared', () async {
    final limit = _limit(limit: 1);
    await limiter.hit(limit, 'bucket');
    limiter.clear();
    expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
  });
}
