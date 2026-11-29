import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/repositories/auth_repository.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/auth/presentation/screens/auth_screen.dart';

class FakeAuthRepository implements AuthRepository {
  final List<String> calls = [];
  Failure? failWith;
  AuthUser signUpResult = AuthUser.guest;

  @override
  AuthUser get currentUser => AuthUser.guest;

  @override
  Stream<AuthUser> watchAuthState() => Stream.value(AuthUser.guest);

  @override
  Future<AuthUser> signInWithEmail(String email, String password) async {
    calls.add('email:$email');
    if (failWith != null) throw failWith!;
    return AuthUser(id: 'u1', email: email, isGuest: false);
  }

  @override
  Future<AuthUser> signUpWithEmail(String email, String password, {String? displayName}) async {
    calls.add('signup:$email:$displayName');
    return signUpResult;
  }

  @override
  Future<void> signInWithGoogle() async => calls.add('google');

  @override
  Future<void> signOut() async => calls.add('signout');
}

void main() {
  late FakeAuthRepository repo;
  late int doneCalls;

  Future<void> pump(WidgetTester tester) async {
    repo = FakeAuthRepository();
    doneCalls = 0;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: AuthScreen(onDone: () => doneCalls++)),
      ),
    );
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('validates email and password before calling the repository', (tester) async {
    await pump(tester);
    await tester.enterText(field('Email'), 'not-an-email');
    await tester.enterText(field('Password'), '123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Use at least 6 characters'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('successful email sign-in calls onDone', (tester) async {
    await pump(tester);
    await tester.enterText(field('Email'), 'a@b.co');
    await tester.enterText(field('Password'), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(repo.calls, ['email:a@b.co']);
    expect(doneCalls, 1);
  });

  testWidgets('failure message from the repository is shown', (tester) async {
    await pump(tester);
    repo.failWith = const AuthFailure('Invalid login credentials');
    await tester.enterText(field('Email'), 'a@b.co');
    await tester.enterText(field('Password'), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid login credentials'), findsOneWidget);
    expect(doneCalls, 0);
  });

  testWidgets('sign-up pending confirmation shows a hint instead of finishing', (tester) async {
    await pump(tester);
    await tester.tap(find.text('New here? Create an account'));
    await tester.pump();
    await tester.enterText(field('Display name (optional)'), 'Kev');
    await tester.enterText(field('Email'), 'a@b.co');
    await tester.enterText(field('Password'), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(repo.calls, ['signup:a@b.co:Kev']);
    expect(find.textContaining('Check your e-mail'), findsOneWidget);
    expect(doneCalls, 0);
  });

  testWidgets('Google and guest buttons', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['google']);

    await tester.ensureVisible(find.text('Continue as guest'));
    await tester.tap(find.text('Continue as guest'));
    expect(doneCalls, 1);
  });
}
