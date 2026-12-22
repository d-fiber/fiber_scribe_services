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

import 'dart:async';

import 'package:engine/kit.dart' as kit;

import '../../../../../clients/postgres/table/write/write_result.dart';
import '../../../../../process/logging/logger.dart';
import '../../../../../types/scope/caller.dart';
import '../../../../../types/values/clock.dart';
import '../../../../../types/values/identifier.dart';
import '../../../../primitives/rate_limit/rate_decision.dart';
import '../../../../primitives/rate_limit/rate_limit.dart';
import '../../../../primitives/rate_limit/rate_limiter.dart';
import '../../auth_capability.dart';
import '../../auth_client.dart';
import '../../contact/contact.dart';
import '../../limits/auth_limits.dart';
import '../../message/mail/auth_notice.dart';
import '../../tables/gen/database.dart';
import '../../token/token_purpose.dart';
import '../account_claim.dart';
import 'account_change.dart';

const Logger _log = Logger('auth');

/// Makes the change [entry] of an account of [role], in the order the kit
/// of the engine decides, and answers how it ended.
///
/// The kit asks for the session of [caller], its account, then what the
/// change needs before it acts: a recent session, the limiters, the
/// current [password], the [link] or the [code] of [challenge]; then it
/// says what to write, close and tell. This side reads and writes the
/// tables, counts on the limiters, hashes, spends the tokens and sends the
/// messages. [text] is the new password, or the email typed for a request
/// of a reset. Once the change is written, a notice that cannot be sent is
/// logged and the change still succeeds.
///
/// ```dart
/// final changed = await runChange(kit.ChangeEntry.setPassword, role: role, caller: caller, text: 'a-new-password');
/// ```
Future<AccountChange> runChange(
  kit.ChangeEntry entry, {
  required AuthClient role,
  AuthenticatedCaller? caller,
  String? text,
  String? password,
  String? code,
  String? link,
  String? challenge,
}) => ChangeRun(
  entry,
  role: role,
  caller: caller,
  text: text,
  password: password,
  code: code,
  link: link,
  challenge: challenge,
).run();

/// One change of an account run against the kit, with what it read on the
/// way.
///
/// ```dart
/// final run = ChangeRun(kit.ChangeEntry.requestReset, role: role, text: email);
/// await run.run();
/// final decision = run.decision;
/// ```
final class ChangeRun {
  /// The change [entry] in [role], with the inputs of [runChange].
  ChangeRun(
    this.entry, {
    required this.role,
    this.caller,
    this.text,
    this.password,
    this.code,
    this.link,
    this.challenge,
  });

  /// What the change does.
  final kit.ChangeEntry entry;

  /// The role of the account.
  final AuthClient role;

  /// The caller, for a change from a session.
  final AuthenticatedCaller? caller;

  /// The new password, or the email typed.
  final String? text;

  /// The password presented: the current one, or the one that
  /// reauthenticates.
  final String? password;

  /// The code presented.
  final String? code;

  /// The link presented.
  final String? link;

  /// The challenge of the code presented.
  final String? challenge;

  /// The last decision of a limiter, or `Allowed(0)` once a request is
  /// taken.
  RateDecision? decision;

  /// Runs the change and answers how it ended.
  Future<AccountChange> run() async {
    final who = caller;
    final steps = kit.ChangeSteps(
      entry,
      role: role.name,
      caller: who == null ? null : kit.ChangeCaller(who.id, role: who.role, session: who.sessionId),
      text: text,
    );
    final runtime = AuthCapability.runtime;
    Account? account;
    List<String>? codes;
    String? hash;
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
            answer = kit.ChangeAnswer.account(_read(account));
          case kit.ChangeRecentStep(:final session, account: final id):
            answer = kit.ChangeAnswer.whether(
              isTrue: await runtime.sessions.isRecent(SessionId(session), AccountId(id)),
            );
          case kit.ChangeFactorEnabledStep(account: final id):
            answer = kit.ChangeAnswer.whether(isTrue: await runtime.factors.enabled(AccountId(id)));
          case kit.ChangeLimitStep(:final limit, :final bucket):
            decision = await RateLimiter.port(_limit(limit), bucket ?? AuthLimits.callerBucket());
            answer = kit.ChangeAnswer.whether(isTrue: decision is Limited);
          case kit.ChangeAppCodeStep(account: final id):
            answer = kit.ChangeAnswer.whether(isTrue: await runtime.factors.confirm(AccountId(id), code ?? ''));
          case kit.ChangeRefundStep(:final limit, :final bucket):
            await RateLimiter.refundPort(_limit(limit), bucket ?? AuthLimits.callerBucket());
          case kit.ChangeNewRecoveryCodesStep(account: final id):
            codes = await runtime.factors.newRecoveryCodes(AccountId(id));
          case kit.ChangeRemoveFactorsStep(account: final id):
            await runtime.factors.remove(AccountId(id));
          case kit.ChangeNotifyStep(:final notice):
            await _notify(account!, notice);
          case kit.ChangeStoredPasswordStep(account: final id):
            answer = kit.ChangeAnswer.text((await _credential(AccountId(id)))?.secret);
          case kit.ChangeVerifyPasswordStep(hash: final stored):
            answer = kit.ChangeAnswer.whether(isTrue: await runtime.hasher.verify(password ?? '', stored));
          case kit.ChangeVerifyNothingStep():
            await runtime.hasher.verifyNothing(password ?? '');
          case kit.ChangeBreachedStep():
            answer = kit.ChangeAnswer.whether(isTrue: await runtime.refusesPassword(role, text ?? ''));
          case kit.ChangeHashPasswordStep():
            hash = await runtime.hasher.hash(text ?? '');
          case kit.ChangeStorePasswordStep(account: final id):
            await _store(AccountId(id), hash!);
          case kit.ChangeClaimStep(account: final id):
            await claimAccount(AccountId(id));
          case kit.ChangeProveEmailStep(account: final id):
            final provenAt = account?.emailVerifiedAt ?? Clock.now();
            await accountTable.where((o) => o.id.eq(AccountId(id))).update((o) => o.emailVerifiedAt(provenAt));
          case kit.ChangeRevokeSessionsStep(account: final id, :final keep):
            await runtime.sessions.revokeAll(AccountId(id), keep: keep == null ? null : SessionId(keep));
          case kit.ChangeRevokeTokensStep(account: final id, :final purposes):
            await runtime.tokens.revoke(AccountId(id), {for (final name in purposes) TokenPurpose.values.byName(name)});
          case kit.ChangeTellStep(account: final id, :final event, :final method):
            final callbacks = AuthCapability.callbacks;
            await callbacks.tell(
              switch (event) {
                kit.ChangeEvent.passwordChanged => callbacks.passwordChanged,
              },
              id,
              role.name,
              method,
            );
          case kit.ChangeSpendLinkStep(:final purpose):
            final token = await runtime.tokens.spendLink(link ?? '', TokenPurpose.values.byName(purpose));
            answer = kit.ChangeAnswer.token(_spent(token));
          case kit.ChangeSpendCodeStep(:final purpose, :final session):
            final token = await runtime.tokens.spendCode(
              PendingTokenId(challenge ?? ''),
              code ?? '',
              role: role.name,
              purposes: {TokenPurpose.values.byName(purpose)},
              deviceKey: session,
            );
            answer = kit.ChangeAnswer.token(_spent(token));
          case kit.ChangeReauthenticatedStep(:final session):
            await runtime.sessions.reauthenticated(SessionId(session));
          case kit.ChangeHolderStep(:final contact, :final address):
            final held = await _contact(contact).holder(role.name, address);
            answer = kit.ChangeAnswer.account(_read(held));
          case kit.ChangeSendLinkStep(account: final id, :final purpose, :final address):
            final kind = TokenPurpose.values.byName(purpose);
            if (runtime.messages.canSend(kind)) unawaited(_sendLink(AccountId(id), kind, address));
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
              kit.ChangeDenial.breachedPassword => ChangeRefusal.breachedPassword,
            });
          case kit.ChangeRefuseLimitedStep():
            return ChangeRefused.limited(decision! as Limited);
          case kit.ChangeSendCodeStep(
            account: final id,
            :final contact,
            :final purpose,
            :final address,
            :final session,
          ):
            final kind = TokenPurpose.values.byName(purpose);
            final (sent, secret) = await runtime.tokens.code(
              role: role.name,
              purpose: kind,
              target: address,
              deviceKey: session,
              accountId: AccountId(id),
            );
            await _contact(contact).deliver(
              runtime.messages,
              role,
              kind,
              address: address,
              secret: secret,
              accountId: AccountId(id),
            );
            return CodeSent(sent);
          case kit.ChangeAnswerLimitStep():
            return const Changed();
          case kit.ChangeAcceptedStep():
            decision = const Allowed(0);
            return const Changed();
        }
      }
    } finally {
      steps.close();
    }
  }

  /// Sends [notice] to the owner of [account]; a notice that cannot be
  /// sent is logged, since the change is already written.
  Future<void> _notify(Account account, kit.ChangeNotice notice) async {
    final kind = switch (notice) {
      kit.ChangeNotice.mfaEnabled => AuthNoticeKind.mfaEnabled,
      kit.ChangeNotice.mfaDisabled => AuthNoticeKind.mfaDisabled,
      kit.ChangeNotice.passwordChanged => AuthNoticeKind.passwordChanged,
    };
    try {
      await AuthCapability.runtime.messages.notify(role, account, kind);
    } on Object catch (error) {
      _log.warning(
        'notice not sent',
        fields: {'kind': kind.name, 'account': account.id, 'failure': error.runtimeType.toString()},
      );
    }
  }

  /// Sends [email] a link of [purpose] for [accountId]; a link that
  /// cannot be sent is logged, since nobody waits for it.
  Future<void> _sendLink(AccountId accountId, TokenPurpose purpose, String email) async {
    final runtime = AuthCapability.runtime;
    try {
      final secret = await runtime.tokens.link(accountId, role.name, purpose, email);
      await runtime.messages.send(role, purpose, email: email, secret: secret, accountId: accountId);
    } on Object catch (error) {
      _log.warning(
        'password reset link not sent',
        fields: {'account': accountId, 'reason': '$error'},
      );
    }
  }

  /// The password credential of [accountId], if any.
  Future<Credential?> _credential(AccountId accountId) =>
      credentialTable.where((o) => o.accountId.eq(accountId)..provider.eq('password')).one();

  /// Writes [hash] as the password of [accountId].
  Future<void> _store(AccountId accountId, String hash) async {
    final existing = await _credential(accountId);
    final written = await credentialTable.upsert(
      CredentialDraft(
        id: existing?.id ?? CredentialId(Identifier.next()),
        accountId: accountId,
        role: role.name,
        provider: 'password',
        subject: accountId,
        secret: hash,
        updatedAt: Clock.now(),
      ),
    );
    if (written case Rejected(:final refusal)) {
      throw StateError('The password could not be written: ${refusal.message}');
    }
  }

  /// The limit of the role the kit names [limit].
  RateLimit _limit(kit.ChangeLimit limit) => switch (limit) {
    kit.ChangeLimit.secondFactor => AuthLimits.secondFactor(role.name),
    kit.ChangeLimit.signInCaller => AuthLimits.signInCaller(role.name),
    kit.ChangeLimit.passwordChange => AuthLimits.passwordChange(role.name),
    kit.ChangeLimit.resetCaller => AuthLimits.resetCaller(role.name),
    kit.ChangeLimit.resetTarget => AuthLimits.resetTarget(role.name),
    kit.ChangeLimit.emailCodeCaller => AuthLimits.emailCodeCaller(role.name),
    kit.ChangeLimit.emailCodeTarget => AuthLimits.emailCodeTarget(role.name),
    kit.ChangeLimit.phoneCodeCaller => AuthLimits.phoneCodeCaller(role.name),
    kit.ChangeLimit.phoneCodeTarget => AuthLimits.phoneCodeTarget(role.name),
    kit.ChangeLimit.smsBudget => AuthLimits.smsBudget(role.name, role.smsHourlyLimit),
    kit.ChangeLimit.codeSent => AuthLimits.codeSent(role.name),
  };
}

/// The contact the kit names [contact].
Contact _contact(kit.ChangeContact contact) => switch (contact) {
  kit.ChangeContact.email => Contact.email,
  kit.ChangeContact.phone => Contact.phone,
};

/// [account] as the kit reads it.
kit.ChangeAccount? _read(Account? account) => account == null
    ? null
    : kit.ChangeAccount(
        account.id,
        role: account.role,
        email: account.email,
        phone: account.phone,
        isEmailVerified: account.emailVerifiedAt != null,
      );

/// [token] as the kit reads it.
kit.ChangeToken? _spent(PendingToken? token) =>
    token == null ? null : kit.ChangeToken(account: token.accountId, target: token.target);
