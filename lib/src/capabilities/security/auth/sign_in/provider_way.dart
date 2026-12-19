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

import '../tables/gen/database.dart';
import 'sign_in_result.dart';

/// What a sign-in through a provider does at the steps the kit names for
/// it: check the identity token, spend the nonce, trade Apple's code, read
/// and write the credential, and create a new account.
///
/// The kit decides the order and what each answer leads to; a way only
/// does the work and answers, and keeps what it read for the next steps.
///
/// ```dart
/// final answer = await way.identify(); // kit.SignInAnswer.identity(...)
/// ```
abstract interface class ProviderWay {
  /// Checks the identity token, answering the identity it names, null when
  /// it does not verify, or that the provider cannot be reached.
  Future<kit.SignInAnswer> identify();

  /// Spends the nonce presented, answering whether it was spent.
  Future<kit.SignInAnswer> spendNonce();

  /// Trades Apple's authorization code, answering the person of the grant,
  /// null when Apple refused the code, or that Apple cannot be reached.
  Future<kit.SignInAnswer> exchange();

  /// Reads the credential of [method] that names [subject], answering the
  /// account it links.
  Future<kit.SignInAnswer> linked(String method, {required String subject});

  /// Seals the grant again in the credential just read for [account].
  Future<void> reseal(Account account);

  /// Links the identity to [holder], answering whether the credential was
  /// written.
  Future<kit.SignInAnswer> link(Account holder);

  /// Asks whether the role admits a new account holding [email], answering
  /// the reason it does not.
  Future<kit.SignInAnswer> admit({String? email});

  /// Creates the account just admitted, answering whether it was refused.
  Future<kit.SignInAnswer> create();

  /// Revokes the grant.
  Future<void> drop();

  /// How the creation of the account ended.
  SignInResult get created;
}
