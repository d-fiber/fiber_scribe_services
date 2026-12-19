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

import '../../auth_client.dart';
import '../../device/device_proof.dart';
import '../../sign_in/sign_in_result.dart';
import '../../sign_in/sign_in_steps.dart';

/// Signs in to [role] with [email] and [password], from [device]; the
/// work of `SignIn.password`.
///
/// The steps come in this order, each for a reason: the limiter of the
/// caller; the limiter of the person aimed at, which counts the attempt
/// before any password is tried, so that attempts sent at once are bounded
/// by its ten failures a quarter of an hour; the account of this role that
/// holds the address, an account of another role never being found; the
/// password, checked even for an unknown address against a decoy so that
/// both take the same time. A success gives its attempt back to the person
/// aimed at, so only failures stay counted. Then the hash is redone when
/// its parameters changed, and
/// come the ban, the admission of the role, the challenge of a device
/// not trusted yet, and the session.
///
/// ```dart
/// final result = await signInWithPassword(role, 'ada@example.com', 'a long password', device);
/// ```
Future<SignInResult> signInWithPassword(
  AuthClient role,
  String email,
  String password,
  DeviceProof device,
) async => (await runSignIn(role, kit.SignInEntry.password(email), device, password: password))!;
