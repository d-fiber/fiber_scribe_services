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

import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:fiber_scribe_services/testing.dart';

import 'support/auth_harness.dart';

void main() {
  final user = testRole('user');
  final staff = AuthClientBuilder('staff')..requireMfa();

  setUp(() => openAuth([user, staff]));
  tearDown(closeAuth);

  Future<SessionTokens> signedUp() async =>
      ((await asRequest(
                () => user.signUp.password(
                  email: freshEmail(),
                  password: 'a good password',
                  device: freshDevice(),
                ),
              ))
              as SignedIn)
          .session;

  group('sweep', () {
    late FixedClock clock;

    setUp(() {
      clock = FixedClock(DateTime.now().toUtc());
      Clock.use(clock.now);
      CacheStore.use(MemoryCacheStore());
      CronCapability.open(crons: [AuthCapability.sweep]);
    });
    tearDown(() async {
      await CronCapability.close();
      CronCapability.reset();
      CacheStore.use(null);
      Clock.reset();
    });

    test(
      'removes the expired sessions, tokens and bans, and only them',
      () async {
        final old = await signedUp();
        await AuthCapability.ban(
          old.accountId,
          reason: 'a day off',
          until: clock.now().add(const Duration(days: 1)),
        );
        clock.advance(const Duration(days: 31));
        final fresh = await signedUp();

        expect(await CronCapability.trigger(AuthCapability.sweep), isTrue);

        expect(await sessionTable.find(old.sessionId), isNull);
        expect(await sessionTable.find(fresh.sessionId), isNotNull);
        expect(await banTable.find(old.accountId), isNull);
        expect(
          await pendingTokenTable.where((o) => o.accountId.eq(old.accountId)).count(),
          0,
        );
        expect(
          await pendingTokenTable.where((o) => o.accountId.eq(fresh.accountId)).count(),
          1,
        );
      },
    );
  });

  test('signs an account out everywhere, and no other', () async {
    final email = freshEmail();
    final device = freshDevice();
    final first =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'a good password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    final second =
        (await asRequest(
                  () => user.signIn.password(
                    email: email,
                    password: 'a good password',
                    device: DeviceProof(
                      device.id,
                      token: first.deviceToken,
                    ),
                  ),
                )
                as SignedIn)
            .session;
    final other = await signedUp();
    expect(second.sessionId, isNot(first.sessionId));

    await AuthCapability.signOutEverywhere(first.accountId);

    for (final tokens in [first, second]) {
      expect(await sessionTable.find(tokens.sessionId), isNull);
      expect(await AuthCapability.refresh(tokens.refreshToken), isNull);
      expect(await AuthCapability.callerOf(tokens.accessToken), isNull);
    }
    expect(await AuthCapability.callerOf(other.accessToken), isNotNull);
    expect(await AuthCapability.refresh(other.refreshToken), isNotNull);
  });

  group('changeRole', () {
    final events = <AccountEvent>[];

    setUp(() {
      events.clear();
      AuthCapability.onRoleChanged((event) async => events.add(event));
    });

    Future<String> emailOf(AccountId accountId) async => (await accountTable.find(accountId))!.email!;

    test('moves an account and its password, closing its sessions', () async {
      final tokens = await signedUp();
      expect(
        await AuthCapability.changeRole(tokens.accountId, staff),
        isA<Changed>(),
      );
      expect((await accountTable.find(tokens.accountId))?.role, 'staff');
      expect(
        (await credentialTable.where((o) => o.accountId.eq(tokens.accountId)).one())?.role,
        'staff',
      );
      expect(await sessionTable.find(tokens.sessionId), isNull);
      expect(await AuthCapability.refresh(tokens.refreshToken), isNull);
      expect(await AuthCapability.callerOf(tokens.accessToken), isNull);
      expect(
        events.single.toJson(),
        {
          'account_id': tokens.accountId,
          'role': 'staff',
          'method': 'role',
          'previous_role': 'user',
        },
      );
    });

    test('asks the second factor the new role requires', () async {
      final tokens = await signedUp();
      final email = await emailOf(tokens.accountId);
      await AuthCapability.changeRole(tokens.accountId, staff);
      Future<SignInResult> signIn(AuthClient role) => asRequest(
        () => role.signIn.password(
          email: email,
          password: 'a good password',
          device: freshDevice(),
        ),
      );
      expect(await signIn(staff), isA<MfaEnrollmentRequired>());
      expect(
        ((await signIn(user)) as SignInRefused).reason,
        SignInRefusal.invalidCredentials,
      );
    });

    test('changes nothing when the new role holds the same email', () async {
      final tokens = await signedUp();
      final email = await emailOf(tokens.accountId);
      await asRequest(
        () => staff.signUp.password(
          email: email,
          password: 'another password',
          device: freshDevice(),
        ),
      );
      final refused = await AuthCapability.changeRole(tokens.accountId, staff);
      expect((refused as ChangeRefused).reason, ChangeRefusal.unavailable);
      expect((await accountTable.find(tokens.accountId))?.role, 'user');
      expect(await sessionTable.find(tokens.sessionId), isNotNull);
      expect(events, isEmpty);
    });

    test('refuses an unknown account, or one already in the role', () async {
      final tokens = await signedUp();
      for (final accountId in [
        AccountId(Identifier.next()),
        tokens.accountId,
      ]) {
        final refused = await AuthCapability.changeRole(accountId, user);
        expect(
          (refused as ChangeRefused).reason,
          ChangeRefusal.invalidInput,
          reason: accountId,
        );
      }
      expect(await sessionTable.find(tokens.sessionId), isNotNull);
    });

    test('refuses a role that was not opened', () async {
      final tokens = await signedUp();
      await expectLater(
        AuthCapability.changeRole(tokens.accountId, testRole('ghost')),
        throwsArgumentError,
      );
    });
  });

  group('without mail', () {
    setUp(SmtpCapability.reset);

    test('promises no email it cannot send', () async {
      final tokens = await signedUp();
      expect(sentMails(), isEmpty);
      expect(
        await AuthCapability.requestEmailVerification(tokens.accountId),
        isFalse,
      );
      final email = (await accountTable.find(tokens.accountId))!.email!;
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'a good password',
            device: freshDevice(),
          ),
        ),
        isA<SignedIn>(),
        reason: 'a new device is not challenged when no code can reach it',
      );
    });
  });
}
