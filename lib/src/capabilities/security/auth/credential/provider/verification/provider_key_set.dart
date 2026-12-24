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

import 'package:engine/kit.dart';

import '../../../../../../clients/cloud/http/cloud_client.dart';
import '../../../../../../clients/cloud/http/cloud_exception.dart';
import '../../../../../../process/logging/logger.dart';
import '../../../../../../types/values/clock.dart';
import '../identity_provider.dart';

/// The journal of `auth`, which names a provider whose discovery document
/// cannot be used.
const Logger _log = Logger('auth');

/// The keys a provider signs its identity tokens with, fetched from it and
/// kept for the time it says.
///
/// The `KeyCache` of the engine decides when to fetch and checks the
/// signatures; this class only fetches what it names. The keys are kept
/// for the time the `Cache-Control` of the key set says, between a minute
/// and a day, and fetched again when a token names a key not seen yet, at
/// most once a minute, so that a flood of forged key identifiers cannot
/// make the server hammer the provider, while a key the provider rotated in
/// is found within a minute. Requests that need the keys at the same moment
/// share one fetch. For an OpenID Connect provider each fetch reads the
/// discovery document first, whose `issuer` must be the configured one
/// exactly and whose `jwks_uri` must be https, and keeps the algorithms of
/// `id_token_signing_alg_values_supported` the provider allows; a document
/// that does not hold is written to the journal and answered as a provider
/// out of reach.
///
/// ```dart
/// final keys = ProviderKeySet(IdentityProvider.google);
/// var verdict = keys.check(token, nonce: nonce, audiences: clients, skew: skew);
/// if (verdict is UnknownIdTokenKey && await keys.refresh()) {
///   verdict = keys.check(token, nonce: nonce, audiences: clients, skew: skew, isFresh: true);
/// }
/// ```
final class ProviderKeySet {
  /// The keys of [provider], fetched through [client], by default one that
  /// gives up after ten seconds.
  ProviderKeySet(this.provider, {CloudClient? client})
    : _client = client ?? CloudClient(timeout: const Duration(seconds: 10)),
      _cache = KeyCache(
        ProviderProfile(
          name: provider.name,
          keys: provider.keys?.toString(),
          discovery: provider.profile.discovery,
          issuers: provider.profile.issuers,
          algorithms: provider.profile.algorithms,
        ),
      );

  /// The provider whose keys these are.
  final IdentityProvider provider;

  /// The largest discovery document or key set read, 256 KiB: a key set
  /// with its certificates weighs a few tens of KiB.
  static const int maxDocumentBytes = 256 * 1024;

  /// The client that fetches the keys.
  final CloudClient _client;

  /// The keys, the time they hold and the decisions of the fetches.
  final KeyCache _cache;

  /// The fetch of the keys in progress, which the requests that need them
  /// at the same moment wait for, or null.
  Future<void>? _fetching;

  /// Releases the connections of the client.
  void close() => _client.close();

  /// What [token] proves for the sign-in of [nonce], for a project whose
  /// client identifiers are [audiences], allowing [skew] between the
  /// clocks: checked with the keys while they hold, or, when [isFresh],
  /// with the keys [refresh] just fetched.
  IdTokenVerdict check(
    String token, {
    required String nonce,
    required Iterable<String> audiences,
    required Duration skew,
    bool isFresh = false,
  }) => _cache.verify(token, nonce: nonce, audiences: audiences, now: Clock.now(), skew: skew, isFresh: isFresh);

  /// Fetches the keys again, for a token that names a key the keys held do
  /// not, and answers whether fresh keys are there to check it, false when
  /// the keys were fetched less than a minute ago.
  ///
  /// Calls at the same moment share one fetch. Throws a [CloudUnavailable]
  /// when the keys cannot be fetched or the discovery document of an
  /// OpenID Connect provider cannot be used, and again for every call in
  /// the minute that follows such a failure: no fetch is tried then, and a
  /// sign-in answered as a wrong token would tell its person to check a
  /// password they never typed.
  Future<bool> refresh() async {
    switch (_cache.refresh(Clock.now())) {
      case KeyJoinStep():
        await _fetching;
        return true;
      case KeyUnavailableStep(:final message):
        throw CloudUnavailable(message);
      case final KeyFetchStep first:
        final fetch = _fetch(first);
        _fetching = fetch;
        try {
          await fetch;
          return true;
        } finally {
          _fetching = null;
        }
      default:
        return false;
    }
  }

  /// Fetches what [first] names, then what each answer leads to, until the
  /// keys are kept.
  ///
  /// Throws a [CloudUnavailable] when they cannot be fetched, or when the
  /// discovery document of an OpenID Connect provider cannot be used.
  Future<void> _fetch(KeyFetchStep first) async {
    KeyStep step = first;
    while (step is KeyFetchStep) {
      final CloudResponse response;
      try {
        response = await _get(Uri.parse(step.uri), step.what);
      } on Object {
        _cache.settle(body: null);
        rethrow;
      }
      step = _cache.settle(body: response.bytes, cacheControl: response.headers['cache-control']);
    }
    switch (step) {
      case KeyUnavailableStep(:final message, :final reason):
        _log.warning('identity provider discovery refused', fields: {'provider': provider.name, 'reason': ?reason});
        throw CloudUnavailable(message);
      case KeyMalformedStep(:final message):
        throw FormatException(message);
      default:
        return;
    }
  }

  /// The answer of [uri], the [what] of [provider], read up to
  /// [maxDocumentBytes].
  ///
  /// Throws a [CloudUnavailable] for any failure, a refusal included: to a
  /// sign-in, a provider that answers 404 is out of reach all the same.
  Future<CloudResponse> _get(Uri uri, String what) async {
    try {
      final response = await _client.send(
        'GET',
        uri,
        maxBytes: maxDocumentBytes,
      );
      response.ensureSuccess('the ${provider.name} $what');
      return response;
    } on CloudUnavailable {
      rethrow;
    } on CloudException catch (error) {
      throw CloudUnavailable(error.message);
    }
  }
}
