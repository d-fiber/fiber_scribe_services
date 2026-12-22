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

import '../../../../../types/scope/caller.dart';
import '../../../../primitives/rate_limit/rate_decision.dart';
import '../../../../primitives/rate_limit/rate_limit.dart';
import '../../../../primitives/rate_limit/rate_limiter.dart';
import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../limits/auth_limits.dart';
import '../../message/mail/auth_notice.dart';
import '../../tables/gen/database.dart';
import 'account_change.dart';

/// Makes the change [entry] of the account of [caller], of [role], in the
/// order the kit of the engine decides, and answers how it ended.
///
/// The kit asks for the session of the caller, its account, then what the
/// change needs before it acts: a session whose owner proved who they are a
/// moment ago, the limiter of the second factors counted before [code] is
/// checked and given back when it is right, an authenticator app or none.
/// This side reads and writes the tables, counts on the limiter, and sends
/// the notices.
///
/// ```dart
/// final started = await runChange(role, caller, kit.ChangeEntry.enrollApp);
/// ```
Future<AccountChange> runChange(
  AuthClient role,
  AuthenticatedCaller caller,
  kit.ChangeEntry entry, {
  String? code,
}) async {
  final steps = kit.ChangeSteps(
    role.name,
    kit.ChangeCaller(caller.id, role: caller.role, session: caller.sessionId),
    entry,
  );
  final runtime = AuthCapability.runtime;
  Account? account;
  RateDecision? decision;
  List<String>? codes;
  try {
    var answer = const kit.ChangeAnswer.nothing();
    while (true) {
      final step = steps.next(answer);
      answer = const kit.ChangeAnswer.nothing();
      switch (step) {
        case kit.ChangeAliveStep(:final session):
          answer = kit.ChangeAnswer.whether(isTrue: await runtime.sessions.isAlive(SessionId(session)));
        case kit.ChangeFindStep(account: final id):
          account = await accountTable.find(AccountId(id));
          answer = kit.ChangeAnswer.role(account?.role);
        case kit.ChangeRecentStep(:final session, account: final id):
          answer = kit.ChangeAnswer.whether(isTrue: await runtime.sessions.isRecent(SessionId(session), AccountId(id)));
        case kit.ChangeFactorEnabledStep(account: final id):
          answer = kit.ChangeAnswer.whether(isTrue: await runtime.factors.enabled(AccountId(id)));
        case kit.ChangeLimitStep(:final limit, :final bucket):
          decision = await RateLimiter.port(_limit(role, limit), bucket);
          answer = kit.ChangeAnswer.whether(isTrue: decision is Limited);
        case kit.ChangeAppCodeStep(account: final id):
          answer = kit.ChangeAnswer.whether(isTrue: await runtime.factors.confirm(AccountId(id), code ?? ''));
        case kit.ChangeRefundStep(:final limit, :final bucket):
          await RateLimiter.refundPort(_limit(role, limit), bucket);
        case kit.ChangeNewRecoveryCodesStep(account: final id):
          codes = await runtime.factors.newRecoveryCodes(AccountId(id));
        case kit.ChangeRemoveFactorsStep(account: final id):
          await runtime.factors.remove(AccountId(id));
        case kit.ChangeNotifyStep(:final notice):
          await runtime.messages.notify(role, account!, switch (notice) {
            kit.ChangeNotice.mfaEnabled => AuthNoticeKind.mfaEnabled,
            kit.ChangeNotice.mfaDisabled => AuthNoticeKind.mfaDisabled,
          });
        case kit.ChangeStartAppStep():
          final (secret, uri) = await runtime.factors.start(account!, issuer: runtime.issuerOf(role));
          return TotpStarted(secret: secret, uri: uri);
        case kit.ChangeIssueCodesStep():
          return RecoveryCodesIssued(codes!);
        case kit.ChangeChangedStep():
          return const Changed();
        case kit.ChangeRefuseStep(:final denial):
          return ChangeRefused(switch (denial) {
            kit.ChangeDenial.reauthenticationRequired => ChangeRefusal.reauthenticationRequired,
            kit.ChangeDenial.invalidCredentials => ChangeRefusal.invalidCredentials,
            kit.ChangeDenial.invalidInput => ChangeRefusal.invalidInput,
            kit.ChangeDenial.unavailable => ChangeRefusal.unavailable,
          });
        case kit.ChangeRefuseLimitedStep():
          return ChangeRefused.limited(decision! as Limited);
      }
    }
  } finally {
    steps.close();
  }
}

/// The limit of [role] the kit names [limit].
RateLimit _limit(AuthClient role, kit.ChangeLimit limit) => switch (limit) {
  kit.ChangeLimit.secondFactor => AuthLimits.secondFactor(role.name),
};
