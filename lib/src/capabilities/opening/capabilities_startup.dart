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

import 'package:engine/kit.dart'
    show MigrateStep, OpenCapabilityStep, OpenedCapabilities, RegisterModelsStep, RegisterTablesStep, capabilitiesPlan;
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
/// The engine decides the opening from what the environment turns on and
/// what the project declares (`capabilitiesPlan`), and keeps what opened
/// (`OpenedCapabilities`), so that their work starts in the order they
/// opened and they close in the reverse one; this class runs each step.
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
  /// What [open] opened, kept by the engine.
  static final OpenedCapabilities _opened = OpenedCapabilities();

  /// The capabilities [open] opened from, by the capability the engine
  /// names.
  static List<Capability> _capabilities = serverCapabilities();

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
    final environment = Environment.current;
    final opening = CapabilityOpening(
      environment,
      isolates: isolates,
      queues: project.queues,
      crons: project.crons,
    );
    final capabilities = _capabilities = serverCapabilities(roles: project.roles);
    final steps = capabilitiesPlan(
      isMailOn: environment.get<String?>('MAIL_URL') != null,
      isSmsOn: environment.get<String?>('SMS_URL') != null,
      isBucketOn: environment.get<String?>('BUCKET_URL') != null,
      hasRoles: project.roles.isNotEmpty,
      hasQueues: project.queues.isNotEmpty,
      hasCrons: project.crons.isNotEmpty,
      hasModels: project.registerModels != null,
      hasMigrations: project.registerMigrations != null,
    );
    for (final step in steps) {
      switch (step) {
        case OpenCapabilityStep(:final capability):
          await capabilities[capability.index].open(opening);
          _opened.record(capability);
        case RegisterModelsStep():
          project.registerModels?.call();
        case RegisterTablesStep(:final tables):
          registerCapabilityTables(tables, app: project.registerMigrations);
        case MigrateStep():
          await DatabaseCapability.migrate();
      }
    }
  }

  /// Starts the work of each capability [open] opened, in the order they
  /// opened: the listening of the database, the consumers of the queues
  /// and the crons.
  static void start() {
    for (final capability in _opened.starts()) {
      _capabilities[capability.index].start();
    }
  }

  /// Closes every capability [open] opened, the last opened first, so that
  /// each closes once what uses it has: the crons, then the queues, whose
  /// last jobs may still send an email, and Valkey last.
  ///
  /// A capability a test opened by hand stays open; nothing happens when
  /// [open] opened nothing.
  static Future<void> close() async {
    for (final capability in _opened.closes()) {
      await _capabilities[capability.index].close();
    }
  }
}
