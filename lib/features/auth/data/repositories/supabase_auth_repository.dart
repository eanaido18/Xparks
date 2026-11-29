import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/repositories/auth_repository.dart';

/// Supabase-backed [AuthRepository] (Email/Password + Google OAuth PKCE).
///
/// Guest Mode = no Supabase session: every getter/stream maps a missing (or
/// anonymous) user to [AuthUser.guest].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(
    this._auth, {
    required Future<bool> Function() launchGoogleOAuth,
    Future<void> Function()? wipeUserScopedBoxes,
  })  : _launchGoogleOAuth = launchGoogleOAuth,
        _wipeUserScopedBoxes =
            wipeUserScopedBoxes ?? HiveBoxes.wipeUserScopedBoxes;

  final GoTrueClient _auth;

  /// `signInWithOAuth` is a supabase_flutter extension method, so it is
  /// injected to keep this class unit-testable.
  final Future<bool> Function() _launchGoogleOAuth;
  final Future<void> Function() _wipeUserScopedBoxes;

  static AuthUser mapUser(User? user) {
    if (user == null || user.isAnonymous) return AuthUser.guest;
    final meta = user.userMetadata ?? const <String, dynamic>{};
    final displayName = (meta['display_name'] ?? meta['full_name'] ?? meta['name'])
        ?.toString();
    return AuthUser(
      id: user.id,
      email: user.email,
      displayName: (displayName == null || displayName.isEmpty) ? null : displayName,
      isGuest: false,
    );
  }

  @override
  AuthUser get currentUser => mapUser(_auth.currentUser);

  @override
  Stream<AuthUser> watchAuthState() async* {
    yield currentUser;
    // onAuthStateChange emits `initialSession` first, then `signedIn` after a
    // PKCE redirect is exchanged, so session restore always lands here.
    yield* _auth.onAuthStateChange
        .map((state) => mapUser(state.session?.user))
        .transform(
          StreamTransformer<AuthUser, AuthUser>.fromHandlers(
            handleError: (error, stackTrace, sink) =>
                sink.addError(ErrorMapper.mapException(error), stackTrace),
          ),
        );
  }

  @override
  Future<AuthUser> signInWithEmail(String email, String password) async {
    try {
      final response = await _auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = mapUser(response.user);
      if (user.isGuest) throw const AuthFailure('Sign-in returned no user');
      return user;
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  /// Returns [AuthUser.guest] when the project requires e-mail confirmation
  /// (no session is issued until the link is clicked).
  @override
  Future<AuthUser> signUpWithEmail(
    String email,
    String password, {
    String? displayName,
  }) async {
    try {
      final name = displayName?.trim();
      final response = await _auth.signUp(
        email: email.trim(),
        password: password,
        data: (name == null || name.isEmpty) ? null : {'display_name': name},
      );
      if (response.session == null) return AuthUser.guest;
      return mapUser(response.user);
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    try {
      final launched = await _launchGoogleOAuth();
      if (!launched) throw const AuthFailure('Could not open Google sign-in');
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  /// User-scoped Hive boxes are wiped even if the remote sign-out fails, so a
  /// shared device never leaks the previous account's data into Guest Mode.
  @override
  Future<void> signOut() async {
    Object? remoteError;
    try {
      await _auth.signOut();
    } catch (e) {
      remoteError = e;
    } finally {
      await _wipeUserScopedBoxes();
    }
    if (remoteError != null) throw ErrorMapper.mapException(remoteError);
  }
}
