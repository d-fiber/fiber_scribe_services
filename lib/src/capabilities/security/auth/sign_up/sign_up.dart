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
import '../message/mail/auth_notice.dart';
import '../sign_in/pending_sign_up.dart' as pending;
import '../sign_in/sign_in_result.dart';
import '../sign_in/sign_in_steps.dart';

/// The ways to create an account of one role.
///
/// A project reaches it through [AuthClient.signUp].
///
/// ```dart
/// final result = await Auth.user.signUp.password(
///   email: 'ada@example.com',
///   password: 'a long password',
///   device: DeviceProof('device-0001'),
///   fields: {'first_name': 'Ada'},
/// );
/// ```
final class SignUp {
  /// The ways to create accounts of [role].
  SignUp(this.role);

  /// The most bytes the fields of a sign-up that waits for its code take
  /// once written as JSON, since they wait in the database.
  static const int maxPendingFields = pending.maxPendingFields;

  /// The role these ways create.
  final AuthClient role;

  /// Creates an account with [email] and [password], writes the rows of
  /// the project with [fields], trusts [device], and opens a session; or,
  /// in a role that requires a verified email, sends a code first.
  ///
  /// The limiters come first, then the admission of the role, then the
  /// hash of the password, computed outside any transaction to keep it
  /// short.
  ///
  /// By default the account is created at once (`createAccount`), and a
  /// link that proves the email is sent once it exists, when the mail can
  /// send it. An email already in use answers [SignInRefusal.unavailable],
  /// which a sign-up that opens a session cannot hide.
  ///
  /// In a role that calls `requireVerifiedEmail`, it answers
  /// [ChallengeRequired] whether the address is free or not, and creates
  /// nothing yet: a free address receives a code, which `signIn.confirm`
  /// spends to create the account with this password and these [fields];
  /// the owner of a taken address receives the notice
  /// [AuthNoticeKind.accountExists], and the challenge answered names no
  /// code. Fields that JSON cannot write, or that take more than
  /// [maxPendingFields] bytes, answer [SignInRefusal.invalidInput]. When no
  /// email can be sent it answers [SignInRefusal.mailUnavailable], before
  /// any limiter.
  ///
  /// An email or a password of the wrong form answers
  /// [SignInRefusal.invalidInput], an address the mail cannot carry, such
  /// as `ada@example.com.`, included, and a password found in a leak, in a
  /// role that refuses them, [SignInRefusal.breachedPassword], whatever
  /// the address.
  Future<SignInResult> password({
    required String email,
    required String password,
    required DeviceProof device,
    Map<String, Object?> fields = const {},
  }) async => (await runSignIn(
    role,
    kit.SignInEntry.signUp(email, password: password, isProvingFirst: role.verifiesEmailFirst),
    device,
    password: password,
    fields: fields,
  ))!;

  /// The JSON a sign-up waiting for its code keeps until it is confirmed:
  /// the password [hash], when it has one, and the [fields] of the
  /// project; or null when the fields cannot be written or take more than
  /// [maxPendingFields] bytes.
  static String? pendingSignUp(String? hash, Map<String, Object?> fields) => pending.pendingSignUp(hash, fields);
}
