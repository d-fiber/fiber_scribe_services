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

import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../device/device_proof.dart';
import '../../sign_in/sign_in_result.dart';
import '../../sign_in/sign_in_steps.dart';

/// The options a passkey of [role] needs to sign in from [device]
/// ([PasskeyChallenge]), with a challenge of five minutes held by the
/// device.
///
/// No credential is listed: the platform offers every passkey it holds for
/// the domain, so the person picks an account without typing an address,
/// and the server learns nothing of who holds one before the signature.
/// The limiter of the caller counts each call as a sign-in. Throws a
/// [StateError] when the project serves no passkey.
Future<SignInResult> passkeyOptionsOf(
  AuthClient role,
  DeviceProof device,
) async => (await runSignIn(
  role,
  kit.SignInEntry.passkeyOptions(isServed: AuthCapability.runtime.passkeyDomain != null),
  device,
))!;

/// Signs in to [role] with the passkey [credential], the JSON of
/// `PublicKeyCredential.toJSON()` answering [passkeyOptionsOf], from
/// [device].
///
/// The client data must be a sign-in for this device's challenge and an
/// origin of the project; the authenticator data must be made for the
/// domain, with the user present and verified; the signature must be the
/// passkey's, over the authenticator data and the hash of the client data;
/// and a passkey that counts must count past its last use, or a copy of it
/// is at work and the sign-in is refused and logged. Any failure answers
/// [SignInRefusal.invalidCredentials]. The challenge is spent first, so it
/// signs one sign-in at most. Then come the ban and the condition of the
/// role, and the session, with no second factor asked, since the passkey
/// verified its user; an unknown device is trusted, and its owner gets the
/// notice of a new device. Throws a [StateError] when the project serves
/// no passkey.
Future<SignInResult> signInWithPasskey(
  AuthClient role,
  Map<String, Object?> credential,
  DeviceProof device,
) async => (await runSignIn(
  role,
  kit.SignInEntry.passkey(AuthCapability.runtime.passkeyDomain, credential: passkeyJson(credential)),
  device,
))!;

/// [credential] in JSON, where a value JSON cannot hold reads as a list,
/// which no field of a passkey accepts.
String passkeyJson(Map<String, Object?> credential) => jsonEncode(credential, toEncodable: (_) => const <Object?>[]);
