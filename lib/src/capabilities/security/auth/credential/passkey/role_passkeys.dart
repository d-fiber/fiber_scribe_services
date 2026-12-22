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

import 'dart:convert';

import 'package:engine/kit.dart' as kit;

import '../../../../../types/scope/caller.dart';
import '../../../../../types/values/identifier.dart';
import '../../../../primitives/rate_limit/rate_decision.dart';
import '../../account/caller_account.dart';
import '../../account/change/account_change.dart';
import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../limits/auth_limits.dart';
import '../../message/mail/auth_notice.dart';
import '../../runtime/auth_runtime.dart';
import '../../tables/gen/database.dart';
import '../../token/token_purpose.dart';
import 'passkey_sign_in.dart';

/// The passkeys of the accounts of one role, which their owners add from a
/// session, list and remove.
///
/// A passkey signs in with a fingerprint, a face or a PIN, with no password
/// to steal and no code to phish: the browser writes the origin of the page
/// into what it signs, so a page that imitates the site gets nothing it
/// can use. It counts as both factors at once, so a sign-in by passkey asks
/// for no authenticator app. Adding and removing one asks a session whose
/// owner proved who they are in the last ten minutes.
///
/// ```dart
/// final caller = context.caller.account!;
/// final creation = await Auth.user.passkeys.creationOptions(caller) as PasskeyCreation;
/// // the client calls navigator.credentials.create({publicKey: creation.options})
/// await Auth.user.passkeys.register(caller, body.credential, name: 'Phone');
/// ```
final class RolePasskeys {
  /// The passkeys of accounts of [role].
  RolePasskeys(this.role);

  /// The role whose accounts these are.
  final AuthClient role;

  /// The options a new passkey of the account of [caller] needs
  /// ([PasskeyCreation]), with a challenge of five minutes for this
  /// session.
  ///
  /// The passkey must be discoverable and verify its user; ES256 and RS256
  /// are offered, and the passkeys the account has are excluded, so the
  /// same authenticator is not added twice. Ten an hour are started for
  /// one account at most. Throws a [StateError] when the project serves no
  /// passkey (`PASSKEY_RP_ID` and `PUBLIC_URL` both unset).
  Future<AccountChange> creationOptions(AuthenticatedCaller caller) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    final webauthn = runtime.webauthn;
    if (!await runtime.sessions.isRecent(session, account.id)) {
      return const ChangeRefused(ChangeRefusal.reauthenticationRequired);
    }
    if (await AuthLimits.firstLimited([
          (
            AuthLimits.passkeyRegistration(role.name),
            AuthLimits.accountBucket(account.id),
          ),
        ])
        case final Limited limited) {
      return ChangeRefused.limited(limited);
    }
    final challenge = await runtime.tokens.challenge(
      role: role.name,
      purpose: TokenPurpose.passkeyRegistration,
      deviceKey: session,
      accountId: account.id,
    );
    final options = kit.passkeyCreationOptions(
      challenge,
      rpId: webauthn.rpId,
      rpName: runtime.issuerOf(role),
      account: account.id,
      email: account.email,
      phone: account.phone,
      excluded: [for (final passkey in await runtime.passkeys.of(account.id)) passkey.credentialId],
    );
    return PasskeyCreation(jsonDecode(options) as Map<String, Object?>);
  }

  /// Adds the passkey [credential] made for the challenge of
  /// [creationOptions], named [name], to the account of [caller].
  ///
  /// [credential] is the JSON of `PublicKeyCredential.toJSON()`. The
  /// client data must be a creation for this session's challenge and
  /// origin, and the authenticator data must be made for the domain, with
  /// the user present and verified, and a key ES256 or RS256; anything else
  /// answers [ChangeRefusal.invalidCredentials]. A passkey already
  /// registered, or a twenty-first, answers [ChangeRefusal.unavailable].
  /// The owner receives the notice [AuthNoticeKind.passkeyAdded].
  Future<AccountChange> register(
    AuthenticatedCaller caller,
    Map<String, Object?> credential, {
    String? name,
  }) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    final json = passkeyJson(credential);
    final opened = kit.passkeyRegistrationOpen(json, domain: runtime.passkeyDomain, name: name);
    switch (opened.opening) {
      case kit.PasskeyOpening.invalidName:
        return const ChangeRefused(ChangeRefusal.invalidInput);
      case kit.PasskeyOpening.unserved:
        throw AuthRuntime.unserved();
      case kit.PasskeyOpening.unsigned:
        return const ChangeRefused(ChangeRefusal.invalidCredentials);
      case kit.PasskeyOpening.signed:
        break;
    }
    final token = await runtime.tokens.spendChallenge(
      opened.challenge!,
      role: role.name,
      purpose: TokenPurpose.passkeyRegistration,
      deviceKey: session,
    );
    final checked = kit.passkeyRegistrationCheck(
      json,
      domain: runtime.webauthn,
      tokenAccount: token?.accountId,
      account: account.id,
    );
    if (checked == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    if (await runtime.passkeys.add(account.id, checked, name: name) == null) {
      return const ChangeRefused(ChangeRefusal.unavailable);
    }
    await runtime.messages.notify(role, account, AuthNoticeKind.passkeyAdded);
    return const Changed();
  }

  /// The passkeys of [accountId], the most recently made first; none when
  /// the account is not of this role, or [accountId] is not an identifier
  /// scribe writes, such as a path segment a route passes as it came.
  Future<List<Passkey>> of(AccountId accountId) async {
    if (!Identifier.isValid(accountId)) return const [];
    final account = await accountTable.find(accountId);
    if (account?.role != role.name) return const [];
    return AuthCapability.runtime.passkeys.of(accountId);
  }

  /// Removes the passkey [passkeyId] of the account of [caller].
  ///
  /// A passkey of another account, or an identifier that is not one scribe
  /// writes, answers [ChangeRefusal.invalidInput]. The owner receives the
  /// notice [AuthNoticeKind.passkeyRemoved].
  Future<AccountChange> remove(
    AuthenticatedCaller caller,
    PasskeyId passkeyId,
  ) async {
    final found = await callerAccount(role, caller);
    if (found == null) {
      return const ChangeRefused(ChangeRefusal.invalidCredentials);
    }
    final (account, session) = found;
    final runtime = AuthCapability.runtime;
    if (!await runtime.sessions.isRecent(session, account.id)) {
      return const ChangeRefused(ChangeRefusal.reauthenticationRequired);
    }
    if (!Identifier.isValid(passkeyId) || !await runtime.passkeys.remove(account.id, passkeyId)) {
      return const ChangeRefused(ChangeRefusal.invalidInput);
    }
    await runtime.messages.notify(role, account, AuthNoticeKind.passkeyRemoved);
    return const Changed();
  }
}
