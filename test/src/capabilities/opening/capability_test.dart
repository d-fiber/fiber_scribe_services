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

import 'package:engine/kit.dart' show OpenCapabilityStep, OpeningCapability, capabilitiesPlan;
import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/src/capabilities/opening/capability.dart';
import 'package:fiber_scribe_services/src/capabilities/opening/server_capabilities.dart';
import 'package:test/test.dart';

void main() {
  group('CapabilityOpening', () {
    test('puts the queues of the capabilities before those of the project', () {
      // Arrange
      final project = QueueClientBuilder<Never>('opening-project')..handle((message) async {});
      final opening = CapabilityOpening(
        Environment(const {}),
        isolates: 1,
        queues: [project],
      );

      // Act
      final queues = (opening..addQueue(SmtpCapability.queue)).queues;

      // Assert
      expect(queues, [SmtpCapability.queue, project]);
    });

    test('puts the crons of the capabilities after those of the project', () {
      // Arrange
      final project = CronClientBuilder('opening-project')
        ..schedule(Schedule.every(const Duration(minutes: 1)))
        ..run((_) async {});
      final opening = CapabilityOpening(
        Environment(const {}),
        isolates: 1,
        crons: [project],
      );

      // Act
      final crons = (opening..addCron(AuthCapability.sweep)).crons;

      // Assert
      expect(crons, [project, AuthCapability.sweep]);
    });
  });

  group('serverCapabilities', () {
    test('holds each capability at the index of the one the engine names', () {
      // Arrange
      final names = <String>[];

      // Act
      for (final capability in serverCapabilities()) {
        names.add(capability.name);
      }

      // Assert
      expect(names, [for (final capability in OpeningCapability.values) capability.name]);
      expect(names, ['valkey', 'database', 'mail', 'sms', 'bucket', 'auth', 'queue', 'cron']);
    });

    test('closes without having opened', () async {
      // Arrange
      final capabilities = serverCapabilities().reversed.toList();

      // Act
      final closing = Future.wait([
        for (final capability in capabilities) capability.close(),
      ]);

      // Assert
      await expectLater(closing, completes);
    });
  });

  group('the plan of a server', () {
    test('opens the queues for the SMS and the crons for the storage, without their projects', () {
      // Arrange
      const isOn = true;

      // Act
      final steps = capabilitiesPlan(isSmsOn: isOn, isBucketOn: isOn);

      // Assert
      expect(
        [
          for (final step in steps)
            if (step case OpenCapabilityStep(:final capability)) capability,
        ],
        [
          OpeningCapability.valkey,
          OpeningCapability.database,
          OpeningCapability.sms,
          OpeningCapability.bucket,
          OpeningCapability.queue,
          OpeningCapability.cron,
        ],
      );
    });
  });
}
