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

import 'package:engine/kit.dart' show OpeningCapability;
import 'package:meta/meta.dart';

import '../security/auth/auth_client.dart';
import 'auth_opening.dart';
import 'bucket_opening.dart';
import 'capability.dart';
import 'cron_opening.dart';
import 'database_opening.dart';
import 'mail_opening.dart';
import 'queue_opening.dart';
import 'sms_opening.dart';
import 'valkey_opening.dart';

/// Every capability of a server, one for each [OpeningCapability] and at
/// its index: Valkey, the database, the mail, the SMS, the storage, `auth`
/// for the [roles] of the project, the queues and the crons.
///
/// The engine decides which of them open, in what order, and the order
/// their work starts and they close; the server reaches each one here by
/// the capability the engine names.
///
/// ```dart
/// final capabilities = serverCapabilities(roles: server.roles);
/// await capabilities[OpeningCapability.mail.index].open(opening);
/// ```
@internal
List<Capability> serverCapabilities({List<AuthClient> roles = const []}) => List.unmodifiable(<Capability>[
  for (final capability in OpeningCapability.values)
    switch (capability) {
      OpeningCapability.valkey => const ValkeyOpening(),
      OpeningCapability.database => const DatabaseOpening(),
      OpeningCapability.mail => const MailOpening(),
      OpeningCapability.sms => const SmsOpening(),
      OpeningCapability.bucket => const BucketOpening(),
      OpeningCapability.auth => AuthOpening(roles: roles),
      OpeningCapability.queue => const QueueOpening(),
      OpeningCapability.cron => const CronOpening(),
    },
]);
