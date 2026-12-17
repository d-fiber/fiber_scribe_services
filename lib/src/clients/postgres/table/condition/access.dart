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

part of 'condition.dart';

/// A condition the kit wrote: the rows a caller reaches by the owner
/// filter, or a condition of a write such as the rows not marked deleted.
///
/// The kit cannot number the parameters of a piece of a statement it did
/// not write, so [template] marks where each goes and this condition
/// writes them in the order of the statement: the texts the kit gives, and
/// the values of [values] by their index.
///
/// ```dart
/// AccessCondition(condition).writeTo(statement); // t."owner_id" = $3
/// ```
@internal
final class AccessCondition extends Condition {
  /// The condition [template], whose values are [values].
  const AccessCondition(this.template, [this.values = const []]);

  /// The condition, with the places of its parameters.
  final SqlTemplate template;

  /// The values [template] names by their index.
  final List<Object?> values;

  @override
  void writeTo(SqlStatement statement) => writeTemplate(statement, template, values);
}

/// Writes [template] into [statement], each parameter numbered in the
/// order of the statement: a text the kit gives, or the value of [values]
/// at its index.
///
/// ```dart
/// writeTemplate(statement, head, [TableSession.encodeJson(rows)]);
/// ```
@internal
void writeTemplate(SqlStatement statement, SqlTemplate template, List<Object?> values) {
  for (final segment in template.segments) {
    switch (segment) {
      case SqlText(:final sql):
        statement.write(sql);
      case SqlValue(:final index):
        statement.writeParameter(values[index]);
      case SqlParameter(:final text):
        statement.writeParameter(text);
    }
  }
}
