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

import '../../../../process/policy/policy.dart';

/// What a one-time token is for: the code of a new device, a password
/// reset, an email proof, the code of a sign-up or of a sign-in without
/// password, by email or by SMS, the code that proves the owner of a
/// session again, the code that proves a new address, the ticket of a
/// sign-in that waits for its second factor, the challenge a passkey
/// signs, or the nonce an identity token carries, each with its own
/// lifetime.
///
/// The purpose is stored by its name in `__pending_tokens__`, so a token
/// spent for another purpose than its own finds nothing, and it names the
/// email that carries the token.
///
/// ```dart
/// TokenPurpose.passwordReset.lifetime; // 30 minutes
/// TokenPurpose.passwordReset.linkPage; // reset-password
/// ```
enum TokenPurpose {
  /// The code that confirms a sign-in from a device not trusted yet, spent
  /// within ten minutes.
  signIn('tokens.sign_in_lifetime_ms'),

  /// The link that sets a new password, spent within thirty minutes on the
  /// page `reset-password` of the application.
  passwordReset('tokens.password_reset_lifetime_ms', linkPage: 'reset-password'),

  /// The link that proves the owner of an email, spent within a day on the
  /// page `verify-email` of the application.
  emailVerification('tokens.email_verification_lifetime_ms', linkPage: 'verify-email'),

  /// The code that proves the address of a sign-up before its account is
  /// created, spent within fifteen minutes.
  signUp('tokens.sign_up_lifetime_ms'),

  /// The code sent to the address of an account to sign in without a
  /// password, spent within ten minutes.
  emailSignIn('tokens.email_sign_in_lifetime_ms'),

  /// The code sent by SMS to the phone of an account to sign in, spent
  /// within ten minutes.
  phoneSignIn('tokens.phone_sign_in_lifetime_ms'),

  /// The code sent by SMS that proves a phone before its account is
  /// created, spent within ten minutes.
  phoneSignUp('tokens.phone_sign_up_lifetime_ms'),

  /// The code, by email or by SMS, that proves again the owner of a session
  /// before a sensitive change, spent within ten minutes.
  reauthentication('tokens.reauthentication_lifetime_ms'),

  /// The code sent to the new email of an account, which proves it before
  /// it replaces the old one, spent within fifteen minutes.
  emailChange('tokens.email_change_lifetime_ms'),

  /// The code sent by SMS to the new phone of an account, which proves it
  /// before it replaces the old one, spent within ten minutes.
  phoneChange('tokens.phone_change_lifetime_ms'),

  /// The ticket of a sign-in whose first factor passed and which waits for
  /// the code of its authenticator app, spent within five minutes.
  secondFactor('tokens.second_factor_lifetime_ms'),

  /// The ticket of a sign-in in a role that requires a second factor, for
  /// an account that has none yet, spent once its app is confirmed, within
  /// ten minutes.
  mfaEnrollment('tokens.mfa_enrollment_lifetime_ms'),

  /// The challenge a new passkey signs when it is made, spent within five
  /// minutes.
  passkeyRegistration('tokens.passkey_registration_lifetime_ms'),

  /// The challenge a passkey signs to sign in, spent within five minutes.
  passkeySignIn('tokens.passkey_sign_in_lifetime_ms'),

  /// The nonce the server hands a device before a sign-in through Google,
  /// Apple or an OpenID Connect provider, which the identity token of that
  /// sign-in carries, spent by it within ten minutes.
  providerNonce('tokens.provider_nonce_lifetime_ms');

  /// A purpose whose tokens live as long as the engine holds under
  /// [_lifetime], sent as a link to [linkPage] when given, as a code
  /// otherwise.
  const TokenPurpose(this._lifetime, {this.linkPage});

  /// The name of the lifetime of this purpose in the policy table of the
  /// engine.
  final String _lifetime;

  /// How long a token of this purpose can be spent, as the engine holds
  /// it, so that every instance issues tokens that end at the same time.
  Duration get lifetime => Policy.duration(_lifetime);

  /// The page of the application, under `PUBLIC_URL`, that spends a link of
  /// this purpose, or null for a purpose sent as a code, a ticket, a
  /// challenge or a nonce.
  final String? linkPage;
}
