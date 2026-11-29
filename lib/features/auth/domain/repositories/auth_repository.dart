import '../entities/auth_user.dart';

abstract interface class AuthRepository {
  Stream<AuthUser> watchAuthState();
  AuthUser get currentUser;
  Future<AuthUser> signInWithEmail(String email, String password);
  Future<AuthUser> signUpWithEmail(
    String email,
    String password, {
    String? displayName,
  });

  /// Web: full-page PKCE redirect; migration runs after session restore, NOT here.
  Future<void> signInWithGoogle();

  /// Wipes ALL user-scoped Hive boxes (never relabels them as guest data).
  Future<void> signOut();
}
