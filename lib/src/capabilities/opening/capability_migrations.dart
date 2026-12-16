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

import 'package:engine/kit.dart' show OpeningTables, capabilityTables;
import 'package:meta/meta.dart';

import '../messages/smtp/smtp_capability.dart';
import '../primitives/cron/cron_capability.dart';
import '../primitives/queue/queue_capability.dart';
import '../security/auth/auth_capability.dart';
import '../storage/bucket/bucket_capability.dart';

/// The tables and the migrations a scribe server registers: the tables of
/// each capability it opens, and the migrations of the project.
///
/// The engine decides the order (`capabilityTables`). The server registers
/// them as it opens each capability, and the database program of
/// `scribe_cli`, which shows and applies the migrations
/// of a project without opening anything, registers the same ones: both go
/// through [register], so the program never creates a table the server
/// would not, and never misses one. The tables of scribe are no migration:
/// `DatabaseCapability.migrate` creates them first, at each start, so a
/// migration of the project, under `app`, may reference `__accounts__`.
///
/// Each flag says whether the server opens that capability; [app]
/// registers the migrations of the project, when it has any.
///
/// ```dart
/// CapabilityMigrations(
///   auth: true,
///   app: () => Migrations.register('app', Migrations.read('migrations')),
///   cron: true,
/// ).register();
/// await DatabaseCapability.migrate();
/// ```
final class CapabilityMigrations {
  /// The tables of a server that opens what the flags say, with the
  /// migrations of the project registered by [app].
  const CapabilityMigrations({
    this.mail = false,
    this.bucket = false,
    this.auth = false,
    this.app,
    this.queue = false,
    this.cron = false,
  });

  /// Whether the server opens the mail, whose suppression list lives in
  /// Postgres.
  final bool mail;

  /// Whether the server opens the storage, whose index lives in Postgres.
  final bool bucket;

  /// Whether the server opens `auth`, for a project that declares a role.
  final bool auth;

  /// Registers the migrations of the project under `app`, or null for a
  /// project without any.
  final void Function()? app;

  /// Whether the server opens queues, its own for the mail and the SMS
  /// included, whose outbox lives in Postgres.
  final bool queue;

  /// Whether the server opens crons, the sweep of `auth` and the
  /// reconciliation of the storage included, whose pauses and last runs
  /// live in Postgres.
  final bool cron;

  /// Registers the tables of every capability this server opens, then the
  /// migrations of the project.
  ///
  /// A capability that registered its tables when it opened is not
  /// registered twice.
  void register() {
    final order = capabilityTables(
      isMail: mail,
      isBucket: bucket,
      isAuth: auth,
      isApp: app != null,
      isQueue: queue,
      isCron: cron,
    );
    for (final tables in order) {
      registerCapabilityTables(tables, app: app);
    }
  }
}

/// Registers [tables], those of a capability, or the migrations of the
/// project through [app].
///
/// ```dart
/// registerCapabilityTables(OpeningTables.cron);
/// ```
@internal
void registerCapabilityTables(OpeningTables tables, {void Function()? app}) => switch (tables) {
  OpeningTables.mail => SmtpCapability.registerTables(),
  OpeningTables.bucket => BucketCapability.registerTables(),
  OpeningTables.auth => AuthCapability.registerTables(),
  OpeningTables.app => app?.call(),
  OpeningTables.queue => QueueCapability.registerTables(),
  OpeningTables.cron => CronCapability.registerTables(),
};
