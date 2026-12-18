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

import 'package:engine/kit.dart' as kit;

import '../../../../process/logging/logger.dart';
import '../../../storage/cache/cache_store.dart';
import '../address/allowed_domains.dart';
import '../address/mail_address.dart';
import '../message/email.dart';
import '../message/mail_attachment.dart';
import '../suppression/suppression_list.dart';
import '../transport/mailer.dart';
import 'delivery_callbacks.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// Hands an email to the service, as the engine decides it step by step.
///
/// The engine says which recipients the email still goes to, when it is
/// not sent at all, how a refusal of some recipients sends it again to the
/// others, and what each outcome leaves behind; this class does the
/// reading and the writing it asks for, on the cache, the suppression list,
/// the buckets of the attachments, the [Mailer], the log and the callbacks.
///
/// Before the send, a marker in the cache says whether a retry of the job
/// already sent the email, the recipients outside [AllowedDomains] are held
/// back, then those the [SuppressionList] holds. After it, a sent email is
/// marked, the addresses a refusal names go on the suppression list, and
/// the callbacks hear the outcome. A cache or a list that fails is logged
/// and the email still goes out; a service that cannot be reached throws
/// again, so the queue tries the job later.
///
/// ```dart
/// final delivery = Delivery(mailer, from: MailAddress('no-reply@example.com'), callbacks: DeliveryCallbacks());
/// await delivery.deliver(email);
/// ```
final class Delivery {
  /// Delivers through [mailer], from [from] when an email names no sender,
  /// to the domains of [allow] only unless null, through [suppressions]
  /// unless null, telling [callbacks] each outcome.
  Delivery(
    this._mailer, {
    required MailAddress from,
    required DeliveryCallbacks callbacks,
    AllowedDomains? allow,
    SuppressionList? suppressions,
  }) : _from = from,
       _callbacks = callbacks,
       _allow = allow,
       _suppressions = suppressions;

  /// The service that sends.
  final Mailer _mailer;

  /// The sender of an email that names none.
  final MailAddress _from;

  /// The callbacks told each outcome.
  final DeliveryCallbacks _callbacks;

  /// The domains a staging server sends to, or null for every domain.
  final AllowedDomains? _allow;

  /// The addresses never sent to again, or null without a list.
  final SuppressionList? _suppressions;

  /// The service, for closing it at shutdown.
  Mailer get mailer => _mailer;

  /// Delivers [email].
  ///
  /// Throws the [MailUnavailable] of a service that cannot be reached, after
  /// its callbacks heard it, and what a [Mailer] throws besides a
  /// [MailException].
  Future<void> deliver(Email email) async {
    final recipients = email.recipients;
    final delivery = kit.MailDelivery(
      id: email.id,
      recipients: [for (final address in recipients) _address(address)],
      allowed: _allow?.domains.toList(),
      isSuppressed: _suppressions != null,
    );
    try {
      await _run(delivery, email.from == null ? email.sentBy(_from) : email, recipients);
    } finally {
      delivery.close();
    }
  }

  /// Runs the steps of [delivery] for [email], sent to [recipients] by
  /// their position.
  Future<void> _run(kit.MailDelivery delivery, Email email, List<MailAddress> recipients) async {
    var answer = const kit.MailDeliveryAnswer.nothing();
    var sending = email;
    MailRefused? refusal;
    MailUnavailable? failure;
    StackTrace? failedAt;
    Email only(List<int> positions) =>
        positions.length == recipients.length ? sending : sending.onlyFor({for (final at in positions) recipients[at]});
    while (true) {
      switch (delivery.next(answer)) {
        case kit.MailDeliveryReadMarker(:final key):
          answer = await _readMarker(key);
        case final kit.MailDeliveryLog line:
          _write(line);
          answer = const kit.MailDeliveryAnswer.nothing();
        case kit.MailDeliveryReadSuppressed(recipients: final positions):
          answer = await _readSuppressed([for (final at in positions) recipients[at]]);
        case kit.MailDeliveryLoadFiles():
          final files = <BytesAttachment>[];
          answer = const kit.MailDeliveryAnswer.loaded();
          for (final attachment in email.attachments) {
            final file = await attachment.load();
            if (file == null) {
              answer = kit.MailDeliveryAnswer.gone(attachment.filename);
              break;
            }
            files.add(file);
          }
          if (files.isNotEmpty) sending = email.withAttachments(files);
        case kit.MailDeliverySend(recipients: final positions):
          try {
            await _mailer.send(only(positions));
            answer = const kit.MailDeliveryAnswer.sent();
          } on MailRefused catch (refused) {
            refusal = refused;
            answer = kit.MailDeliveryAnswer.refused(
              refused.message,
              recipients: [for (final address in refused.recipients) _address(address)],
            );
          } on MailUnavailable catch (unavailable, stackTrace) {
            failure = unavailable;
            failedAt = stackTrace;
            answer = kit.MailDeliveryAnswer.unavailable(unavailable.message);
          }
        case kit.MailDeliveryWriteMarker(:final key, :final lifetime):
          answer = await _attempt(() => CacheStore.current.set(key, '1', lifetime));
        case kit.MailDeliverySuppress(:final refused, :final reason):
          final address = refusal!.recipients[refused];
          answer = await _attempt(() => _suppressions!.suppress(address, reason));
        case kit.MailDeliveryTell(:final outcome, recipients: final positions, :final reason):
          await _callbacks.tell(outcome, email: only(positions), reason: reason);
          answer = const kit.MailDeliveryAnswer.nothing();
        case kit.MailDeliveryEnd(:final isRethrown):
          if (isRethrown) Error.throwWithStackTrace(failure!, failedAt!);
          return;
      }
    }
  }

  /// Whether the marker [key] of a sent email is in the cache.
  Future<kit.MailDeliveryAnswer> _readMarker(String key) async {
    try {
      return await CacheStore.current.get(key) == null
          ? const kit.MailDeliveryAnswer.missing()
          : const kit.MailDeliveryAnswer.found();
    } on Exception catch (error) {
      return kit.MailDeliveryAnswer.failed('$error');
    }
  }

  /// Which of [addresses] the suppression list holds.
  Future<kit.MailDeliveryAnswer> _readSuppressed(List<MailAddress> addresses) async {
    try {
      final suppressed = await _suppressions!.suppressedAmong(addresses);
      return kit.MailDeliveryAnswer.suppressed([for (final address in suppressed) _address(address)]);
    } on Exception catch (error) {
      return kit.MailDeliveryAnswer.failed('$error');
    }
  }
}

/// Runs [write], answering how it went.
Future<kit.MailDeliveryAnswer> _attempt(Future<void> Function() write) async {
  try {
    await write();
    return const kit.MailDeliveryAnswer.nothing();
  } on Exception catch (error) {
    return kit.MailDeliveryAnswer.failed('$error');
  }
}

/// Writes [line] to the log of mail.
void _write(kit.MailDeliveryLog line) => switch (line.level) {
  kit.MailDeliveryLevel.info => _log.info(line.message, fields: line.fields),
  kit.MailDeliveryLevel.warning => _log.warning(line.message, fields: line.fields),
  kit.MailDeliveryLevel.error => _log.error(line.message, fields: line.fields),
};

/// [address] as the engine names a recipient.
kit.MailDeliveryAddress _address(MailAddress address) => kit.MailDeliveryAddress(address.email, name: address.name);
