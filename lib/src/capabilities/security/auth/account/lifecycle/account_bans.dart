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

import '../../../../../types/values/clock.dart';
import '../../tables/gen/database.dart';
import '../change/change_steps.dart';

/// Bans [accountId] for [reason], until [until] or for good, closes its
/// sessions, and tells `AuthCapability.onBanned`; the work of
/// `AuthCapability.ban`.
///
/// A new ban replaces the one in force. Throws a [StateError] when the ban
/// cannot be written.
///
/// ```dart
/// await banAccount(accountId, reason: 'fraud', until: null);
/// ```
Future<void> banAccount(
  AccountId accountId, {
  required String reason,
  DateTime? until,
}) async {
  final run = ChangeRun(kit.ChangeEntry.banAccount, account: accountId, reason: reason, until: until);
  await run.run();
  final refusal = run.banRefusal;
  if (refusal != null) throw StateError('The ban could not be written: $refusal');
}

/// Lifts the ban of [accountId], if it has one; the work of
/// `AuthCapability.unban`.
Future<void> liftBan(AccountId accountId) async {
  await banTable.where((o) => o.accountId.eq(accountId)).delete();
}

/// The reason of the ban that holds on [account] now, or null when it is
/// not banned or its ban has ended.
Future<String?> banReasonOf(Account account) async {
  final ban = await banTable.find(account.id);
  return ban != null && banHoldsNow(ban) ? ban.reason : null;
}

/// Whether [ban] still holds now: it has no end, or its end is to come.
bool banHoldsNow(Ban ban) => kit.isBanHolding(Clock.now(), until: ban.until);
