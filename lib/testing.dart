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

/// Everything a test of the services of a project needs, `package:test`
/// included, so the package lists no other test dependency.
///
/// - `startServicesForTest` starts the real services for one test and stops
///   them once it ends.
/// - The generated `Services.register<T>()` puts a fake in place of the
///   service read as `T`, so the code under test reads it through the same
///   getter as the server.
/// - The doubles of the capabilities keep in memory what a service sends:
///   `MemoryMailer` and `MailOutbox` the mail, `SmsOutbox` the SMS,
///   `MemoryBroker` and `PushedJobs` the jobs, `MemoryObjectStore` the files,
///   `MemoryCacheStore` the cache and `MemoryRateLimiter` the rate limits.
/// - `TestDatabase` gives a test its own schema of Postgres, `FixedClock` a
///   time that moves only when the test says, and `LogRecorder` the lines
///   the code logged.
/// - `brokerConformity`, `cacheStoreConformity` and `objectStoreConformity`
///   check that a driver behaves like the others.
///
/// ```dart
/// import 'package:fiber_scribe_services/testing.dart';
/// import 'package:my_project/gen/services.dart';
///
/// void main() {
///   test('the routes read the fake payments', () async {
///     Services.register<PaymentService>(service: FakePaymentService());
///     addTearDown(Services.close);
///
///     expect(Services.billing.payment, isA<FakePaymentService>());
///   });
/// }
/// ```
library;

export 'package:test/test.dart';

export 'src/capabilities/messages/sms/testing/sms_outbox.dart' show SentSms, SmsOutbox;
export 'src/capabilities/messages/smtp/testing/mail_outbox.dart' show MailOutbox, SentMail;
export 'src/capabilities/messages/smtp/testing/memory_mailer.dart' show MemoryMailer;
export 'src/capabilities/messages/smtp/testing/memory_suppression_list.dart' show MemorySuppressionList;
export 'src/capabilities/primitives/queue/testing/broker_conformity.dart' show brokerConformity;
export 'src/capabilities/primitives/queue/testing/memory_broker.dart' show MemoryBroker;
export 'src/capabilities/primitives/queue/testing/pushed_jobs.dart' show PushedJob, PushedJobs;
export 'src/capabilities/primitives/rate_limit/drivers/memory_rate_limiter.dart' show MemoryRateLimiter;
export 'src/capabilities/storage/bucket/testing/memory_object_store.dart' show MemoryObjectStore;
export 'src/capabilities/storage/bucket/testing/object_store_conformity.dart' show objectStoreConformity;
export 'src/capabilities/storage/cache/testing/cache_store_conformity.dart' show cacheStoreConformity;
export 'src/capabilities/storage/cache/testing/memory_cache_store.dart' show MemoryCacheStore;
export 'src/testing/database/test_database.dart' show TestDatabase;
export 'src/testing/doubles/fixed_clock.dart' show FixedClock;
export 'src/testing/doubles/log_recorder.dart' show LogRecorder;
export 'src/testing/start_services_for_test.dart';
