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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/src/capabilities/shared/job_seal.dart';
import 'package:fiber_scribe_services/testing.dart';

import '../../../support/clients.dart';

final class _Sender implements SmsSender {
  _Sender(this.failure);

  final CloudException? failure;

  final List<SmsMessage> sent = [];

  @override
  Future<void> send(SmsMessage message) async {
    if (failure case final failure?) throw failure;
    sent.add(message);
  }

  @override
  void close() {}
}

final class _SilentSender implements SmsSender {
  @override
  Future<void> send(SmsMessage message) => Completer<void>().future;

  @override
  void close() {}
}

/// A cache store that throws an [Error], not an [Exception], whose words
/// repeat a number.
final class _BrokenStore implements CacheStore {
  @override
  Future<String?> get(String key) async => throw StateError('store at +33612345678 broken');

  @override
  Future<void> set(String key, String value, Duration ttl) async => throw StateError('store at +33612345678 gone');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

void main() {
  setUp(() => CacheStore.use(MemoryCacheStore()));
  tearDown(() => CacheStore.use(null));
  tearDown(SmsCapability.reset);

  test('texts a message once, though the queue delivers it twice', () async {
    final sender = _Sender(null);
    SmsCapability.openWith(sender);
    final message = SmsMessage(to: '+33612345678', text: 'Your code 482913');
    await SmsCapability.deliver(message);
    await SmsCapability.deliver(message);
    expect(sender.sent, [message]);
  });

  test('gives up on a provider that does not answer in time', () async {
    SmsCapability.openWith(
      _SilentSender(),
      maxWait: const Duration(milliseconds: 200),
    );
    final watch = Stopwatch()..start();
    await expectLater(
      SmsCapability.deliver(SmsMessage(to: '+33612345678', text: 'Hello')),
      throwsA(isA<CloudTimeout>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('waits for a provider less than the queue waits for a message', () {
    expect(
      SmsCapability.limit,
      lessThan(SmsCapability.queue.processingTimeout),
    );
  });

  test('catches the messages of a test, the number normalised', () async {
    final outbox = SmsCapability.fake();
    await SmsCapability.send(to: '+33 6 12 34 56 78', text: 'Hello');
    expect(outbox.messages.map((m) => [m.to, m.text]), [
      ['+33612345678', 'Hello'],
    ]);
  });

  test('refuses a national number, an empty text and a long one', () async {
    SmsCapability.fake();
    for (final each in [
      const _Refused('06 12 34 56 78', text: 'Hello'),
      const _Refused('+33612345678', text: ''),
      _Refused('+33612345678', text: 'x' * 641),
    ]) {
      final to = each.to;
      final text = each.text;
      await expectLater(
        SmsCapability.send(to: to, text: text),
        throwsArgumentError,
        reason: '$to, ${text.length} characters',
      );
    }
  });

  test('refuses to send before it is open', () async {
    await expectLater(
      SmsCapability.send(to: '+33612345678', text: 'Hello'),
      throwsA(isA<BindingError>()),
    );
  });

  test('delivers through the provider, and drops a refusal for good', () async {
    final sender = _Sender(null);
    SmsCapability.openWith(sender);
    final message = SmsMessage(to: '+33612345678', text: 'Hello');
    await SmsCapability.deliver(message);
    expect(sender.sent, [message]);
    SmsCapability.openWith(_Sender(const CloudRefusal(400, 'unreachable')));
    await SmsCapability.deliver(message);
  });

  test('masks the number a provider repeats in its refusal', () async {
    final lines = <String>[];
    Logger.configure(sink: lines.add);
    addTearDown(Logger.reset);
    SmsCapability.openWith(
      _Sender(const CloudRefusal(400, "The 'To' number +33612345678 is wrong")),
    );
    await SmsCapability.deliver(SmsMessage(to: '+33612345678', text: 'Hi'));
    expect(lines.join(), isNot(contains('612345678')));
    expect(lines.join(), contains('+33*******78'));
  });

  test('leaves no marker after a refusal for good, so that nothing holds the message back', () async {
    // Arrange
    final store = MemoryCacheStore();
    CacheStore.use(store);
    SmsCapability.openWith(_Sender(const CloudRefusal(400, 'unreachable')));
    final message = SmsMessage(to: '+33612345678', text: 'Hello');

    // Act
    await SmsCapability.deliver(message);

    // Assert
    expect(await store.get('sms:sent:${message.id}'), isNull);
  });

  test('sends through a store that throws an error, its words masked in the log', () async {
    // Arrange
    final lines = <String>[];
    Logger.configure(sink: lines.add);
    addTearDown(Logger.reset);
    CacheStore.use(_BrokenStore());
    final sender = _Sender(null);
    SmsCapability.openWith(sender);
    final message = SmsMessage(to: '+33612345678', text: 'Hello');

    // Act
    await SmsCapability.deliver(message);

    // Assert
    expect(sender.sent, [message]);
    expect(lines.join(), isNot(contains('612345678')));
    expect(lines.where((line) => line.contains('store at +33*******78')), hasLength(2));
  });

  test('gives a provider that is down back to the queue', () async {
    SmsCapability.openWith(_Sender(const CloudUnavailable('down')));
    await expectLater(
      SmsCapability.deliver(SmsMessage(to: '+33612345678', text: 'Hello')),
      throwsA(isA<CloudUnavailable>()),
    );
  });

  test(
    'holds back a number outside the prefixes of a staging server',
    () async {
      final sender = _Sender(null);
      SmsCapability.openWith(sender, allow: ['+3361234']);
      await SmsCapability.deliver(SmsMessage(to: '+33612345678', text: 'In'));
      await SmsCapability.deliver(SmsMessage(to: '+33799999999', text: 'Out'));
      expect(sender.sent.map((m) => m.text), ['In']);
    },
  );

  test('refuses to open without DATABASE_ENCRYPTION_KEYS', () {
    expect(
      () => SmsCapability.open('brevo://k@?sender=Scribe'),
      throwsA(
        isA<ConfigurationError>().having(
          (error) => error.message,
          'message',
          contains('DATABASE_ENCRYPTION_KEYS is required'),
        ),
      ),
    );
  });

  group('through the queue', () {
    late MemoryBroker broker;

    setUp(() async {
      Logger.configure(sink: LogRecorder().call);
      await Valkey.open(Platform.environment['VALKEY_TEST_URL'] ?? '');
      await Valkey.client.command(['DEL', 'q:delayed']);
      broker = MemoryBroker();
      await QueueCapability.openWith(broker, queues: [SmsCapability.queue]);
    });
    tearDown(() async {
      await QueueCapability.reset();
      await Valkey.client.command(['DEL', 'q:delayed']);
      await Valkey.close();
      Logger.reset();
    });

    test('puts neither the number nor the text in the broker', () async {
      final sender = _Sender(null);
      SmsCapability.openWith(
        sender,
        seal: JobSeal.parse('k1:${base64.encode(List.filled(32, 7))}'),
      );
      await SmsCapability.send(to: '+33612345678', text: 'Your code 482913');

      final body = broker.bodies('sms').single;
      for (final clear in ['482913', '612345678', 'Your code']) {
        expect(body, isNot(contains(clear)), reason: clear);
      }
      expect(await QueueCapability.drain(), 1);
      expect(sender.sent.single.text, 'Your code 482913');
    });

    test('leaves no code in the outbox of a transaction', () async {
      await QueueCapability.reset();
      await TestDatabase.open();
      addTearDown(Migrations.reset);
      addTearDown(TestDatabase.close);
      await QueueCapability.openWith(broker, queues: [SmsCapability.queue]);
      addTearDown(QueueCapability.reset);
      await Postgres.migrate();
      SmsCapability.openWith(_Sender(null));

      final body = await Postgres.transaction(() async {
        await SmsCapability.send(to: '+33612345678', text: 'Your code 482913');
        final rows = await Postgres.unscopedSql(
          const System.trusted('sms outbox test'),
          'SELECT body FROM __queue_outbox__ ORDER BY id DESC LIMIT 1',
        );
        return rows.single.get(const Column<String>('body'));
      });

      for (final clear in ['482913', '612345678', 'Your code']) {
        expect(body, isNot(contains(clear)), reason: clear);
      }
      expect(body, contains('"sealed"'));
    });

    test('buries a message altered in the broker without sending it', () async {
      final sender = _Sender(null);
      SmsCapability.openWith(sender);
      await SmsCapability.send(to: '+33612345678', text: 'Your code 482913');
      final envelope = jsonDecode(broker.bodies('sms').single) as Map<String, Object?>;
      final data = envelope['data']! as Map<String, Object?>;
      final sealed = data['sealed']! as String;
      data['sealed'] = sealed.replaceRange(
        sealed.length - 30,
        sealed.length - 29,
        sealed[sealed.length - 30] == 'A' ? 'B' : 'A',
      );
      final altered = jsonEncode(envelope);
      await QueueCapability.reset();
      broker = MemoryBroker();
      await QueueCapability.openWith(broker, queues: [SmsCapability.queue]);

      await broker.publish('sms', altered);
      await QueueCapability.drain();

      expect(sender.sent, isEmpty);
      expect(broker.bodies('sms-dead'), [altered]);
    });
  });

  test('refuses a prefix of SMS_ALLOW that is not a number', () {
    expect(
      () => SmsCapability.open('brevo://k@?sender=Scribe', allow: ['33']),
      throwsA(isA<ConfigurationError>()),
    );
  });
}

/// An SMS refused: its number and its text.
final class _Refused {
  const _Refused(this.to, {required this.text});

  final String to;

  final String text;
}
