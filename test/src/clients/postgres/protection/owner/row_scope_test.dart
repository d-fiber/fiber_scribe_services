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

import 'package:fiber_scribe_services/src/clients/postgres/protection/owner/row_scope.dart';
import 'package:test/test.dart';

List<String> _lines(RowScope scope) => [for (final setting in scope.settings) '${setting.name}=${setting.value}'];

void main() {
  group('RowScope', () {
    test('tells the row-level security the account and the role of its owner', () {
      final scope = RowScope.owner('a1', role: 'editor');

      final lines = _lines(scope);

      expect(lines, ['fiber.owner=a1', 'fiber.scope=', 'fiber.role=editor']);
    });

    test('reaches every row past the owner filter, and none of an owner for nobody', () {
      final system = RowScope.system();
      final nobody = RowScope.nobody();

      final lines = [_lines(system), _lines(nobody)];

      expect(lines, [
        ['fiber.owner=', 'fiber.scope=system', 'fiber.role='],
        ['fiber.owner=', 'fiber.scope=', 'fiber.role='],
      ]);
    });
  });
}
