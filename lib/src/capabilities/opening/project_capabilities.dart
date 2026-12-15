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

import '../../types/models/json_model.dart';
import '../primitives/cron/cron_client.dart';
import '../primitives/queue/queue_client.dart';
import '../security/auth/auth_client.dart';

/// What a project declares of its capabilities, which the generated
/// `Services` gives `Services.initialize()`: its queues, its crons, its
/// roles, its models and its migrations.
///
/// `scribe generate` writes it from the capabilities and the tables of the
/// project, so that the capabilities open with what the project declared
/// before its first service is created.
///
/// ```dart
/// const ProjectCapabilities(
///   queues: [Queue.reminders],
///   crons: [Cron.purgeDone],
///   roles: [Auth.user],
///   registerModels: registerProjectModels,
///   registerMigrations: registerProjectMigrations,
/// );
/// ```
final class ProjectCapabilities {
  /// The capabilities of a project that declares [queues], [crons] and
  /// [roles], whose models [registerModels] registers and whose migrations
  /// [registerMigrations] registers.
  const ProjectCapabilities({
    this.queues = const [],
    this.crons = const [],
    this.roles = const [],
    this.registerModels,
    this.registerMigrations,
  });

  /// The queues of the project, consumed once the queues open.
  final List<QueueClient<JsonModel>> queues;

  /// The crons of the project, run once the crons open.
  final List<CronClient> crons;

  /// The roles of the project, which open `auth` when there is one.
  final List<AuthClient> roles;

  /// Registers the models of the project, so that a body or a job decodes
  /// into them; null for a project without any.
  final void Function()? registerModels;

  /// Registers the migrations of the project under `app`; null for a
  /// project without any.
  final void Function()? registerMigrations;
}
