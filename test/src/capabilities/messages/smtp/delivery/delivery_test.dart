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
import 'package:fiber_scribe_services/capabilities.dart';
import 'package:fiber_scribe_services/src/capabilities/messages/smtp/delivery/delivery.dart';
import 'package:fiber_scribe_services/src/capabilities/messages/smtp/delivery/delivery_callbacks.dart';
import 'package:fiber_scribe_services/testing.dart';

import '../support/delivery_harness.dart';

void main() {
  final h = useDeliveryHarness();

  List<String> recordOutcomes(DeliveryCallbacks callbacks) {
    final heard = <String>[];
    callbacks.sent.add((event) async => heard.add('sent ${event.recipients}'));
    callbacks.refused.add((event) async => heard.add('refused ${event.recipients}'));
    callbacks.failed.add((event) async => heard.add('failed ${event.recipients}'));
    return heard;
  }

  test('sends from its sender to the recipients the allowed domains let through', () async {
    // Arrange
    final mailer = MemoryMailer();
    final delivery = Delivery(
      mailer,
      from: h.sender,
      callbacks: DeliveryCallbacks(),
      allow: AllowedDomains(const ['example.com']),
    );

    // Act
    await delivery.deliver(
      Email(to: [h.ada, MailAddress('eve@other.net')], subject: 'Hello', text: 'Hi'),
    );

    // Assert
    expect(mailer.sent.single.recipients, [h.ada]);
    expect(mailer.sent.single.from, h.sender);
  });

  test('sends nothing when the marker says the email went out', () async {
    // Arrange
    final mailer = MemoryMailer();
    final email = h.hello.render('Ada', to: h.ada);
    await CacheStore.current.set('mail:sent:${email.id}', '1', const Duration(minutes: 1));

    // Act
    await Delivery(mailer, from: h.sender, callbacks: DeliveryCallbacks()).deliver(email);

    // Assert
    expect(mailer.sent, isEmpty);
    expect(h.messages, ['email already sent, not sent again']);
  });

  test('tells the callbacks each outcome, and throws again a service unavailable', () async {
    // Arrange
    final callbacks = DeliveryCallbacks();
    final heard = recordOutcomes(callbacks);
    final email = h.hello.render('Ada', to: h.ada);

    // Act
    await Delivery(MemoryMailer(), from: h.sender, callbacks: callbacks).deliver(email);
    await CacheStore.current.delete(['mail:sent:${email.id}']);
    await Delivery(
      FailingMailer(const MailRefused('550 [redacted] unknown')),
      from: h.sender,
      callbacks: callbacks,
    ).deliver(email);
    final unavailable = Delivery(
      FailingMailer(const MailUnavailable('421 later')),
      from: h.sender,
      callbacks: callbacks,
    ).deliver(email);

    // Assert
    await expectLater(unavailable, throwsA(isA<MailUnavailable>()));
    expect(heard, ['sent 1', 'refused 1', 'failed 1']);
  });

  test('refuses the whole email once when the message is refused and an address comes twice', () async {
    // Arrange
    final callbacks = DeliveryCallbacks();
    final heard = recordOutcomes(callbacks);
    final mailer = FailingMailer(const MailRefused('554 message refused'));

    // Act
    await Delivery(mailer, from: h.sender, callbacks: callbacks).deliver(
      Email(to: [h.ada], cc: [h.ada], subject: 'Hello', text: 'Hi Ada'),
    );

    // Assert
    expect(mailer.attempts, 1, reason: 'a refused message is not resent');
    expect(heard, ['refused 2']);
  });

  test('sends again to the others when the refused address also comes twice', () async {
    // Arrange
    final bob = MailAddress('bob@example.com');
    final callbacks = DeliveryCallbacks();
    final heard = recordOutcomes(callbacks);
    final mailer = _RefusingOnce(
      MailRefused('550 5.1.1 [redacted] unknown', recipients: [bob, bob]),
    );

    // Act
    await Delivery(mailer, from: h.sender, callbacks: callbacks).deliver(
      Email(to: [h.ada, bob], cc: [bob], subject: 'Hello', text: 'Hi'),
    );

    // Assert
    expect(mailer.sent.single.recipients, [h.ada]);
    expect(heard, ['refused 2', 'sent 1']);
  });

  test('logs a refusal for good by its count, never an address', () async {
    // Arrange
    final delivery = Delivery(
      FailingMailer(const MailRefused('550 [redacted] unknown')),
      from: h.sender,
      callbacks: DeliveryCallbacks(),
    );

    // Act
    await delivery.deliver(h.hello.render('Ada', to: h.ada));

    // Assert
    expect(h.messages, ['email refused for good, not tried again']);
    expect(h.log.entries.single['recipients'], 1);
    expect('${h.log.entries}', isNot(contains('ada@')));
  });
}

final class _RefusingOnce implements Mailer {
  _RefusingOnce(this.refusal);

  final MailRefused refusal;

  final List<Email> sent = [];

  var _isRefused = false;

  @override
  Future<void> send(Email email) async {
    if (!_isRefused) {
      _isRefused = true;
      throw refusal;
    }
    sent.add(email);
  }

  @override
  Future<void> close() async {}
}
