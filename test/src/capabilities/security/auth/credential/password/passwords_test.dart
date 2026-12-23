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
import 'package:test/test.dart';

import '../../support/auth_harness.dart';

void main() {
  final user = testRole('user');

  setUp(() => openAuth([user]));
  tearDown(closeAuth);

  AuthenticatedCaller callerOf(SessionTokens session) => AuthenticatedCaller(
    id: session.accountId,
    role: 'user',
    sessionId: session.sessionId,
  );

  Future<_SignedUp> signedUp() async {
    final email = freshEmail();
    final device = freshDevice();
    final session =
        (await asRequest(
                  () => user.signUp.password(
                    email: email,
                    password: 'the first password',
                    device: device,
                  ),
                )
                as SignedIn)
            .session;
    forgetSentMails();
    return _SignedUp(
      email,
      device: DeviceProof(device.id, token: session.deviceToken),
      session: session,
    );
  }

  test(
    'resets a password through the link, and closes every session',
    () async {
      final made = await signedUp();
      final email = made.email;
      final device = made.device;
      final session = made.session;
      expect(
        await asRequest(() => user.passwords.requestReset(email)),
        isA<Allowed>(),
      );
      final link = await lastResetLink();
      expect(sentMails(), hasLength(1));
      expect(
        await user.passwords.reset(link, 'the second password'),
        isA<Changed>(),
      );
      expect(
        await user.passwords.reset(link, 'the third password'),
        isA<ChangeRefused>(),
        reason: 'a link is spent once',
      );
      expect(await AuthCapability.refresh(session.refreshToken), isNull);
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'the first password',
            device: device,
          ),
        ),
        isA<SignInRefused>(),
      );
      expect(
        await asRequest(
          () => user.signIn.password(
            email: email,
            password: 'the second password',
            device: device,
          ),
        ),
        isA<ChallengeRequired>(),
        reason: 'a reset that first proves the address forgets the devices',
      );
    },
  );

  test('answers before the link of a known address is written', () async {
    final made = await signedUp();
    final email = made.email;
    final answer = await asRequest(() => user.passwords.requestReset(email));
    final sentBeforeAnswer = sentMails().length;
    expect(answer, isA<Allowed>());
    expect(
      sentBeforeAnswer,
      0,
      reason: 'the answer must not wait for the link to be written and sent',
    );
    expect(await mailsOf(TokenPurpose.passwordReset), hasLength(1));
  });

  test('answers the same for an unknown address, and sends nothing', () async {
    expect(
      await asRequest(() => user.passwords.requestReset(freshEmail())),
      isA<Allowed>(),
    );
    expect(sentMails(), isEmpty);
  });

  test(
    'changes a password only with the current one, keeping the session asked',
    () async {
      final made = await signedUp();
      final session = made.session;
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'wrong password',
          next: 'the second password',
        ),
        isA<ChangeRefused>(),
      );
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'the first password',
          next: 'the second password',
        ),
        isA<Changed>(),
      );
      expect(await AuthCapability.refresh(session.refreshToken), isNotNull);
    },
  );

  test('accepts only the last reset link sent', () async {
    final made = await signedUp();
    final email = made.email;
    await asRequest(() => user.passwords.requestReset(email));
    final first = await lastResetLink();
    await asRequest(() => user.passwords.requestReset(email));
    final second = await lastResetLink(count: 2);
    expect(
      await user.passwords.reset(first, 'the second password'),
      isA<ChangeRefused>(),
    );
    expect(
      await user.passwords.reset(second, 'the second password'),
      isA<Changed>(),
    );
  });

  test('drops the reset links pending once the password changes', () async {
    final made = await signedUp();
    final email = made.email;
    final session = made.session;
    await asRequest(() => user.passwords.requestReset(email));
    final link = await lastResetLink();
    expect(
      await user.passwords.change(
        callerOf(session),
        current: 'the first password',
        next: 'the second password',
      ),
      isA<Changed>(),
    );
    expect(
      await user.passwords.reset(link, 'the third password'),
      isA<ChangeRefused>(),
    );
  });

  test(
    'blocks the changes of an account after five wrong current passwords',
    () async {
      final made = await signedUp();
      final session = made.session;
      for (var attempt = 0; attempt < 5; attempt++) {
        await user.passwords.change(
          callerOf(session),
          current: 'a wrong password',
          next: 'the second password',
        );
      }
      expect(
        await user.passwords.change(
          callerOf(session),
          current: 'the first password',
          next: 'the second password',
        ),
        isA<ChangeRefused>().having(
          (refused) => refused.reason,
          'reason',
          ChangeRefusal.tooManyAttempts,
        ),
        reason: 'the right password is not even checked while blocked',
      );
    },
  );

  test('keeps a change of password made when its notice cannot be sent', () async {
    // Arrange
    final made = await signedUp();
    final email = made.email;
    final device = made.device;
    final session = made.session;
    breakMail();

    // Act
    final changed = await asRequest(
      () => user.passwords.change(callerOf(session), current: 'the first password', next: 'the second password'),
    );
    final signedIn = await asRequest(
      () => user.signIn.password(email: email, password: 'the second password', device: device),
    );

    // Assert
    expect(changed, isA<Changed>());
    expect(signedIn, isA<SignedIn>());
  });

  test('keeps a password set when its notice cannot be sent', () async {
    // Arrange
    final made = await signedUp();
    final email = made.email;
    final device = made.device;
    final session = made.session;
    breakMail();

    // Act
    final set = await asRequest(() => user.passwords.set(callerOf(session), 'the second password'));
    final signedIn = await asRequest(
      () => user.signIn.password(email: email, password: 'the second password', device: device),
    );

    // Assert
    expect(set, isA<Changed>());
    expect(signedIn, isA<SignedIn>());
  });

  test('keeps a password reset when its notice cannot be sent', () async {
    // Arrange
    final made = await signedUp();
    final email = made.email;
    final device = made.device;
    await asRequest(() => user.passwords.requestReset(email));
    final link = await lastResetLink();
    breakMail();

    // Act
    final reset = await asRequest(() => user.passwords.reset(link, 'the third password'));
    forgetSentMails();
    final signedIn = await asRequest(
      () => user.signIn.password(email: email, password: 'the third password', device: device),
    );

    // Assert
    expect(reset, isA<Changed>());
    expect(signedIn, isNot(isA<SignInRefused>()));
  });
}

/// An account a test made: email, device, session.
final class _SignedUp {
  const _SignedUp(this.email, {required this.device, required this.session});

  final String email;

  final DeviceProof device;

  final SessionTokens session;
}
