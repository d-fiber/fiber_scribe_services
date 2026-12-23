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

import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../tables/gen/database.dart';
import '../change/account_change.dart';
import '../change/change_steps.dart';

/// Moves [accountId] to [role], closes every session of the account, and
/// tells `AuthCapability.onRoleChanged`; the work of
/// `AuthCapability.changeRole`, whose comment says why every session
/// closes.
///
/// The account, its credentials and its tokens change in one transaction,
/// conditioned on the role read first. It answers [Changed];
/// [ChangeRefusal.invalidInput] for an account that does not exist or is
/// already in [role], or that left the role it was read in meanwhile; and
/// [ChangeRefusal.unavailable], changing nothing, when an account of
/// [role] already holds its email, its phone or its identity at a
/// provider. Throws an [ArgumentError] for a role `AuthCapability.open`
/// was not given.
///
/// ```dart
/// final result = await moveToRole(AccountId(id), Auth.admin);
/// ```
Future<AccountChange> moveToRole(AccountId accountId, AuthClient role) async {
  if (!identical(AuthCapability.runtime.roles[role.name], role)) {
    throw ArgumentError.value(role.name, 'role', 'is not an open role');
  }
  return runChange(kit.ChangeEntry.moveToRole, role: role, account: accountId);
}
