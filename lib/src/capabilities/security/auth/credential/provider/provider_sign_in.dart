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

import '../../../../../clients/cloud/http/cloud_exception.dart';
import '../../../../../clients/postgres/table/write/write_result.dart';
import '../../../../../types/values/clock.dart';
import '../../../../../types/values/identifier.dart';
import '../../account/admission.dart';
import '../../account/lifecycle/account_creation.dart';
import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../device/device_proof.dart';
import '../../sign_in/provider_way.dart';
import '../../sign_in/sign_in_result.dart';
import '../../sign_in/sign_in_steps.dart';
import '../../tables/gen/database.dart';
import '../../token/token_purpose.dart';
import 'apple/apple_tokens.dart';
import 'identity_provider.dart';
import 'verified_identity.dart';

/// A nonce for one sign-in to [role] through a provider, from [device]
/// ([NonceIssued]), or a refusal when the caller tries too often.
///
/// A nonce the client drew itself would bind the identity token to nothing
/// the server can check twice: a token and its nonce copied together, from
/// a log or a compromised proxy, would open a session until the token
/// expires. This one is drawn by the server, kept as an HMAC for ten
/// minutes, held by the device that asked, and spent by the first sign-in
/// that presents it, so the same pair opens one session at most. A new
/// nonce for the same device replaces the one before. The limiter of the
/// caller counts each call as a sign-in, in the order the kit decides.
///
/// ```dart
/// final issued = await providerNonceOf(role, device) as NonceIssued;
/// ```
Future<SignInResult> providerNonceOf(
  AuthClient role,
  DeviceProof device,
) async => (await runSignIn(role, const kit.SignInEntry.nonce(), device))!;

/// Signs in to [role] with the identity token [provider] gave the client
/// for the sign-in of [nonce], the nonce [providerNonceOf] issued to
/// [device], which the client handed the provider, itself or as its
/// SHA-256.
///
/// The token is checked first, then the nonce is spent: a nonce the server
/// did not issue for this role and this device, already spent, or older
/// than ten minutes answers [SignInRefusal.invalidCredentials], and of two
/// requests that present the same pair at once, only one goes on. A token
/// that does not verify leaves the nonce in place, so a request that sends
/// garbage with a nonce it saw does not spend it for its owner.
///
/// A person already linked to an account of the role is signed in; an
/// identity is linked to one account per role, so the same person may hold
/// an account in two roles. A new person whose email an account of the
/// role already holds is linked to it only when
/// both the provider and the account have proven that email: linking an
/// account whose email was never proven would hand it to whoever created
/// it with someone else's address, waiting for its owner to arrive through
/// Google. Otherwise a new account is created, with [fields] given to the
/// sign-up of the role, in one transaction, and `AuthCapability.onAccountCreated`
/// is told.
///
/// When the project set a key of Sign in with Apple, a sign-in with Apple
/// also trades the authorization [code] of the same sign-in, with the
/// [redirectUri] a sign-in on the web named, for a refresh token, kept
/// sealed in the credential so that deleting the account revokes the
/// person's authorization at Apple. Without [code] it answers
/// [SignInRefusal.invalidInput]; a code Apple refuses, or issued for
/// another person, [SignInRefusal.invalidCredentials]. A sign-in refused
/// after the trade revokes the token it got.
///
/// The kit of the engine decides the order of these checks and what each
/// answer leads to, the same in every language; this function reads and
/// writes the tables, checks the token, and talks to Apple.
///
/// The limiter of the caller counts every call. A null [provider], an
/// OpenID Connect provider the role does not name, a provider the project
/// has no client identifier for, or a token that does not verify, answers
/// [SignInRefusal.invalidCredentials]; a provider that cannot be reached
/// answers [SignInRefusal.providerUnavailable].
///
/// ```dart
/// final result = await signInWithProvider(role, IdentityProvider.apple, idToken, nonce, device, const {}, code: code);
/// ```
Future<SignInResult> signInWithProvider(
  AuthClient role,
  IdentityProvider? provider,
  String idToken,
  String nonce,
  DeviceProof device,
  Map<String, Object?> fields, {
  String? code,
  String? redirectUri,
}) async {
  final apple = switch (provider) {
    AppleProvider() => AuthCapability.runtime.apple,
    _ => null,
  };
  final way = _Presented(
    role,
    provider,
    device,
    idToken: idToken,
    nonce: nonce,
    apple: apple,
    code: code,
    redirectUri: redirectUri,
    fields: fields,
  );
  return (await runSignIn(
    role,
    kit.SignInEntry.provider(isApple: apple != null, hasCode: code != null && code.isNotEmpty),
    device,
    way: way,
  ))!;
}

/// What a sign-in through [provider] presented, and what it read on the
/// way: the identity, Apple's grant, the credential linked, and the new
/// account.
///
/// A refresh token Apple handed out and the server did not keep could
/// never be revoked, so the kit asks [drop] after every refusal that
/// follows the trade.
final class _Presented implements ProviderWay {
  /// The sign-in to [role] through [provider] from [device].
  _Presented(
    this.role,
    this.provider,
    this.device, {
    required this.idToken,
    required this.nonce,
    required this.apple,
    required this.code,
    required this.redirectUri,
    required this.fields,
  });

  /// The role it opens.
  final AuthClient role;

  /// The provider, or null when the role names none by that name.
  final IdentityProvider? provider;

  /// The device it comes from.
  final DeviceProof device;

  /// The identity token presented.
  final String idToken;

  /// The nonce presented.
  final String nonce;

  /// The calls to Apple, or null outside Apple or when the project set no
  /// key of Sign in with Apple.
  final AppleTokens? apple;

  /// Apple's authorization code, if any.
  final String? code;

  /// The address a sign-in with Apple on the web named.
  final String? redirectUri;

  /// The fields of a sign-up.
  final Map<String, Object?> fields;

  /// The identity the token names, once checked.
  VerifiedIdentity? identity;

  /// Apple's grant, once traded.
  AppleGrant? grant;

  /// The credential that already links the person.
  Credential? credential;

  /// The account a creation writes.
  Account? fresh;

  @override
  late SignInResult created;

  /// The identity checked.
  VerifiedIdentity get _held => identity!;

  @override
  Future<kit.SignInAnswer> identify() async {
    final found = provider;
    final verifier = found == null ? null : AuthCapability.runtime.verifier(found);
    try {
      identity = await verifier?.verify(idToken, nonce: nonce);
    } on CloudUnavailable {
      return const kit.SignInAnswer.unavailable();
    }
    final checked = identity;
    return kit.SignInAnswer.identity(
      checked == null
          ? null
          : kit.SignInIdentity(
              checked.provider.name,
              subject: checked.subject,
              email: checked.email,
              isEmailVerified: checked.emailVerified,
            ),
    );
  }

  @override
  Future<kit.SignInAnswer> spendNonce() async => kit.SignInAnswer.whether(
    isTrue:
        await AuthCapability.runtime.tokens.spendChallenge(
          nonce,
          role: role.name,
          purpose: TokenPurpose.providerNonce,
          deviceKey: device.id,
        ) !=
        null,
  );

  @override
  Future<kit.SignInAnswer> exchange() async {
    try {
      grant = await apple!.exchange(code!, clientId: _held.clientId, redirectUri: redirectUri);
    } on CloudUnavailable {
      return const kit.SignInAnswer.unavailable();
    }
    return kit.SignInAnswer.grant(grant?.subject);
  }

  @override
  Future<kit.SignInAnswer> linked(String method, {required String subject}) async {
    credential = await credentialTable
        .where(
          (o) => o
            ..role.eq(role.name)
            ..provider.eq(method)
            ..subject.eq(subject),
        )
        .one();
    return kit.SignInAnswer.linked(credential?.accountId);
  }

  @override
  Future<void> reseal(Account account) async {
    if (_sealFor(account.id) case final secret?) {
      await credentialTable
          .where((o) => o.id.eq(credential!.id))
          .update(
            (o) => o
              ..secret(secret)
              ..updatedAt(Clock.now()),
          );
    }
  }

  @override
  Future<kit.SignInAnswer> link(Account holder) async {
    final written = await credentialTable.insert(
      CredentialDraft(
        id: CredentialId(Identifier.next()),
        accountId: holder.id,
        role: role.name,
        provider: _held.provider.name,
        subject: _held.subject,
        secret: _sealFor(holder.id),
        updatedAt: Clock.now(),
      ),
    );
    return kit.SignInAnswer.whether(isTrue: written is! Rejected);
  }

  @override
  Future<kit.SignInAnswer> admit({String? email}) async {
    final now = Clock.now();
    final account = Account(
      id: AccountId(Identifier.next()),
      role: role.name,
      email: email,
      emailVerifiedAt: email == null ? null : now,
      createdAt: now,
    );
    fresh = account;
    return kit.SignInAnswer.reason(switch (await role.admission(account)) {
      NotAdmitted(:final reason) => reason,
      Admitted() => null,
    });
  }

  @override
  Future<kit.SignInAnswer> create() async {
    final account = fresh!;
    final method = _held.provider.name;
    created = await createAccount(
      role,
      account,
      NewCredential(method, subject: _held.subject, secret: _sealFor(account.id)),
      device,
      fields,
      method,
    );
    return kit.SignInAnswer.whether(isTrue: created is SignInRefused);
  }

  @override
  Future<void> drop() async {
    final apple = this.apple;
    final grant = this.grant;
    if (apple != null && grant != null) {
      await apple.revoke(_held.clientId, grant.refreshToken);
    }
  }

  /// The grant sealed for the credential of [accountId], or null when
  /// there is none.
  String? _sealFor(AccountId accountId) {
    final apple = this.apple;
    final grant = this.grant;
    return apple == null || grant == null ? null : apple.seal(accountId, _held.clientId, grant);
  }
}
