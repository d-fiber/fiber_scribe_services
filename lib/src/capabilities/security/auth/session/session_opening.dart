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

import '../auth_client.dart';
import '../device/device_proof.dart';
import '../sign_in/sign_in_result.dart';
import '../sign_in/sign_in_steps.dart';
import '../tables/gen/database.dart';

/// What a way in already knows of the device a session opens on, which
/// decides whether an unknown device is challenged, reported, or trusted.
///
/// ```dart
/// DeviceCheck.challenge.challengesUnknown; // true
/// DeviceCheck.proven.provesDevice; // true
/// ```
enum DeviceCheck {
  /// A password proved the person but nothing proved the device: an
  /// unknown device gets a code to confirm, or, when no code can be sent,
  /// its owner gets the notice of a new device.
  challenge(provesDevice: false, challengesUnknown: true),

  /// A provider proved the person with its own checks: an unknown device
  /// is trusted, and its owner gets the notice of a new device.
  notice(provesDevice: false, challengesUnknown: false),

  /// A code sent to the owner was confirmed from this very device: the
  /// device is proven, and nothing more is asked or sent.
  proven(provesDevice: true, challengesUnknown: false);

  /// A check that proves the device when [provesDevice], and challenges a
  /// device not trusted yet when [challengesUnknown].
  const DeviceCheck({
    required this.provesDevice,
    required this.challengesUnknown,
  });

  /// Whether the way in proved the device itself, which then counts as
  /// known.
  final bool provesDevice;

  /// Whether a device not trusted yet must confirm a code before its
  /// session opens.
  final bool challengesUnknown;
}

/// The last steps of every way in, once the account has proven who it is:
/// admission, the second factor, the device, then the session.
///
/// The kit of the engine decides their order, the same in every language.
/// The ban comes before the condition of the role, so that no role ever
/// has to remember to check it. An account with an authenticator app
/// answers [MfaRequired]; an account without one, in a role that requires
/// it, answers [MfaEnrollmentRequired] with the secret of a new app; either
/// carries a ticket of five or ten minutes, held by [device], that keeps
/// [method] for the session it will open.
///
/// The device and the session follow. The ban and the account are read
/// again once the session is written. A ban found then closes the session
/// and answers [SignInRefusal.banned]; an account gone, moved to another
/// role, or whose email or phone, or their proof, changed since the
/// sign-in read it closes the session and answers
/// [SignInRefusal.invalidCredentials]: a change written while this sign-in
/// was under way either is seen here, or closes this session after it.
///
/// An unknown device is challenged only when [check] says nothing proved
/// it, the role asks for it, the mail can send the code, and the account
/// has an email; five codes an hour at most go to one account, after which
/// the sign-in is refused as too many attempts. An unknown device that
/// opens a session without a code sends its owner the notice of a new
/// device, unless the role mutes it. A session opened here tells
/// `AuthCapability.onSignedIn` with [method].
///
/// ```dart
/// final result = await openSession(role, account, device, check: DeviceCheck.challenge, method: 'password');
/// ```
Future<SignInResult> openSession(
  AuthClient role,
  Account account,
  DeviceProof device, {
  required DeviceCheck check,
  required String method,
}) async => (await runSignIn(
  role,
  kit.SignInEntry.open(signInAccount(account)!, check: _check(check), method: method),
  device,
  account: account,
))!;

/// The ban, the admission of the role, the device and the session of
/// [account], whose way in asks no second factor, as [openSession] does
/// them.
///
/// ```dart
/// final result = await enterSession(role, account, device, check: DeviceCheck.notice, method: 'passkey');
/// ```
Future<SignInResult> enterSession(
  AuthClient role,
  Account account,
  DeviceProof device, {
  required DeviceCheck check,
  required String method,
}) async => (await runSignIn(
  role,
  kit.SignInEntry.enter(signInAccount(account)!, check: _check(check), method: method),
  device,
  account: account,
))!;

/// The second factor [account] must give before a session of [role] opens
/// on [device], or null when it needs none, as [openSession] asks it.
Future<SignInResult?> secondFactorGate(
  AuthClient role,
  Account account,
  DeviceProof device,
  String method,
) => runSignIn(role, kit.SignInEntry.gate(signInAccount(account)!, method: method), device, account: account);

/// [check] as the kit reads it.
kit.SignInCheck _check(DeviceCheck check) => switch (check) {
  DeviceCheck.challenge => kit.SignInCheck.challenge,
  DeviceCheck.notice => kit.SignInCheck.notice,
  DeviceCheck.proven => kit.SignInCheck.proven,
};
