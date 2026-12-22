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

import 'package:engine/kit.dart' show totpCode, totpMatchingStep;
import 'package:fiber_scribe_services/src/capabilities/security/auth/crypto/sealed_box.dart';
import 'package:test/test.dart';

final _rfcSecret = utf8.encode('12345678901234567890');

void main() {
  test('gives the codes of the test vectors of RFC 6238, cut to six digits', () {
    // Arrange
    const vectors = {
      59: '287082',
      1111111109: '081804',
      1111111111: '050471',
      1234567890: '005924',
      2000000000: '279037',
    };

    // Act
    final codes = {for (final seconds in vectors.keys) seconds: totpCode(_rfcSecret, seconds ~/ 30)};

    // Assert
    expect(codes, vectors);
  });

  test('accepts the step before and after, and nothing further', () {
    // Arrange
    final now = DateTime.utc(2026, 10, 11, 12);
    final step = now.millisecondsSinceEpoch ~/ 30000;

    // Act
    final matched = [
      for (final offset in [-1, 0, 1, 2]) totpMatchingStep(_rfcSecret, totpCode(_rfcSecret, step + offset), now),
    ];

    // Assert
    expect(matched, [step - 1, step, step + 1, null]);
    expect(totpMatchingStep(_rfcSecret, '12345', now), isNull);
  });

  test('opens a sealed secret only for its own context and key', () {
    // Arrange
    final box = SealedBox('a-token-secret-of-at-least-32-characters!!', 'totp v1');

    // Act
    final sealed = box.seal(_rfcSecret, 'account:1');

    // Assert
    expect(box.open(sealed, 'account:1'), _rfcSecret);
    expect(box.open(sealed, 'account:2'), isNull);
    expect(SealedBox('another-token-secret-of-32-characters!!!', 'totp v1').open(sealed, 'account:1'), isNull);
    final bytes = base64Url.decode(sealed)..[20] ^= 1;
    expect(box.open(base64Url.encode(bytes), 'account:1'), isNull);
    expect(box.open('not base64 at all', 'account:1'), isNull);
    expect(box.seal(_rfcSecret, 'account:1'), isNot(sealed));
  });
}
