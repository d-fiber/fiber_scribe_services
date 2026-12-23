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
import 'dart:convert';

import 'package:engine/services.dart' show CacheCall, CacheHandle, CacheLevel, CacheLine;

import '../../../process/logging/logger.dart';
import '../../../types/errors/programming_error.dart';
import '../../../types/models/json_model.dart';
import '../../../types/values/clock.dart';
import '../../shared/declaration_seal.dart';
import 'cache_capability.dart';
import 'cache_store.dart';

/// The log every cache writes its store failures to.
const Logger _log = Logger('cache');

/// The shape of a namespace: lower-case letters, digits, `:`, `_` and `-`,
/// up to a hundred characters, starting with a letter or a digit.
final RegExp _namespaceShape = RegExp(r'^[a-z0-9][a-z0-9:_-]{0,99}$');

/// A shared cache: one namespace, one model, one lifetime.
///
/// A value that costs a query or a call to compute is kept in the store of
/// [CacheStore.current], Valkey in production, so that every instance reads
/// it instead of computing it again. A cache is an optimisation, never a
/// dependency: when the store fails a read, the failure is logged as a
/// warning and the call behaves as a miss, so the source answers instead.
/// A write or an invalidation that fails throws: a [delete] that failed in
/// silence after the source changed would leave the old value served for
/// the rest of its lifetime.
///
/// Beyond `get` and `set`, each mechanism answers a problem met under load:
///
/// - an entry lives under `c:{<namespace>/<id>}`, never `<namespace>:<id>`,
///   since a namespace may itself hold colons, and the store puts the
///   prefix of the project before it (`CacheCapability.open`);
/// - [clear] empties a namespace in one write, whatever its size: each
///   entry carries the generation of its namespace it was written in, and
///   a clear draws a new one, so that every older entry reads as a miss;
/// - every lifetime gets 0 to 10 % on top, so that entries written in the
///   same second do not all expire in the same second;
/// - [upsert] runs one computation per key for this process and, through a
///   lock held `CacheCapability.lockHold`, one for the whole fleet: the
///   other instances wait for its value instead of computing it again,
///   unless it takes longer than that;
/// - an entry close to its expiry is recomputed by a reader drawn at random
///   while the old value keeps being served, so nobody waits for an expiry.
///
/// The engine decides all of it (`CacheHandle` of `package:engine`): the
/// keys, which entry a read serves and when it is computed again, the
/// computations shared by the callers of a key, the lock and the wait, and
/// the generation an entry is written in. This class reads and writes the
/// store, reads the model and runs the computation where the engine asks.
///
/// A value is a [JsonModel]: it is stored as its `toJson()` and read back
/// by `Models.read`, which `Services.initialize()` fills with every model of
/// `lib/`, so a cache needs no code to encode or decode. A list or a count
/// is kept in a model that wraps it. An entry its model can no longer read,
/// written before a deploy that changed the model, is a miss.
///
/// A project declares it in its `scribe.xml`, under a name whose
/// kebab case names the namespace: the generator of `scribe_cli` writes
/// `Cache.profiles` in `lib/gen/capabilities/cache.dart`, a
/// [CacheClientBuilder] given its settings by cascade and typed as this
/// class, so a route reads and writes entries and cannot
/// change the lifetime. Declaring a cache opens nothing; the store is read
/// at each call, and `CacheCapability.open` makes Valkey that store.
///
/// ```dart
/// final profiles = CacheClientBuilder<Profile>('profiles')
///   ..lifetime(const Duration(minutes: 5));
///
/// final profile = await Cache.profiles.upsert(id, () => loadProfile(id));
/// ```
final class CacheClient<T extends JsonModel> {
  /// A cache of the namespace [key], which only [CacheClientBuilder.new]
  /// builds.
  ///
  /// Throws an [ArgumentError] when [key] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClient._(this.key) {
    if (!_namespaceShape.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'is not a cache namespace');
    }
  }

  /// The namespace of every key of this cache.
  final String key;

  /// The lifetime of [CacheClientBuilder.lifetime], or null while
  /// unwritten.
  Duration? _ttl;

  /// The eagerness of [CacheClientBuilder.earlyRefresh], or null while
  /// unwritten.
  double? _beta;

  /// The guard that refuses a setting given twice, or once this cache
  /// served a call.
  late final DeclarationSeal _seal = DeclarationSeal(
    'cache',
    key,
    sealed: 'is in use',
  );

  /// The lifetime of an entry, before jitter.
  Duration get ttl => _ttl ?? CacheCapability.defaultTtl;

  /// How eagerly entries are refreshed before they expire.
  double get beta => _beta ?? 1;

  /// The cache of the engine, which seals the settings of this cache.
  CacheHandle get _engine {
    _seal.seal();
    return CacheHandle.current;
  }

  /// The value under [id], or `null` on a miss.
  ///
  /// The entry and the generation of this namespace are read together, in
  /// one round trip.
  Future<T?> get(String id) async => (await getMany([id])).single;

  /// The values under [ids], in order, in one round trip.
  Future<List<T?>> getMany(List<String> ids) async {
    final engine = _engine;
    final List<String?> texts;
    try {
      texts = await CacheStore.current.getMany(engine.keys(key, ids));
    } on Exception catch (error) {
      _failed('read', error);
      return List.filled(ids.length, null);
    }
    final looks = engine.look(
      now: Clock.now(),
      ttl: ttl,
      generation: texts.first,
      entries: texts.sublist(1),
    );
    return [
      for (final look in looks)
        switch (look.json) {
          null => null,
          final json => _decode(json),
        },
    ];
  }

  /// Stores [value] under [id].
  ///
  /// The lock of [id] is removed first, so that an [upsert] computing [id]
  /// from what the source held before cannot write its value over this one.
  /// It costs two round trips. Throws what the store throws: a write that
  /// failed leaves the previous value in place, so the caller has to learn
  /// of it.
  Future<void> set(String id, T value) => setMany({id: value});

  /// Stores every value of [values], in two round trips whatever their
  /// number: the locks are removed while the generation of this namespace
  /// is read, then the values are written in that generation.
  ///
  /// Throws what the store throws, as [set] does.
  Future<void> setMany(Map<String, T> values) async {
    final engine = _engine;
    final jsons = {
      for (final MapEntry(key: id, :value) in values.entries) id: jsonEncode(value.toJson()),
    };
    await engine.setMany(_Call(this, null), namespace: key, ttl: ttl, now: Clock.now(), values: jsons);
  }

  /// Removes the entry under [id].
  ///
  /// Throws what the store throws, as [deleteMany] does.
  Future<void> delete(String id) => deleteMany([id]);

  /// Removes the entries under [ids].
  ///
  /// A route removes the entries a write made stale, right after the write.
  /// The lock of each id goes with its entry, before it, so that an
  /// [upsert] that read the source before the write cannot put its stale
  /// value back once the removal is done.
  ///
  /// The failure of the store is thrown, never logged and swallowed: a
  /// removal that failed in silence would leave the stale value served
  /// until it expires, up to the whole lifetime of this cache, while a
  /// thrown one makes the route answer an error its client retries.
  ///
  /// ```dart
  /// await todos.update(todo);
  /// await Cache.stats.delete(todo.ownerId);
  /// ```
  Future<void> deleteMany(List<String> ids) => CacheStore.current.delete(_engine.keys(key, ids, isRemoval: true));

  /// The value under [id], computed by [compute] and stored on a miss.
  ///
  /// One computation runs per key at a time across the fleet, as long as it
  /// lasts less than `CacheCapability.lockHold`: a caller on another instance
  /// waits up to that long for its value, and computes only when the lock frees
  /// without a value or expires. An entry near its expiry is refreshed in the
  /// background by a reader drawn at random, while the current value is
  /// answered. A failure of [compute] propagates; a failure of the store does
  /// not, and the value computed is then answered without being kept.
  ///
  /// A value computed while the entry of [id] was removed or set, by
  /// [deleteMany], [set] or [clear], is answered to this caller but not
  /// written: it was read from the source before the change.
  Future<T> upsert(String id, Future<T> Function() compute) async {
    final engine = _engine;
    String? generation;
    String? text;
    try {
      final texts = await CacheStore.current.getMany(engine.keys(key, [id]));
      generation = texts[0];
      text = texts[1];
    } on Exception catch (error) {
      _failed('read', error);
    }
    final look = engine
        .look(now: Clock.now(), ttl: ttl, generation: generation, entries: [text], isRefreshAsked: true, beta: beta)
        .single;
    if (look.json case final json?) {
      if (_decode(json) case final cached?) {
        if (look.isRefreshDue) {
          unawaited(
            engine
                .refresh(_Call(this, compute), namespace: key, id: id, ttl: ttl, now: Clock.now(), seen: generation)
                .catchError(_refreshFailed),
          );
        }
        return cached;
      }
    }
    final value = await engine.fill(
      _Call(this, compute),
      namespace: key,
      id: id,
      ttl: ttl,
      now: Clock.now(),
      seen: generation,
    );
    return value as T;
  }

  /// Removes every entry of this namespace, in one write whatever its size.
  ///
  /// A new generation is drawn for the namespace, and every entry written
  /// in an older one reads as a miss from then on, including the value of
  /// an [upsert] that was computing during the clear. Nothing is walked,
  /// so a clear costs the same on a namespace of ten entries or ten
  /// million, and touches nothing outside this namespace and this project.
  /// The old entries stay in the store, unread, until their lifetime ends.
  ///
  /// Throws what the store throws, as [deleteMany] does.
  ///
  /// ```dart
  /// await Cache.stats.clear();
  /// ```
  Future<void> clear() {
    final clearing = _engine.clearing(key, Clock.now());
    return CacheStore.current.set(clearing.key, clearing.generation, clearing.life);
  }

  /// The model the JSON [json] holds, or null when its model cannot read
  /// it, which is logged: an entry written before a deploy that changed the
  /// model is a miss, not a failure of the call.
  T? _decode(String json) {
    try {
      return Models.read<T>(jsonDecode(json));
    } on FormatException catch (error) {
      _log.warning(
        'cache entry unreadable, answering as a miss',
        fields: {'cache_key': key, 'reason': error.message},
      );
      return null;
    }
  }

  /// Logs as a warning that a refresh could not even start, such as when
  /// the mailbox of the engine is closed.
  void _refreshFailed(Object error) => _log.warning(
    'early refresh failed, the current value is still served',
    fields: {'cache_key': key, 'reason': '$error'},
  );

  /// Logs as a warning that the store failed [operation] with [error].
  void _failed(String operation, Object error) => _log.warning(
    'cache store failed, answering as a miss',
    fields: {'cache_key': key, 'operation': operation, 'reason': '$error'},
  );
}

/// One call of a cache, as the engine reaches it: the store of
/// [CacheStore.current], the clock, the model of the cache and the
/// computation of the caller.
final class _Call<T extends JsonModel> implements CacheCall {
  /// A call of [cache], computing with [_compute] when it computes.
  _Call(this.cache, this._compute);

  /// The cache of the call.
  final CacheClient<T> cache;

  /// The computation of the caller, null for a write.
  final Future<T> Function()? _compute;

  @override
  DateTime now() => Clock.now();

  @override
  Future<List<String?>> read(List<String> keys) => CacheStore.current.getMany(keys);

  @override
  Future<String?> get(String key) => CacheStore.current.get(key);

  @override
  Future<bool> claim(String key, String token, Duration hold) => CacheStore.current.claim(key, token, hold);

  @override
  Future<bool> release(String key, String token) => CacheStore.current.release(key, token);

  @override
  Future<bool> extend(String key, String token, Duration hold) => CacheStore.current.extend(key, token, hold);

  @override
  Future<bool> releaseAfter(String entryKey, String text, Duration ttl, String key, String token) =>
      CacheStore.current.releaseAfter(CacheWrite(entryKey, value: text, ttl: ttl), key, token);

  @override
  Future<void> delete(List<String> keys) => CacheStore.current.delete(keys);

  @override
  Future<void> setMany(Map<String, String> texts, List<Duration> lifetimes) {
    var index = 0;
    return CacheStore.current.setMany([
      for (final MapEntry(:key, :value) in texts.entries) CacheWrite(key, value: value, ttl: lifetimes[index++]),
    ]);
  }

  @override
  Future<Object> compute() => _compute!();

  @override
  String encode(Object value) => jsonEncode((value as T).toJson());

  @override
  Object? decode(String json) => cache._decode(json);

  @override
  void log(CacheLine line) {
    final logger = Logger(line.scope);
    switch (line.level) {
      case CacheLevel.info:
        logger.info(line.message, fields: line.fields);
      case CacheLevel.warning:
        logger.warning(line.message, fields: line.fields);
      case CacheLevel.error:
        logger.error(line.message, fields: line.fields);
    }
  }
}

/// The settings of a cache, which its declaration writes by cascade before
/// the cache serves its first call.
///
/// A lifetime belongs to the declaration of a cache, written once where the
/// namespace is named, not to the route that reads an entry: a route that
/// changed it would change it for every instance and every other route. The
/// generated member gives this builder its settings and is typed as the
/// [CacheClient] it is, so it offers the reads and the writes and none of
/// the settings.
///
/// The generated code builds it with the namespace only, and its settings
/// call [lifetime] and [earlyRefresh], each at most once. A setting given
/// twice, or once the cache served a call, is refused.
///
/// ```dart
/// final profiles = CacheClientBuilder<Profile>('profiles')
///   ..lifetime(const Duration(minutes: 5))
///   ..earlyRefresh(2);
/// ```
final class CacheClientBuilder<T extends JsonModel> extends CacheClient<T> {
  /// The settings of the cache of the namespace [key], which the generated
  /// code passes.
  ///
  /// Throws an [ArgumentError] when [key] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClientBuilder(super.key) : super._();

  /// Keeps each entry [ttl], `CacheCapability.defaultTtl` without this
  /// call.
  ///
  /// ```dart
  /// c..lifetime(const Duration(minutes: 5));
  /// ```
  ///
  /// Throws an [ArgumentError] for a lifetime under a second, a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void lifetime(Duration ttl) {
    _seal.check('lifetime', _ttl);
    if (ttl < const Duration(seconds: 1)) {
      throw ArgumentError.value(ttl, 'ttl', 'must be at least a second');
    }
    _ttl = ttl;
  }

  /// Tunes how eagerly an entry close to its expiry is recomputed, by
  /// [beta]: 1 without this call, more to recompute earlier, zero to never
  /// recompute before the expiry.
  ///
  /// ```dart
  /// c..earlyRefresh(0);
  /// ```
  ///
  /// Throws an [ArgumentError] for a negative [beta], a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void earlyRefresh(double beta) {
    _seal.check('early refresh', _beta);
    if (beta < 0) throw ArgumentError.value(beta, 'beta', 'is negative');
    _beta = beta;
  }
}
