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

import 'dart:async';

import 'package:fiber_scribe_services/capabilities.dart';
import 'package:fiber_scribe_services/process.dart';
import 'package:fiber_scribe_services/testing.dart';
import 'package:fiber_scribe_services/types.dart';

/// The fake clock, the store in memory and the recorded log every test of
/// the crons runs on.
final class CronHarness {
  /// The clock, at 09:00:30 on the 1st of October 2026 when a test starts.
  late FixedClock clock;

  /// The lines logged during the test.
  late LogRecorder log;

  /// The store of the locks, which counts the leases renewed.
  late CountingCacheStore store;

  /// The messages logged during the test, in order.
  Iterable<Object?> get messages => log.entries.map((e) => e['message']);

  /// Waits until [isMet] holds, checking it every few milliseconds, and
  /// fails past [within].
  ///
  /// The steps of a try run on the tasks of the engine, whose answers reach
  /// this isolate as events, so a test waits for what it expects rather
  /// than for a number of turns of the event loop.
  ///
  /// ```dart
  /// survivor.tick();
  /// await harness.eventually(() => runs == 2);
  /// ```
  Future<void> eventually(bool Function() isMet, {Duration within = const Duration(seconds: 5)}) async {
    final watch = Stopwatch()..start();
    while (!isMet()) {
      if (watch.elapsed > within) fail('not met within $within');
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }
}

/// A [MemoryCacheStore] that counts the leases renewed.
final class CountingCacheStore implements CacheStore {
  final MemoryCacheStore _store = MemoryCacheStore();

  /// How many leases were renewed, held or not.
  int extended = 0;

  @override
  Future<String?> get(String key) => _store.get(key);

  @override
  Future<List<String?>> getMany(List<String> keys) => _store.getMany(keys);

  @override
  Future<void> set(String key, String value, Duration ttl) => _store.set(key, value, ttl);

  @override
  Future<void> setMany(List<CacheWrite> entries) => _store.setMany(entries);

  @override
  Future<void> delete(List<String> keys) => _store.delete(keys);

  @override
  Future<bool> claim(String key, String token, Duration hold) => _store.claim(key, token, hold);

  @override
  Future<bool> release(String key, String token) => _store.release(key, token);

  @override
  Future<bool> extend(String key, String token, Duration hold) async {
    final isHeld = await _store.extend(key, token, hold);
    extended++;
    return isHeld;
  }

  @override
  Future<bool> releaseAfter(CacheWrite write, String key, String token) => _store.releaseAfter(write, key, token);
}

/// A [CronHarness] set up before each test of the calling file, and put
/// back after it, with the callbacks of the crons forgotten.
CronHarness useCronHarness() {
  final harness = CronHarness();
  setUp(() {
    harness
      ..clock = FixedClock(DateTime.utc(2026, 10, 1, 9, 0, 30))
      ..log = LogRecorder()
      ..store = CountingCacheStore();
    Clock.use(harness.clock.now);
    CacheStore.use(harness.store);
    Logger.configure(sink: harness.log.call);
  });
  tearDown(() {
    CronCapability.reset();
    Clock.reset();
    CacheStore.use(null);
    Logger.reset();
  });
  return harness;
}

/// A cron named [name] that runs [work] every minute, waited for [timeout].
CronClientBuilder everyMinute(
  String name,
  Future<void> Function() work, {
  Duration timeout = const Duration(minutes: 10),
}) => CronClientBuilder(name)
  ..schedule(Schedule.every(const Duration(minutes: 1)))
  ..run((_) => work())
  ..timeout(timeout);
