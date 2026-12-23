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

import '../../tables/gen/database.dart';
import '../change/account_change.dart';
import '../change/change_steps.dart';

/// Deletes [accountId] with everything that hangs on it, revokes its
/// authorization at Apple, tells `AuthCapability.onAccountDeleted`, and
/// answers whether it existed; the work of `AuthCapability.deleteAccount`.
///
/// Its sessions close first, so its access tokens stop working within ten
/// seconds. The credential of Apple is read before the rows go, and its
/// refresh token revoked once they are gone: a revocation that fails, or
/// an account linked before the project set a key of Sign in with Apple,
/// deletes the account all the same and writes a warning naming it.
///
/// ```dart
/// final existed = await deleteAccountOf(AccountId(id));
/// ```
Future<bool> deleteAccountOf(AccountId accountId) async =>
    await runChange(kit.ChangeEntry.purgeAccount, account: accountId) is Changed;
