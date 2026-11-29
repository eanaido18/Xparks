import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/repositories/auth_repository.dart';

/// Used when Supabase is not configured (no `env/*.json`): the app runs fully
/// in Guest Mode and every cloud sign-in path reports a clear [AuthFailure].
class GuestOnlyAuthRepository implements AuthRepository {
  GuestOnlyAuthRepository({Future<void> Function()? wipeUserScopedBoxes})
      : _wipeUserScopedBoxes =
            wipeUserScopedBoxes ?? HiveBoxes.wipeUserScopedBoxes;

  final Future<void> Function() _wipeUserScopedBoxes;

  static const _notConfigured =
      AuthFailure('Cloud sync is not configured. Continue in Guest Mode.');

  @override
  AuthUser get currentUser => AuthUser.guest;

  @override
  Stream<AuthUser> watchAuthState() => Stream.value(AuthUser.guest);

  @override
  Future<AuthUser> signInWithEmail(String email, String password) =>
      Future.error(_notConfigured);

  @override
  Future<AuthUser> signUpWithEmail(
    String email,
    String password, {
    String? displayName,
  }) =>
      Future.error(_notConfigured);

  @override
  Future<void> signInWithGoogle() => Future.error(_notConfigured);

  @override
  Future<void> signOut() => _wipeUserScopedBoxes();
}
