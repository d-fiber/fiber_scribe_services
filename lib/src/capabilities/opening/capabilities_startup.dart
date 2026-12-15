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

import 'package:meta/meta.dart';

import '../../process/config/environment.dart';
import '../storage/database/database_capability.dart';
import 'capability.dart';
import 'capability_migrations.dart';
import 'project_capabilities.dart';
import 'server_capabilities.dart';

/// The opening of the capabilities of a project, before its services, and
/// their closing, after them.
///
/// The services read the database, the cache, the queues and the files
/// from their first `init()`, so the capabilities open first, from the
/// variables of the environment, and close last. `Services.initialize()`
/// and `Services.close()` run them through `ServicesStartup`; a server or a
/// test never calls them alone.
///
/// ```dart
/// await CapabilitiesStartup.open(const ProjectCapabilities(), isolates: 1);
/// // create the services
/// CapabilitiesStartup.start();
/// // serve
/// await CapabilitiesStartup.close();
/// ```
@internal
abstract final class CapabilitiesStartup {
  /// The capabilities [open] opened, in the order they opened.
  static final List<Capability> _opened = [];

  /// Opens the capabilities the environment configures, with what [project]
  /// declares, for a process of [isolates] isolates that share the pools.
  ///
  /// It reads `Environment.current`, which the server sets; a test or a
  /// script that set none reads the variables of the process.
  ///
  /// It opens Valkey, the database, the mail, the SMS, the storage and
  /// `auth`, registers the models, the tables of the capabilities and the
  /// migrations of the project, opens the queues and the crons, then
  /// migrates the database. The work of the capabilities waits for [start],
  /// so that no job nor cron runs before the services it reads exist.
  ///
  /// Throws a `ConfigurationError` that names the variable when a variable
  /// a capability needs is missing or unusable.
  static Future<void> open(ProjectCapabilities project, {required int isolates}) async {
    if (!Environment.isOpen) Environment.current = Environment.withFile(const {});
    final opening = CapabilityOpening(
      Environment.current,
      isolates: isolates,
      queues: project.queues,
      crons: project.crons,
    );
    for (final capability in serviceCapabilities(roles: project.roles)) {
      if (await capability.open(opening)) _opened.add(capability);
    }
    project.registerModels?.call();
    bool isOpened(String name) => _opened.any((each) => each.name == name);
    CapabilityMigrations(
      mail: isOpened('mail'),
      bucket: isOpened('bucket'),
      auth: isOpened('auth'),
      app: project.registerMigrations,
      queue: opening.queues.isNotEmpty,
      cron: opening.crons.isNotEmpty,
    ).register();
    for (final capability in workerCapabilities()) {
      if (await capability.open(opening)) _opened.add(capability);
    }
    await DatabaseCapability.migrate();
  }

  /// Starts the work of each capability [open] opened, in the order they
  /// opened: the listening of the database, the consumers of the queues
  /// and the crons.
  static void start() {
    for (final capability in _opened) {
      capability.start();
    }
  }

  /// Closes every capability [open] opened, the last opened first, so that
  /// each closes once what uses it has: the crons, then the queues, whose
  /// last jobs may still send an email, and Valkey last.
  ///
  /// A capability a test opened by hand stays open; nothing happens when
  /// [open] opened nothing.
  static Future<void> close() async {
    final opened = [..._opened.reversed];
    _opened.clear();
    for (final capability in opened) {
      await capability.close();
    }
  }
}
