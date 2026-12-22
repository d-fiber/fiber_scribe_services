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

import '../../../../types/scope/caller.dart';
import '../account/change/account_change.dart';
import '../account/change/change_steps.dart';
import '../auth_client.dart';

/// The proof, asked again of the owner of a session, that lets it make a
/// sensitive change.
///
/// A session lives for weeks, on a phone that may be left unlocked or
/// stolen. Replacing the email or the phone, setting a password, or
/// deleting the account hands the account over or ends it, so these ask
/// that the owner proved who they are on this session in the last ten
/// minutes: at sign-in, or here, with the password or with a code sent to
/// the email, or by SMS to the phone of an account that has no email.
///
/// A change refused with `ChangeRefusal.reauthenticationRequired` is tried
/// again once one of these succeeded.
///
/// ```dart
/// final caller = context.caller.account!;
/// await Auth.user.reauthenticate.password(caller, 'the password');
/// // or
/// final sent = await Auth.user.reauthenticate.sendCode(caller) as CodeSent;
/// await Auth.user.reauthenticate.confirm(caller, sent.challenge, '123456');
/// ```
final class Reauthentication {
  /// The reauthentication of sessions of [role].
  Reauthentication(this.role);

  /// The role whose sessions these are.
  final AuthClient role;

  /// Proves the owner of the session of [caller] again with [password].
  ///
  /// The limiter of the caller counts each call as a sign-in, and five
  /// wrong passwords in a quarter of an hour block the account's proofs,
  /// the same budget as a change of password, so a stolen access token
  /// gives no way to guess the password. Each attempt is counted before the
  /// password is checked and given back when it is right, so attempts sent
  /// at once are bounded too. An account without a password, or a wrong
  /// one, answers [ChangeRefusal.invalidCredentials].
  Future<AccountChange> password(
    AuthenticatedCaller caller,
    String password,
  ) => runChange(kit.ChangeEntry.reauthenticate, role: role, caller: caller, password: password);

  /// Sends the owner of the session of [caller] a code that proves them
  /// again: to the email of the account, or by SMS to its phone when it has
  /// no email.
  ///
  /// The code works for this session only. It counts on the limits of any
  /// code sent to that address: the caller's codes of that contact, the
  /// codes sent to the address and, by SMS, the hourly budget of the role,
  /// since a stolen session must not run up a bill nor flood a phone; and
  /// five codes an hour go to one account at most, the budget of the codes
  /// of new devices. An account with neither an email nor a phone answers
  /// [ChangeRefusal.invalidInput].
  Future<AccountChange> sendCode(AuthenticatedCaller caller) =>
      runChange(kit.ChangeEntry.sendReauthenticationCode, role: role, caller: caller);

  /// Proves the owner of the session of [caller] again with the [code] of
  /// [challenge], which [sendCode] sent for this session.
  ///
  /// The limiter of the caller counts each confirmation as a sign-in; a
  /// code takes five wrong guesses. A code sent for another session, or to
  /// an address the account no longer holds, answers
  /// [ChangeRefusal.invalidCredentials].
  Future<AccountChange> confirm(
    AuthenticatedCaller caller,
    String challenge,
    String code,
  ) => runChange(kit.ChangeEntry.confirmReauthentication, role: role, caller: caller, challenge: challenge, code: code);
}
