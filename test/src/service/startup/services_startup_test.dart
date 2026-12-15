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

import 'dart:io';

import 'package:fiber_scribe_services/backend.dart';
import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/registry.dart';
import 'package:fiber_scribe_services/testing.dart';

String _required(String name) => Platform.environment[name] ?? (throw StateError('$name is not set'));

bool _isDatabaseOpen() {
  try {
    Postgres.session;
    return true;
    // ignore: avoid_catching_errors
  } on BindingError {
    return false;
  }
}

Future<void> _nothing() async {}

void main() {
  setUp(() {
    Environment.current = Environment({
      'DATABASE_URL': _required('DATABASE_TEST_URL'),
      'VALKEY_URL': _required('VALKEY_TEST_URL'),
    });
  });

  tearDown(() async {
    await ServicesStartup.close(_nothing);
    Migrations.reset();
  });

  test('opens Valkey and the database before the first service, and closes them after the last', () async {
    final seen = <String>[];

    await ServicesStartup.initialize(
      createServices: () async => seen.add('valkey ${Valkey.isOpen}, database ${_isDatabaseOpen()}'),
      disposeServices: () async => seen.add('released, valkey ${Valkey.isOpen}'),
      capabilities: const ProjectCapabilities(),
    );
    await ServicesStartup.close(() async => seen.add('released, valkey ${Valkey.isOpen}'));

    expect(seen, ['valkey true, database true', 'released, valkey true']);
    expect(Valkey.isOpen, isFalse);
    expect(_isDatabaseOpen(), isFalse);
  });

  test('opens nothing without capabilities', () async {
    final seen = <bool>[];

    await ServicesStartup.initialize(
      createServices: () async => seen.add(Valkey.isOpen),
      disposeServices: _nothing,
    );

    expect(seen, [false]);
  });

  test('closes the capabilities when a service fails to start', () async {
    final start = ServicesStartup.initialize(
      createServices: () async => throw StateError('the service failed'),
      disposeServices: _nothing,
      capabilities: const ProjectCapabilities(),
    );

    await expectLater(start, throwsStateError);
    expect(Valkey.isOpen, isFalse);
    expect(_isDatabaseOpen(), isFalse);
  });

  test('releases the services and closes the capabilities from the server, without the registry', () async {
    final released = <bool>[];
    await ServicesStartup.initialize(
      createServices: _nothing,
      disposeServices: () async => released.add(Valkey.isOpen),
      capabilities: const ProjectCapabilities(),
    );

    await ServicesStartup.closeCurrent();

    expect(released, [true]);
    expect(Valkey.isOpen, isFalse);
  });
}
