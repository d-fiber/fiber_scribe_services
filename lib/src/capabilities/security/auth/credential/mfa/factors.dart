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

import '../../../../../clients/postgres/table/write/write_result.dart';
import '../../../../../process/policy/policy.dart';
import '../../../../../types/values/clock.dart';
import '../../../../../types/values/identifier.dart';
import '../../tables/gen/database.dart';

/// The second factors of the accounts: an authenticator app each, and its
/// recovery codes.
///
/// `AuthCapability.open` builds one for the server. The kit of the engine
/// draws the secret of an app and seals it under a key derived from the
/// token secret, bound to its account, and draws the recovery codes, kept
/// as an HMAC under the same secret, so a copy of the tables gives neither.
/// A code of an app is accepted for its step and the steps just before and
/// after, once: only for a step later than the last one accepted.
///
/// ```dart
/// final factors = Factors(settings.tokenSecret);
/// final app = await factors.start(account, issuer: 'Fiber');
/// await factors.confirm(account.id, '123456'); // true once the app shows it
/// ```
final class Factors {
  /// The factors sealed and hashed under [tokenSecret].
  Factors(String tokenSecret) : _kit = kit.MfaFactors(tokenSecret);

  /// The factors of the kit, keyed with the token secret.
  final kit.MfaFactors _kit;

  /// How many recovery codes are given at once.
  static int get recoveryCodeCount => Policy.count('mfa.recovery_codes');

  /// Whether [accountId] has a confirmed authenticator app.
  Future<bool> enabled(AccountId accountId) async => (await accountTotpTable.find(accountId))?.confirmedAt != null;

  /// Starts a new authenticator app for [account], named by [issuer], in
  /// place of an unconfirmed one, and answers its secret in base32 and the
  /// address its QR code carries, which names the account by its email, or
  /// else its phone, or else its identifier.
  ///
  /// The app asks nothing at sign-in until [confirm] accepts a first code.
  /// Throws a [StateError] when the row cannot be written.
  Future<NewTotpApp> start(Account account, {required String issuer}) async {
    final app = _kit.newApp(account.id, email: account.email, phone: account.phone, issuer: issuer);
    final written = await accountTotpTable.upsert(
      AccountTotpDraft(accountId: account.id, secret: app.sealed, lastStep: 0, createdAt: Clock.now()),
    );
    if (written case Rejected(:final refusal)) {
      throw StateError('A factor could not be written: ${refusal.message}');
    }
    return NewTotpApp(secret: app.secret, uri: Uri.parse(app.uri));
  }

  /// Whether [code] is the current code of the unconfirmed app of
  /// [accountId], which it confirms when it is.
  Future<bool> confirm(AccountId accountId, String code) => _accept(accountId, code, isConfirming: true);

  /// Whether [code] is the current code of the confirmed app of
  /// [accountId], spent from now on.
  Future<bool> verify(AccountId accountId, String code) => _accept(accountId, code, isConfirming: false);

  /// A new set of recovery codes for [accountId], in place of the ones it
  /// had, as its owner reads them once.
  ///
  /// Throws a [StateError] when the rows cannot be written.
  Future<List<String>> newRecoveryCodes(AccountId accountId) async {
    final codes = _kit.newRecoveryCodes();
    await recoveryCodeTable.where((o) => o.accountId.eq(accountId)).delete();
    final written = await recoveryCodeTable.insertAll([
      for (final code in codes)
        RecoveryCodeDraft(id: RecoveryCodeId(Identifier.next()), accountId: accountId, codeHash: code.digest),
    ]);
    if (written case Rejected(:final refusal)) {
      throw StateError('Recovery codes could not be written: ${refusal.message}');
    }
    return [for (final code in codes) code.code];
  }

  /// Whether [code], typed in upper or lower case, with spaces or dashes,
  /// is a recovery code of [accountId], which is spent: one statement
  /// removes it, so a code presented twice at once opens once.
  Future<bool> spendRecoveryCode(AccountId accountId, String code) async {
    final digest = _kit.recoveryCodeDigest(code);
    if (digest == null) return false;
    final removed = await recoveryCodeTable
        .where(
          (o) => o
            ..accountId.eq(accountId)
            ..codeHash.eq(digest),
        )
        .delete();
    return switch (removed) {
      Written(value: 1) => true,
      _ => false,
    };
  }

  /// How many recovery codes [accountId] has left.
  Future<int> recoveryCodesLeft(AccountId accountId) async =>
      (await recoveryCodeTable.where((o) => o.accountId.eq(accountId)).limit(recoveryCodeCount).get()).length;

  /// Removes the app and the recovery codes of [accountId].
  Future<void> remove(AccountId accountId) async {
    await accountTotpTable.where((o) => o.accountId.eq(accountId)).delete();
    await recoveryCodeTable.where((o) => o.accountId.eq(accountId)).delete();
  }

  /// Whether [code] is the current code of the app of [accountId] that is
  /// confirmed, or not yet when [isConfirming], and spends its step,
  /// confirming the app when [isConfirming].
  ///
  /// The step is written only when it is later than the last one accepted,
  /// in the same statement, so a code is accepted once even when presented
  /// twice at once.
  Future<bool> _accept(AccountId accountId, String code, {required bool isConfirming}) async {
    final factor = await accountTotpTable.find(accountId);
    final now = Clock.now();
    final step = _kit.accept(
      accountId,
      factor == null
          ? null
          : kit.MfaApp(sealed: factor.secret, isConfirmed: factor.confirmedAt != null, lastStep: factor.lastStep),
      isConfirming: isConfirming,
      code: code,
      now: now,
    );
    if (step == null) return false;
    final spent = await accountTotpTable.where((o) => o.accountId.eq(accountId)..lastStep.lt(step)).update((o) {
      o.lastStep(step);
      if (isConfirming) o.confirmedAt(now);
      return o;
    });
    return switch (spent) {
      Written(value: 1) => true,
      _ => false,
    };
  }
}

/// An authenticator app [Factors.start] began, before its first code
/// confirms it.
///
/// ```dart
/// final app = await factors.start(account, issuer: 'Fiber');
/// showQrCode(app.uri);
/// ```
final class NewTotpApp {
  /// An app of [secret], whose QR code carries [uri].
  const NewTotpApp({required this.secret, required this.uri});

  /// The secret of the app, in base32, for a person who types it.
  final String secret;

  /// The `otpauth://` address a QR code carries.
  final Uri uri;
}
