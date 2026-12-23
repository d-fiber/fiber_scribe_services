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

import '../../../../../types/scope/caller.dart';
import '../../../../../types/values/identifier.dart';
import '../../account/change/account_change.dart';
import '../../account/change/change_steps.dart';
import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../message/mail/auth_notice.dart';
import '../../tables/gen/database.dart';

/// The authenticator app of the accounts of one role, which their owners
/// add, confirm and remove from a session.
///
/// Once an app is confirmed, every way into the account, a password, a code
/// by email or SMS, Google or Apple, asks for its code too
/// (`MfaRequired`), so a stolen password or a phished code opens nothing
/// without the phone that holds the app. Adding, removing an app and making
/// new recovery codes ask a session whose owner proved who they are in the
/// last ten minutes; confirming the first code proves the app instead.
///
/// ```dart
/// final caller = context.caller.account!;
/// final started = await Auth.user.mfa.enrollTotp(caller) as TotpStarted;
/// // show started.uri as a QR code
/// final codes = await Auth.user.mfa.confirmTotp(caller, '123456') as RecoveryCodesIssued;
/// ```
final class RoleMfa {
  /// The authenticator apps of accounts of [role].
  RoleMfa(this.role);

  /// The role whose accounts these are.
  final AuthClient role;

  /// Starts an authenticator app for the account of [caller], and answers
  /// its secret and the address its QR code carries ([TotpStarted]).
  ///
  /// The app asks nothing until [confirmTotp] accepts a first code. An
  /// account that already has a confirmed app answers
  /// [ChangeRefusal.unavailable]: its owner removes the old one first, so
  /// that a stolen session cannot swap the app for its own.
  Future<AccountChange> enrollTotp(AuthenticatedCaller caller) =>
      runChange(kit.ChangeEntry.enrollApp, role: role, caller: caller);

  /// Confirms the app [enrollTotp] started with its first [code], and
  /// answers its recovery codes, shown once ([RecoveryCodesIssued]).
  ///
  /// A wrong code answers [ChangeRefusal.invalidCredentials], and counts on
  /// the five wrong second factors a quarter of an hour of the account:
  /// each code is counted before it is checked and given back when it is
  /// right, so codes sent at once are bounded too. The owner receives the
  /// notice [AuthNoticeKind.mfaEnabled].
  Future<AccountChange> confirmTotp(AuthenticatedCaller caller, String code) =>
      runChange(kit.ChangeEntry.confirmApp, role: role, caller: caller, code: code);

  /// Removes the app and the recovery codes of the account of [caller].
  ///
  /// An account without an app answers [ChangeRefusal.invalidInput]. In a
  /// role that requires a second factor, the next sign-in asks for a new
  /// app. The owner receives the notice [AuthNoticeKind.mfaDisabled].
  Future<AccountChange> disable(AuthenticatedCaller caller) =>
      runChange(kit.ChangeEntry.removeApp, role: role, caller: caller);

  /// Replaces the recovery codes of the account of [caller], and answers
  /// the new ones, shown once ([RecoveryCodesIssued]).
  ///
  /// An account without an app answers [ChangeRefusal.invalidInput].
  Future<AccountChange> newRecoveryCodes(AuthenticatedCaller caller) =>
      runChange(kit.ChangeEntry.newRecoveryCodes, role: role, caller: caller);

  /// Whether [accountId], of this role, has a confirmed app; false for an
  /// account of another role, and for an identifier that is not one scribe
  /// writes.
  Future<bool> enabled(AccountId accountId) async =>
      await _ofRole(accountId) && await AuthCapability.runtime.factors.enabled(accountId);

  /// How many recovery codes [accountId], of this role, has left; none for
  /// an account of another role, and for an identifier that is not one
  /// scribe writes.
  Future<int> recoveryCodesLeft(AccountId accountId) async =>
      await _ofRole(accountId) ? AuthCapability.runtime.factors.recoveryCodesLeft(accountId) : 0;

  /// Whether [accountId] names an account of this role.
  ///
  /// An [accountId] that is not an identifier scribe writes, such as a path
  /// segment a route passes as it came, names none, without a query.
  Future<bool> _ofRole(AccountId accountId) async =>
      Identifier.isValid(accountId) && (await accountTable.find(accountId))?.role == role.name;
}
