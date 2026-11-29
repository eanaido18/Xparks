import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/data/repositories/guest_only_auth_repository.dart';
import 'package:xparks/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

User supaUser(String id, {String? email, Map<String, dynamic>? meta, bool anonymous = false}) =>
    User(
      id: id,
      appMetadata: const {},
      userMetadata: meta,
      aud: 'authenticated',
      email: email,
      createdAt: '2026-11-29T00:00:00Z',
      isAnonymous: anonymous,
    );

Session sessionFor(User user) =>
    Session(accessToken: 'token', tokenType: 'bearer', user: user);

void main() {
  late MockGoTrueClient auth;
  late StreamController<AuthState> authEvents;
  late int wipeCalls;
  late bool googleLaunchResult;
  late SupabaseAuthRepository repo;

  setUp(() {
    auth = MockGoTrueClient();
    authEvents = StreamController<AuthState>();
    wipeCalls = 0;
    googleLaunchResult = true;
    when(() => auth.currentUser).thenReturn(null);
    when(() => auth.onAuthStateChange).thenAnswer((_) => authEvents.stream);
    repo = SupabaseAuthRepository(
      auth,
      launchGoogleOAuth: () async => googleLaunchResult,
      wipeUserScopedBoxes: () async => wipeCalls++,
    );
  });

  // Not awaited: close() on a never-listened controller never completes.
  tearDown(() {
    authEvents.close();
  });

  group('mapUser', () {
    test('null and anonymous users are Guest Mode', () {
      expect(SupabaseAuthRepository.mapUser(null), AuthUser.guest);
      expect(SupabaseAuthRepository.mapUser(supaUser('x', anonymous: true)), AuthUser.guest);
    });

    test('display name falls back display_name -> full_name -> name', () {
      expect(
        SupabaseAuthRepository.mapUser(supaUser('u', meta: {'full_name': 'Kevin F'})).displayName,
        'Kevin F',
      );
      expect(
        SupabaseAuthRepository.mapUser(
          supaUser('u', meta: {'display_name': 'KF', 'name': 'other'}),
        ).displayName,
        'KF',
      );
    });
  });

  group('watchAuthState', () {
    test('starts as guest, follows session changes (incl. PKCE restore)', () async {
      final user = supaUser('u1', email: 'a@b.co');
      final emitted = <AuthUser>[];
      final sub = repo.watchAuthState().listen(emitted.add);

      authEvents
        ..add(AuthState(AuthChangeEvent.initialSession, null))
        ..add(AuthState(AuthChangeEvent.signedIn, sessionFor(user)))
        ..add(AuthState(AuthChangeEvent.signedOut, null));
      await pumpEventQueue();
      await sub.cancel();

      expect(emitted.map((u) => u.isGuest), [true, true, false, true]);
      expect(emitted[2].id, 'u1');
      expect(emitted[2].email, 'a@b.co');
    });

    test('stream errors are mapped to AuthFailure', () async {
      final errors = <Object>[];
      final sub = repo.watchAuthState().listen((_) {}, onError: errors.add);
      authEvents.addError(const AuthException('PKCE code verifier not found'));
      await pumpEventQueue();
      await sub.cancel();
      expect(errors.single, isA<AuthFailure>());
    });
  });

  group('email / password', () {
    test('signInWithEmail trims the email and maps the user', () async {
      when(() => auth.signInWithPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenAnswer((_) async => AuthResponse(user: supaUser('u1', email: 'a@b.co')));

      final user = await repo.signInWithEmail('  a@b.co ', 'secret1');

      expect(user.id, 'u1');
      expect(user.isGuest, isFalse);
      verify(() => auth.signInWithPassword(email: 'a@b.co', password: 'secret1')).called(1);
    });

    test('invalid credentials map to AuthFailure', () async {
      when(() => auth.signInWithPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenThrow(const AuthException('Invalid login credentials', statusCode: '400'));

      await expectLater(
        repo.signInWithEmail('a@b.co', 'bad'),
        throwsA(isA<AuthFailure>().having((f) => f.message, 'message', 'Invalid login credentials')),
      );
    });

    test('signUp sends display_name and returns guest when confirmation is pending', () async {
      when(() => auth.signUp(
            email: any(named: 'email'),
            password: any(named: 'password'),
            data: any(named: 'data'),
          )).thenAnswer((_) async => AuthResponse(user: supaUser('u2')));

      final user = await repo.signUpWithEmail('a@b.co', 'secret1', displayName: ' Kev ');

      expect(user, AuthUser.guest);
      verify(() => auth.signUp(
            email: 'a@b.co',
            password: 'secret1',
            data: {'display_name': 'Kev'},
          )).called(1);
    });

    test('signUp with an immediate session returns the signed-in user', () async {
      final u = supaUser('u3', email: 'c@d.co');
      when(() => auth.signUp(
            email: any(named: 'email'),
            password: any(named: 'password'),
            data: any(named: 'data'),
          )).thenAnswer((_) async => AuthResponse(session: sessionFor(u)));

      final user = await repo.signUpWithEmail('c@d.co', 'secret1');
      expect(user.id, 'u3');
      expect(user.isGuest, isFalse);
    });
  });

  group('Google OAuth (PKCE)', () {
    test('launches the provider flow and does not resolve a user itself', () async {
      await repo.signInWithGoogle();
      verifyNever(() => auth.signInWithPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ));
    });

    test('failure to open the browser is an AuthFailure', () async {
      googleLaunchResult = false;
      await expectLater(repo.signInWithGoogle(), throwsA(isA<AuthFailure>()));
    });
  });

  group('signOut', () {
    test('wipes user-scoped boxes', () async {
      when(() => auth.signOut()).thenAnswer((_) async {});
      await repo.signOut();
      expect(wipeCalls, 1);
    });

    test('still wipes when the remote sign-out fails, then reports it', () async {
      when(() => auth.signOut()).thenThrow(const AuthException('network down'));
      await expectLater(repo.signOut(), throwsA(isA<AuthFailure>()));
      expect(wipeCalls, 1);
    });
  });

  group('HiveBoxes.wipeUserScopedBoxes (default wiring)', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('xparks_auth_hive');
      Hive.init(dir.path);
      await HiveBoxes.openAll();
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // ignore Windows file locks
      }
    });

    test('signOut clears user boxes + migratedForUserId but keeps guest data', () async {
      when(() => auth.signOut()).thenAnswer((_) async {});
      final realRepo = SupabaseAuthRepository(auth, launchGoogleOAuth: () async => true);

      await Hive.box<String>(HiveBoxes.userWatchlist).put('items', '[{"s":"AAPL"}]');
      await Hive.box<String>(HiveBoxes.userPortfolio).put('cash', '9000');
      await Hive.box<String>(HiveBoxes.appMeta).put(HiveBoxes.migratedForUserIdKey, 'u1');
      await Hive.box<String>(HiveBoxes.guestWatchlist).put('items', '[{"s":"BTCUSDT"}]');

      await realRepo.signOut();

      for (final name in HiveBoxes.userScopedBoxNames) {
        expect(Hive.box<String>(name).isEmpty, isTrue, reason: name);
      }
      expect(Hive.box<String>(HiveBoxes.appMeta).get(HiveBoxes.migratedForUserIdKey), isNull);
      expect(Hive.box<String>(HiveBoxes.guestWatchlist).get('items'), isNotNull);
    });
  });

  group('GuestOnlyAuthRepository (Supabase not configured)', () {
    test('is always guest and rejects cloud sign-in with AuthFailure', () async {
      var wiped = 0;
      final guestRepo = GuestOnlyAuthRepository(wipeUserScopedBoxes: () async => wiped++);

      expect(guestRepo.currentUser, AuthUser.guest);
      expect(await guestRepo.watchAuthState().first, AuthUser.guest);
      await expectLater(guestRepo.signInWithEmail('a@b.co', 'x'), throwsA(isA<AuthFailure>()));
      await expectLater(guestRepo.signInWithGoogle(), throwsA(isA<AuthFailure>()));
      await guestRepo.signOut();
      expect(wiped, 1);
    });
  });
}
