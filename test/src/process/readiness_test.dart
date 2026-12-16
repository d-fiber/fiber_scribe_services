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
import 'dart:io';

import 'package:engine/engine.dart';
import 'package:fiber_scribe_services/backend.dart';
import 'package:test/test.dart';

String _required(String name) => Platform.environment[name] ?? (throw StateError('$name is not set'));

Future<(int, String)> _ready(EngineServer server) async {
  final client = HttpClient();
  try {
    final request = await client.get('127.0.0.1', server.port, '/_health/ready');
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('the readiness probe of the engine checks the database and Valkey this process opened, the last ones '
      'opened after a reopen', () async {
    final server = EngineServer.start(
      settings: const EngineSettings(address: '127.0.0.1', port: 0, accessLog: false),
      routes: const [
        EngineRoute(['GET'], '/_health/ready', answer: EngineAnswer.health),
      ],
      onRequest: (request) => request.respond(500),
    );
    addTearDown(() => server.shutdown(grace: const Duration(seconds: 1)));
    addTearDown(Postgres.close);
    addTearDown(Valkey.close);
    await Postgres.open(_required('DATABASE_TEST_URL'));
    await Valkey.open(_required('VALKEY_TEST_URL'));
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    final opened = await _ready(server);
    await Postgres.close();
    await Postgres.open(_required('DATABASE_TEST_URL'));
    await Valkey.close();
    await Valkey.open(_required('VALKEY_TEST_URL'));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final reopened = await _ready(server);

    expect(opened, (200, '{"status":"ready"}'));
    expect(reopened, (200, '{"status":"ready"}'));
  });
}
