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
import 'package:engine/services.dart'
    show RateCount, RateCountAllowed, RateCountLimited, RateCountUnavailable, RateEvent, RateOutage, RateRecovered;

import '../../../../process/logging/logger.dart';
import '../rate_decision.dart';

/// Writes when Valkey stops and starts counting again.
const Logger _log = Logger('rate_limit');

/// The decision of the rate limits for what a counter of the engine
/// decided.
RateDecision decisionOf(RateCount count) => switch (count) {
  RateCountAllowed(:final remaining) => Allowed(remaining),
  RateCountLimited(:final wait) => Limited(wait),
  RateCountUnavailable(:final wait) => Limited.unavailable(wait),
};

/// Writes [event], a change of the reach of Valkey a counter saw, in the
/// log of the rate limits.
void logRateEvent(RateEvent event) {
  switch (event) {
    case RateOutage(:final reason):
      _log.warning('rate limits cannot reach Valkey, counting on this instance', fields: {'reason': reason});
    case RateRecovered():
      _log.info('rate limits reach Valkey again');
  }
}
