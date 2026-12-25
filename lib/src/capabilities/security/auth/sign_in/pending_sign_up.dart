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

/// The most bytes the fields of a sign-up that waits for its code take
/// once written as JSON, since they wait in the database.
const int maxPendingFields = 16 * 1024;

/// The JSON a sign-up waiting for its code keeps until it is confirmed:
/// the password [hash], when it has one, and the [fields] of the project;
/// or null when the fields cannot be written or take more than
/// [maxPendingFields] bytes.
///
/// ```dart
/// pendingSignUp(null, {'first_name': 'Ada'}); // {"fields":{"first_name":"Ada"}}
/// ```
String? pendingSignUp(String? hash, Map<String, Object?> fields) {
  if (!_isJson(fields)) return null;
  final written = jsonEncode(fields);
  if (utf8.encode(written).length > maxPendingFields) return null;
  return jsonEncode({'password': ?hash, 'fields': fields});
}

/// Whether JSON writes [value] as it is: null, a boolean, a finite number,
/// a text, or a list or a map of text keys made of those.
bool _isJson(Object? value) => switch (value) {
  null || bool() || String() => true,
  final num number => number.isFinite,
  final List<Object?> list => list.every(_isJson),
  final Map<String, Object?> map => map.values.every(_isJson),
  _ => false,
};
