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

import 'package:engine/kit.dart' show AccessCaller, AccessSetting, accessSettings;
import 'package:engine/services.dart' show PostgresSetting;
import 'package:meta/meta.dart';

/// Whose rows a statement may reach, as the row-level security of Postgres
/// reads it from the settings `fiber.owner`, `fiber.scope` and
/// `fiber.role`.
///
/// The policy of an owned table lets a row through when `fiber.scope` is
/// `system`, or when its owner column equals `fiber.owner`, and with
/// neither set it lets nothing through. That is the second barrier behind
/// the owner filter the queries write: a statement the filter misses still
/// reaches only the rows of its owner.
///
/// The kit decides the values of the settings; `Postgres.execute` sets them
/// with `set_config(..., true)`, for the transaction of the statement only,
/// so that a connection the pool hands to the next request carries none of
/// them. An empty setting stands for null.
///
/// ```dart
/// await Postgres.execute(sql, parameters, scope: RowScope.owner(id, role: role));
/// await Postgres.execute(sql, parameters, scope: RowScope.system());
/// ```
@internal
@immutable
final class RowScope {
  /// The scope under [settings], as the kit decided them for a statement
  /// of a table.
  RowScope.of(List<AccessSetting> settings)
    : settings = List.unmodifiable([for (final setting in settings) PostgresSetting(setting.name, setting.value)]);

  /// The rows of the account [owner], whose role is [role], and the rows
  /// the policies grant it.
  factory RowScope.owner(String owner, {String? role}) =>
      RowScope.of(accessSettings(AccessCaller.account(owner, role ?? ''), system: false));

  /// Every row, for code that proved it serves no account.
  factory RowScope.system() => _system;

  /// No row of an owned table, only those a policy grants to anyone.
  factory RowScope.nobody() => _nobody;

  /// The scope past the owner filter, read from the kit once.
  static final RowScope _system = RowScope.of(accessSettings(const AccessCaller.outside(), system: true));

  /// The scope of no account, read from the kit once.
  static final RowScope _nobody = RowScope.of(accessSettings(const AccessCaller.anonymous(), system: false));

  /// The settings this scope gives the statement, `fiber.owner`,
  /// `fiber.scope` and `fiber.role` with their values, empty for null.
  ///
  /// ```dart
  /// RowScope.system().settings;
  /// // [fiber.owner=, fiber.scope=system, fiber.role=]
  /// ```
  final List<PostgresSetting> settings;
}
