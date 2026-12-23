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
import '../../auth_client.dart';
import '../../contact/contact.dart';
import '../../message/mail/auth_notice.dart';
import 'account_change.dart';
import 'change_steps.dart';

/// What the owner of an account of one role changes about it: its email,
/// its phone, or its existence.
///
/// Each change is asked on a session whose owner proved who they are in
/// the last ten minutes (`Auth.user.reauthenticate`); otherwise it answers
/// `ChangeRefusal.reauthenticationRequired`. A new email or phone is proven
/// by a code sent to it, for this session only, before it replaces the old
/// one, so nobody moves an account to an address they do not hold. Once a
/// change is done, the other sessions of the account close, the old email
/// hears of it, and `AuthCapability.onContactChanged` or
/// `onAccountDeleted` is told.
///
/// ```dart
/// final caller = context.caller.account!;
/// final sent = await Auth.user.account.requestEmailChange(caller, 'ada@new.example') as CodeSent;
/// await Auth.user.account.confirmEmailChange(caller, sent.challenge, '123456');
/// await Auth.user.account.delete(caller);
/// ```
final class AccountChanges {
  /// The changes of accounts of [role].
  AccountChanges(this.role);

  /// The role whose accounts these are.
  final AuthClient role;

  /// Sends a code to [email] that proves it before it replaces the email
  /// of the account of [caller].
  ///
  /// It answers [CodeSent], or refuses: [ChangeRefusal.invalidInput] for a
  /// malformed address or the current one, [ChangeRefusal.unavailable] for
  /// an address another account of the role holds, and
  /// [ChangeRefusal.tooManyAttempts] past three changes an hour. Throws a
  /// [StateError] when no email can be sent.
  Future<AccountChange> requestEmailChange(
    AuthenticatedCaller caller,
    String email,
  ) => _request(caller, email, Contact.email);

  /// Replaces the email of the account of [caller] with the address the
  /// code of [challenge] proved, as [code] confirms.
  ///
  /// The address counts as verified, the other sessions of the account
  /// close, the old address receives the notice
  /// [AuthNoticeKind.emailChanged], and the pending codes and links sent to
  /// it stop working, since they prove an address the account no longer
  /// holds.
  Future<AccountChange> confirmEmailChange(
    AuthenticatedCaller caller,
    String challenge,
    String code,
  ) => _confirm(caller, challenge, code, Contact.email);

  /// Sends a code by SMS to [phone] that proves it before it replaces the
  /// phone of the account of [caller], or gives the account its first one.
  ///
  /// It refuses as [requestEmailChange] does, and also a number outside
  /// the prefixes of the role; the SMS counts on the limits of its number
  /// and on the hourly budget of the role. Throws a [StateError] when no
  /// SMS can be sent.
  Future<AccountChange> requestPhoneChange(
    AuthenticatedCaller caller,
    String phone,
  ) => _request(caller, phone, Contact.phone);

  /// Replaces the phone of the account of [caller] with the number the
  /// code of [challenge] proved, as [code] confirms.
  ///
  /// The number counts as verified, the other sessions of the account
  /// close, and the email of the account, when it has one, receives the
  /// notice [AuthNoticeKind.phoneChanged].
  Future<AccountChange> confirmPhoneChange(
    AuthenticatedCaller caller,
    String challenge,
    String code,
  ) => _confirm(caller, challenge, code, Contact.phone);

  /// Deletes the account of [caller], with its credentials, devices,
  /// sessions, bans and pending tokens, and tells
  /// `AuthCapability.onAccountDeleted`.
  ///
  /// The rows the project keeps for the account are the project's to
  /// remove, from that callback.
  Future<AccountChange> delete(AuthenticatedCaller caller) =>
      runChange(kit.ChangeEntry.deleteAccount, role: role, caller: caller);

  /// Sends the code that proves [raw], an address of [contact], once the
  /// kit finds the session recent, the address new to the account, free in
  /// the role and within its limits.
  ///
  /// A malformed address reaches the kit as none, which refuses it.
  Future<AccountChange> _request(AuthenticatedCaller caller, String raw, Contact contact) => runChange(
    kit.ChangeEntry.requestContactChange,
    role: role,
    caller: caller,
    contact: _kitContact(contact),
    text: contact.normalize(role, raw),
  );

  /// Spends the code of [challenge] that proves a new address of [contact]
  /// for the session of [caller], as the kit orders it, writes the address
  /// and tells whom it concerns.
  Future<AccountChange> _confirm(AuthenticatedCaller caller, String challenge, String code, Contact contact) =>
      runChange(
        kit.ChangeEntry.confirmContactChange,
        role: role,
        caller: caller,
        contact: _kitContact(contact),
        challenge: challenge,
        code: code,
      );
}

/// [contact] as the kit names it.
kit.ChangeContact _kitContact(Contact contact) => switch (contact) {
  EmailContact() => kit.ChangeContact.email,
  PhoneContact() => kit.ChangeContact.phone,
};
