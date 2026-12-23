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

import 'dart:convert';

import 'package:engine/kit.dart' as kit;

import '../../../../clients/postgres/table/write/write_result.dart';
import '../../../../process/policy/policy.dart';
import '../../../../types/values/clock.dart';
import '../tables/gen/database.dart';
import 'token_purpose.dart';

/// Codes and links spent once: a sign-in code, a password reset, an email
/// proof, the code of a sign-up.
///
/// Only the HMAC of the secret, keyed with the token secret of the server,
/// is written: a copy of the table gives no usable token. A new token of a
/// role, a purpose and an address removes the ones it replaces, so only the
/// last code or link sent works, and an email read late cannot be used
/// after a newer one. Each token remembers the address it was sent to,
/// which its flow compares with the account's before it acts.
///
/// Each guess takes one attempt on the row itself before its secret is
/// compared, and the fifth wrong one removes the token: a six-digit code is
/// compared at most [maxAttempts] times, even against guesses sent all at
/// once, whether or not Valkey answers; a ticket, whose secret cannot be
/// guessed, counts its misses after the comparison ([checkTicket]).
/// Spending removes the row, in one statement that only one caller can
/// win, so a token presented twice finds nothing the second time.
///
/// The engine makes each token and judges each guess, so every instance
/// applies the same rules; this class reads and writes the rows it asks
/// for.
///
/// ```dart
/// final tokens = OneTimeTokens(settings.tokenSecret);
/// final link = await tokens.link(accountId, 'user', TokenPurpose.passwordReset, 'ada@example.com');
/// await tokens.spendLink(link, TokenPurpose.passwordReset); // the token
/// await tokens.spendLink(link, TokenPurpose.passwordReset); // null
/// ```
final class OneTimeTokens {
  /// Tokens keyed with the token secret of the server.
  OneTimeTokens(String secret) : _key = utf8.encode(secret);

  /// How many wrong secrets a token takes before it is removed, as the
  /// engine holds it.
  static int get maxAttempts => Policy.count('tokens.max_attempts');

  /// The token secret of the server, the key of the HMAC.
  final List<int> _key;

  /// The challenge that names a new code of six digits for [purpose] in
  /// [role], sent to [target] for the device [deviceKey], and the code
  /// itself.
  ///
  /// [accountId] is the account the code opens, null for a sign-up whose
  /// account does not exist yet, which keeps what it will be made of in
  /// [payload]. The codes of that role, purpose and address sent before
  /// stop working.
  Future<IssuedCode> code({
    required String role,
    required TokenPurpose purpose,
    required String target,
    required String deviceKey,
    AccountId? accountId,
    String? payload,
  }) async {
    final issued = _issue(kit.TokenKind.code, purpose);
    final challenge = PendingTokenId(issued.id);
    await _replace(
      PendingTokenDraft(
        id: challenge,
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: issued.secretHash,
        target: target,
        deviceKey: deviceKey,
        payload: payload,
        expiresAt: issued.expiresAt,
      ),
    );
    return IssuedCode(challenge, code: issued.presented);
  }

  /// A challenge shaped like the ones [code] answers, which names no code.
  ///
  /// A flow that must not say whether an address is in use answers it
  /// where it sends no code, so the two answers cannot be told apart, and
  /// confirming it fails as a wrong code does.
  PendingTokenId decoy() => PendingTokenId(kit.tokenDecoy());

  /// A link token for [accountId] of [role] and [purpose], sent to
  /// [target], `<id>.<secret>`.
  ///
  /// The links of that role, purpose and address sent before stop working.
  Future<String> link(
    AccountId accountId,
    String role,
    TokenPurpose purpose,
    String target,
  ) async {
    final issued = _issue(kit.TokenKind.link, purpose);
    await _replace(
      PendingTokenDraft(
        id: PendingTokenId(issued.id),
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: issued.secretHash,
        target: target,
        expiresAt: issued.expiresAt,
      ),
    );
    return issued.presented;
  }

  /// A ticket of [purpose] for [accountId] of [role], held by the device
  /// [deviceKey], `<id>.<secret>`, with [payload] kept until it is spent.
  ///
  /// A ticket is what a client holds between two steps of a sign-in, the
  /// password then the second factor: it proves the first step without
  /// opening a session. The tickets of that role, purpose and account
  /// issued before stop working.
  Future<String> ticket({
    required String role,
    required TokenPurpose purpose,
    required AccountId accountId,
    required String deviceKey,
    String? payload,
  }) async {
    final issued = _issue(kit.TokenKind.link, purpose);
    await _replace(
      PendingTokenDraft(
        id: PendingTokenId(issued.id),
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: issued.secretHash,
        target: accountId,
        deviceKey: deviceKey,
        payload: payload,
        expiresAt: issued.expiresAt,
      ),
    );
    return issued.presented;
  }

  /// The token of the ticket [ticket], of one of [purposes] in [role], held
  /// by the device [deviceKey], when it is good; it stays in place.
  ///
  /// The step after a ticket may fail, a wrong code of the authenticator
  /// app, and the person tries again with the same ticket: [remove] spends
  /// it once that step succeeded. A wrong secret counts one attempt, and the
  /// one that reaches [maxAttempts] removes the ticket.
  ///
  /// Unlike [spend], the secret is compared before the attempt is counted:
  /// a ticket carries 32 random bytes, which no number of guesses sent at
  /// once can find, while reserving an attempt for each check would refuse
  /// a right ticket presented [maxAttempts] times at once.
  Future<PendingToken?> checkTicket(
    String ticket, {
    required String role,
    required Set<TokenPurpose> purposes,
    required String deviceKey,
  }) => _judge(
    kit.TokenSpend.ticket(
      ticket,
      purposes: _names(purposes),
      role: role,
      deviceKey: deviceKey,
      key: _key,
      now: Clock.now(),
    ),
  );

  /// A new challenge of [purpose] in [role], for [accountId] when it is
  /// known, held by [deviceKey], as the base64url of 32 random bytes that a
  /// passkey signs or an identity token carries as its nonce.
  ///
  /// The challenge comes back alone, inside the client data the passkey
  /// signed or beside the identity token, so the token is found by a
  /// digest of the challenge itself, and only the HMAC of the challenge is
  /// stored. The challenges of that role, purpose and holder issued before
  /// stop working.
  Future<String> challenge({
    required String role,
    required TokenPurpose purpose,
    required String deviceKey,
    AccountId? accountId,
  }) async {
    final issued = _issue(kit.TokenKind.challenge, purpose);
    await _replace(
      PendingTokenDraft(
        id: PendingTokenId(issued.id),
        accountId: accountId,
        role: role,
        purpose: purpose,
        secretHash: issued.secretHash,
        target: deviceKey,
        deviceKey: deviceKey,
        expiresAt: issued.expiresAt,
      ),
    );
    return issued.presented;
  }

  /// Spends the [challenge] a passkey signed or an identity token carried,
  /// of [purpose] in [role], held by [deviceKey], and answers its token, or
  /// null when it is unknown, spent, expired, or held by another device.
  ///
  /// The removal is one statement that only one caller can win, so two
  /// requests that present the same challenge at once spend it once.
  Future<PendingToken?> spendChallenge(
    String challenge, {
    required String role,
    required TokenPurpose purpose,
    required String deviceKey,
  }) => _judge(
    kit.TokenSpend.challenge(
      challenge,
      purposes: [purpose.name],
      role: role,
      deviceKey: deviceKey,
      key: _key,
      now: Clock.now(),
    ),
  );

  /// Spends the token [id] a check let through, and answers whether this
  /// call is the one that spent it.
  Future<bool> remove(PendingTokenId id) async => switch (await pendingTokenTable.where((o) => o.id.eq(id)).delete()) {
    Written(value: 1) => true,
    _ => false,
  };

  /// Spends the code [code] of the challenge [id], sent in [role] for one
  /// of [purposes] to the device [deviceKey], and answers its token, or
  /// null, as [spend] does.
  Future<PendingToken?> spendCode(
    PendingTokenId id,
    String code, {
    required String role,
    required Set<TokenPurpose> purposes,
    required String deviceKey,
  }) => spend(id, purposes, code, role: role, deviceKey: deviceKey);

  /// Spends the token [id] for one of [purposes] with [secret], and
  /// answers it, or null when it does not exist, has expired, belongs to
  /// another role than [role] when given, was sent for another device than
  /// [deviceKey], has spent its [maxAttempts], or the secret is wrong.
  ///
  /// The checks that need no secret come before anything is counted, so a
  /// token presented from the wrong device stays in place for its owner.
  /// Each try then reserves one attempt before its secret is compared, and
  /// the attempt that reaches [maxAttempts] removes the token when wrong.
  Future<PendingToken?> spend(
    PendingTokenId id,
    Set<TokenPurpose> purposes,
    String secret, {
    String? role,
    String? deviceKey,
  }) => _judge(
    kit.TokenSpend.secret(
      id,
      secret: secret,
      purposes: _names(purposes),
      role: role,
      deviceKey: deviceKey,
      key: _key,
      now: Clock.now(),
    ),
  );

  /// Spends the link token [link] of [purpose], `<id>.<secret>`, as
  /// [spend] does, or answers null when [link] has no identifier.
  Future<PendingToken?> spendLink(String link, TokenPurpose purpose) => _judge(
    kit.TokenSpend.link(link, purposes: [purpose.name], key: _key, now: Clock.now()),
  );

  /// Removes every token of [accountId] for one of [purposes], once what
  /// they were sent for no longer holds, such as the codes and reset links
  /// of a password just replaced; no purpose removes nothing.
  Future<void> revoke(AccountId accountId, Set<TokenPurpose> purposes) async {
    if (purposes.isEmpty) return;
    await pendingTokenTable.where((o) => o.accountId.eq(accountId)..purpose.isIn(purposes)).delete();
  }

  /// Removes the expired tokens, and answers how many.
  Future<int> sweep() async => switch (await pendingTokenTable.where((o) => o.expiresAt.lt(Clock.now())).delete()) {
    Written(:final value) => value,
    Rejected() => 0,
  };

  /// A new token of [kind] for [purpose], made by the engine now.
  kit.IssuedToken _issue(kit.TokenKind kind, TokenPurpose purpose) =>
      kit.issueToken(kind, purpose: purpose.name, key: _key, now: Clock.now());

  /// Runs the guess [spend] of the engine on the table: reserves the
  /// attempts, reads the tickets, counts the misses and removes the tokens
  /// it asks for, and answers the token it accepts, or null.
  ///
  /// The attempt of a code, a link or a challenge is taken in the one
  /// statement that finds the token, before any secret is compared: a
  /// token takes its [maxAttempts] comparisons and no more, however many
  /// guesses arrive at once.
  Future<PendingToken?> _judge(kit.TokenSpend spend) async {
    try {
      var answer = const kit.TokenSpendAnswer.nothing();
      PendingToken? token;
      while (true) {
        switch (spend.next(answer)) {
          case kit.TokenSpendReserve(
            :final id,
            :final purposes,
            :final role,
            :final deviceKey,
            :final belowAttempts,
            :final after,
          ):
            final reserved = await pendingTokenTable
                .where((o) {
                  o
                    ..id.eq(PendingTokenId(id))
                    ..purpose.isIn({for (final purpose in purposes) TokenPurpose.values.byName(purpose)})
                    ..attempts.lt(belowAttempts)
                    ..expiresAt.gt(after);
                  if (role != null) o.role.eq(role);
                  return deviceKey == null ? o.deviceKey.isNull() : o.deviceKey.eq(deviceKey);
                })
                .updateReturning((o) => o.incrementAttempts(1));
            token = switch (reserved) {
              Written(value: [final row]) => row,
              _ => null,
            };
            answer = token == null
                ? const kit.TokenSpendAnswer.missing()
                : kit.TokenSpendAnswer.reserved(secretHash: token.secretHash, attempts: token.attempts);
          case kit.TokenSpendFind(:final id):
            token = await pendingTokenTable.find(PendingTokenId(id));
            answer = token == null
                ? const kit.TokenSpendAnswer.missing()
                : kit.TokenSpendAnswer.found(
                    token.purpose.name,
                    role: token.role,
                    deviceKey: token.deviceKey,
                    attempts: token.attempts,
                    expiresAt: token.expiresAt,
                    secretHash: token.secretHash,
                  );
          case kit.TokenSpendMiss(:final id):
            final counted = await pendingTokenTable
                .where((o) => o.id.eq(PendingTokenId(id)))
                .updateReturning((o) => o.incrementAttempts(1));
            answer = switch (counted) {
              Written(value: [final row, ...]) => kit.TokenSpendAnswer.missed(attempts: row.attempts),
              _ => const kit.TokenSpendAnswer.missing(),
            };
          case kit.TokenSpendRemove(:final id):
            answer = kit.TokenSpendAnswer.removed(isRemoved: await remove(PendingTokenId(id)));
          case kit.TokenSpendAccept():
            return token;
          case kit.TokenSpendRefuse():
            return null;
        }
      }
    } finally {
      spend.close();
    }
  }

  /// The names of [purposes], as their rows keep them.
  static List<String> _names(Set<TokenPurpose> purposes) => [for (final purpose in purposes) purpose.name];

  /// Writes [token], and removes the tokens of the same role, purpose and
  /// address it replaces.
  ///
  /// Throws a [StateError] when the row cannot be written.
  Future<void> _replace(PendingTokenDraft token) async {
    await pendingTokenTable
        .where(
          (o) => o
            ..role.eq(token.role)
            ..purpose.eq(token.purpose)
            ..target.eq(token.target),
        )
        .delete();
    final written = await pendingTokenTable.insert(token);
    if (written case Rejected(:final refusal)) {
      throw StateError('A token could not be written: ${refusal.message}');
    }
  }
}

/// A code just issued: the pending token that checks it, and the code
/// itself, to send to its address.
final class IssuedCode {
  /// The [challenge] that checks [code].
  const IssuedCode(this.challenge, {required this.code});

  /// The pending token the code is checked against.
  final PendingTokenId challenge;

  /// The code, sent to its address and never stored.
  final String code;
}
