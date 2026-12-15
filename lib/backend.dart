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

/// What the server of `fiber_scribe_backend` reads of the capabilities, and
/// nothing a project imports: the clients of Valkey and Postgres, the bus of
/// the realtime families, the uploads in progress, the limits of the routes
/// and the process.
///
/// The server answers HTTP and the capabilities live here, so the server
/// reaches into them through this library rather than through `src/`, and
/// a change of what it reads shows in one place. A project imports
/// `fiber_scribe_services.dart`, whose names it may rely on; these may
/// change in any release.
library;

export 'src/capabilities/primitives/cron/cron_capability.dart';
export 'src/capabilities/primitives/cron/cron_client.dart';
export 'src/capabilities/primitives/cron/state/postgres_state_store.dart';
export 'src/capabilities/primitives/cron/state/state_store.dart';
export 'src/capabilities/primitives/queue/queue_client.dart';
export 'src/capabilities/primitives/rate_limit/drivers/valkey_rate_limiter.dart';
export 'src/capabilities/primitives/rate_limit/rate_bucket.dart';
export 'src/capabilities/primitives/rate_limit/rate_decision.dart';
export 'src/capabilities/primitives/rate_limit/rate_limit.dart';
export 'src/capabilities/primitives/rate_limit/rate_limiter.dart';
export 'src/capabilities/primitives/rate_limit/unproven_quota.dart';
export 'src/capabilities/realtime/realtime_capability.dart';
export 'src/capabilities/security/auth/auth_capability.dart';
export 'src/capabilities/security/auth/auth_client.dart';
export 'src/capabilities/shared/realtime/presence.dart';
export 'src/capabilities/shared/realtime/realtime_bus.dart';
export 'src/capabilities/shared/realtime/realtime_event.dart';
export 'src/capabilities/shared/realtime/topic.dart';
export 'src/capabilities/shared/same_secret.dart';
export 'src/capabilities/storage/bucket/index/gen/database.dart';
export 'src/capabilities/storage/bucket/uploads/pending_uploads.dart';
export 'src/capabilities/storage/cache/drivers/valkey_cache_store.dart';
export 'src/capabilities/storage/database/database_capability.dart';
export 'src/clients/cloud/aws/aws_credentials.dart';
export 'src/clients/cloud/aws/aws_signer.dart';
export 'src/clients/cloud/http/cloud_client.dart' hide cloudCall, traceHeaders;
export 'src/clients/postgres/database/database.dart';
export 'src/clients/valkey/connection/valkey_client.dart';
export 'src/clients/valkey/connection/valkey_url.dart';
export 'src/clients/valkey/valkey.dart';
export 'src/clients/valkey/valkey_exception.dart';
export 'src/process/config/environment.dart';
export 'src/process/config/sealed_environment.dart';
export 'src/process/logging/logger.dart';
export 'src/process/logging/redaction.dart';
export 'src/process/logging/trace_context.dart';
export 'src/process/metrics/metrics.dart';
export 'src/types/errors/programming_error.dart';
export 'src/types/errors/refusal.dart';
export 'src/types/models/json_model.dart';
export 'src/types/pagination/cursor_page.dart';
export 'src/types/scope/caller.dart';
export 'src/types/scope/request_scope.dart';
export 'src/types/scope/system.dart';
export 'src/types/values/identifier.dart';
