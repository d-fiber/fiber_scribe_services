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
import '../../../../primitives/rate_limit/rate_decision.dart';
import '../../account/change/account_change.dart';
import '../../account/change/change_steps.dart';
import '../../auth_client.dart';

/// Resetting and changing the passwords of one role.
///
/// A project reaches it through [AuthClient.passwords] and decides which
/// routes answer each call.
///
/// ```dart
/// await Auth.user.passwords.requestReset('ada@example.com');
/// final changed = await Auth.user.passwords.reset(link, 'a new long password');
/// ```
final class Passwords {
  /// The passwords of accounts of [role].
  Passwords(this.role);

  /// The role whose passwords these are.
  final AuthClient role;

  /// Sends a reset link to [email] when an account of the role holds it.
  ///
  /// The answer is the same whether the address exists or not, [Allowed]
  /// with nothing to read in it, unless a limiter refuses the request with
  /// a [Limited]: a route answers it 429, or 503 when [Limited.unavailable]
  /// says the limit could not count, with the `Retry-After` of its
  /// [Limited.retryAfter]. No link is sent when the mail cannot send it.
  ///
  /// The link is written and sent after the answer, not before it: an
  /// address an account holds would otherwise answer later than one nobody
  /// holds, by the time of a write and of a mail put in its queue, and that
  /// delay, measured over a few requests, says who has an account. Both
  /// branches answer once the account is looked up. A link that cannot be
  /// written or sent is written to the journal, never to the caller, and a
  /// server stopped in between loses it; its owner asks again.
  Future<RateDecision> requestReset(String email) async {
    final run = ChangeRun(kit.ChangeEntry.requestReset, role: role, text: email);
    await run.run();
    return run.decision ?? const Allowed(0);
  }

  /// Sets [password] for the account the reset [link] was sent for, closes
  /// all its sessions, and answers how it went.
  ///
  /// Following the link proved the owner of the email, so the email counts
  /// as verified from then on. When it was never proven before, the account
  /// may have been made by someone else with that address: everything it
  /// gained before is removed first, its passkeys, authenticator app,
  /// recovery codes, providers and trusted devices (the account is claimed). A
  /// password shorter than 8 or longer than 128
  /// characters answers [ChangeRefusal.invalidInput], and one found in a
  /// leak, in a role that refuses them, [ChangeRefusal.breachedPassword];
  /// neither spends the link, so its owner picks another password. A link
  /// unknown or spent, of an account of another role, or sent to an
  /// address the account no longer holds answers
  /// [ChangeRefusal.invalidCredentials]. The sign-in codes and reset links
  /// still pending for the account stop working, its owner receives the
  /// notice `AuthNoticeKind.passwordChanged`, and
  /// `AuthCapability.onPasswordChanged` is told with the method `reset`.
  ///
  /// ```dart
  /// final result = await Auth.user.passwords.reset(body.token, body.password);
  /// ```
  Future<AccountChange> reset(String link, String password) =>
      runChange(kit.ChangeEntry.resetPassword, role: role, text: password, link: link);

  /// Replaces the password of the account of [caller] when [current] is
  /// right, closes its other sessions, and answers how it went.
  ///
  /// A [next] password of the wrong length answers
  /// [ChangeRefusal.invalidInput], one found in a leak, in a role that
  /// refuses them, [ChangeRefusal.breachedPassword]. A wrong [current], an
  /// account without a password or a caller of another role answers
  /// [ChangeRefusal.invalidCredentials]. The limiter of the caller counts
  /// each call as a sign-in, and five wrong ones in a quarter of an hour
  /// block the account's changes, so that a stolen access token cannot be
  /// used to guess the password: each attempt is counted before [current]
  /// is checked and given back when it is right, so attempts sent at once
  /// are bounded too, and while blocked it answers
  /// [ChangeRefusal.tooManyAttempts] without checking. The sign-in codes
  /// and reset links still pending stop working, the owner receives the
  /// notice `AuthNoticeKind.passwordChanged`, and
  /// `AuthCapability.onPasswordChanged` is told with the method `password`.
  ///
  /// ```dart
  /// await Auth.user.passwords.change(context.caller.account!, current: old, next: fresh);
  /// ```
  Future<AccountChange> change(
    AuthenticatedCaller caller, {
    required String current,
    required String next,
  }) => runChange(kit.ChangeEntry.changePassword, role: role, caller: caller, text: next, password: current);

  /// Sets [password] as the password of the account of [caller], whether it
  /// had one or not, closes its other sessions, and answers how it went.
  ///
  /// An account made by a code or by Google has no password to give back
  /// to [change]; its owner sets one here instead, on a session where they
  /// proved who they are in the last ten minutes, otherwise it answers
  /// [ChangeRefusal.reauthenticationRequired]. A password of the wrong
  /// length answers [ChangeRefusal.invalidInput], one found in a leak, in a
  /// role that refuses them, [ChangeRefusal.breachedPassword]. The pending
  /// sign-in codes and reset links stop working, the owner receives the
  /// notice `AuthNoticeKind.passwordChanged`, and
  /// `AuthCapability.onPasswordChanged` is told with the method
  /// `password`.
  ///
  /// ```dart
  /// await Auth.user.passwords.set(context.caller.account!, 'a long password');
  /// ```
  Future<AccountChange> set(AuthenticatedCaller caller, String password) =>
      runChange(kit.ChangeEntry.setPassword, role: role, caller: caller, text: password);
}
