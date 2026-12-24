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
import 'package:fiber_scribe_services/testing.dart';

import '../support/delivery_harness.dart';

void main() {
  final h = useDeliveryHarness();

  final tagged = SmtpClientBuilder<String>('tagged')
    ..subject((name) => 'Hello')
    ..text((name) => 'Hi $name')
    ..tag(_Tag.security);

  List<_Heard> recordEveryOutcome() {
    final heard = <_Heard>[];
    SmtpCapability.onSent((event) async => heard.add(_Heard('sent', event: event)));
    SmtpCapability.onRefused((event) async => heard.add(_Heard('refused', event: event)));
    SmtpCapability.onFailed((event) async => heard.add(_Heard('failed', event: event)));
    return heard;
  }

  test(
    'tells each outcome to its callbacks, its template and tag, never an address',
    () async {
      final heard = recordEveryOutcome();
      SmtpCapability.openWith(MemoryMailer(), from: h.sender);
      final sent = tagged.render('Ada', to: h.ada);
      await SmtpCapability.deliver(sent);
      SmtpCapability.openWith(
        FailingMailer(const MailRefused('550 [redacted] unknown')),
        from: h.sender,
      );
      await SmtpCapability.deliver(tagged.render('Ada', to: h.ada));
      SmtpCapability.openWith(
        FailingMailer(const MailUnavailable('421 try later')),
        from: h.sender,
      );
      await expectLater(
        SmtpCapability.deliver(tagged.render('Ada', to: h.ada)),
        throwsA(isA<MailUnavailable>()),
      );
      expect(heard.map((e) => e.outcome), ['sent', 'refused', 'failed']);
      expect(heard.first.event.id, sent.id);
      expect(heard.first.event.reason, isNull);
      expect(
        heard.map((e) => '${e.event.template} ${e.event.tag} ${e.event.recipients}').toSet(),
        {'tagged security 1'},
      );
      expect(heard[1].event.reason, '550 [redacted] unknown');
      expect('${heard.map((e) => e.event.toJson())}', isNot(contains('ada@')));
    },
  );

  test('calls a refusal after the log line of the refusal', () async {
    final order = <String>[];
    SmtpCapability.onRefused((event) async {
      order.add('refused');
      if (h.messages.contains('email refused for good, not tried again')) {
        order.add('logged');
      }
    });
    SmtpCapability.openWith(
      FailingMailer(const MailRefused('550 unknown')),
      from: h.sender,
    );
    await SmtpCapability.deliver(tagged.render('Ada', to: h.ada));
    expect(
      order,
      ['refused', 'logged'],
      reason: 'the log tells the refusal before any callback hears it',
    );
  });

  test(
    'calls several callbacks in order, and goes on past one that throws',
    () async {
      final order = <int>[];
      SmtpCapability.onSent((event) async => order.add(1));
      SmtpCapability.onSent((event) async => throw StateError('callback'));
      SmtpCapability.onSent((event) async => order.add(3));
      final mailer = MemoryMailer();
      SmtpCapability.openWith(mailer, from: h.sender);
      final email = tagged.render('Ada', to: h.ada);
      await SmtpCapability.deliver(email);
      expect(order, [1, 3]);
      expect(mailer.sent, hasLength(1));
      final failure = h.log.entries.firstWhere(
        (e) => e['message'] == 'callback failed',
      );
      expect(failure['callback'], 'sent');
      expect(failure['id'], email.id);
    },
  );

  test('keeps the callbacks across a new opening of the mail', () async {
    final heard = recordEveryOutcome();
    SmtpCapability.openWith(MemoryMailer(), from: h.sender);
    SmtpCapability.openWith(MemoryMailer(), from: h.sender);
    await SmtpCapability.deliver(tagged.render('Ada', to: h.ada));
    expect(heard.map((e) => e.outcome), ['sent']);
  });

  test('forgets every callback on reset', () async {
    final heard = recordEveryOutcome();
    SmtpCapability.reset();
    SmtpCapability.openWith(MemoryMailer(), from: h.sender);
    await SmtpCapability.deliver(tagged.render('Ada', to: h.ada));
    expect(heard, isEmpty);
  });
}

enum _Tag implements MailTag { security }

/// An outcome a callback heard, and the event it was told.
final class _Heard {
  const _Heard(this.outcome, {required this.event});

  final String outcome;

  final MailEvent event;
}
