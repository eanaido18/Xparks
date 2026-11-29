import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/data/repositories/guest_only_auth_repository.dart';
import 'package:xparks/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:xparks/features/auth/data/services/guest_migration_service_impl.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/entities/guest_migration_report.dart';
import 'package:xparks/features/auth/domain/repositories/auth_repository.dart';
import 'package:xparks/features/auth/domain/services/guest_migration_service.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/watchlist/presentation/providers/watchlist_providers.dart';

/// Android deep link for the Google OAuth PKCE callback.
/// Requires an intent-filter in AndroidManifest (CHANGE REQUEST to Antigravity).
const String kMobileAuthRedirect = 'com.xparks.app://login-callback';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (!AppBootstrap.isSupabaseReady) return GuestOnlyAuthRepository();
  final client = Supabase.instance.client;
  return SupabaseAuthRepository(
    client.auth,
    launchGoogleOAuth: () => client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? Uri.base.origin : kMobileAuthRedirect,
    ),
  );
});

/// Public contract (API_CONTRACTS.md §5): Guest vs Cloud mode for all features.
final authStateProvider = StreamProvider<AuthUser>(
  (ref) => ref.watch(authRepositoryProvider).watchAuthState(),
);

/// True while there is no signed-in user (also while auth is still loading).
final isGuestProvider = Provider<bool>(
  (ref) => ref.watch(authStateProvider.select((a) => a.value?.isGuest ?? true)),
);

/// Seam for Antigravity's [WorkspaceRepository] (chart, CP-1A/CP-2A).
/// `null` until CP-3 integration overrides it; the migration service then
/// leaves `migratedForUserId` unset so the workspace step runs later.
final migrationWorkspaceRepositoryProvider =
    Provider<WorkspaceRepository?>((ref) => null);

final guestMigrationServiceProvider = Provider<GuestMigrationService>(
  (ref) => GuestMigrationServiceImpl(
    cloudWatchlist: ref.watch(cloudWatchlistRepositoryProvider),
    workspaces: ref.watch(migrationWorkspaceRepositoryProvider),
    appMeta: Hive.box<String>(HiveBoxes.appMeta),
    guestPortfolio: Hive.box<String>(HiveBoxes.guestPortfolio),
    guestBackup: Hive.box<String>(HiveBoxes.guestBackup),
  ),
);

/// Runs Guest -> Cloud migration whenever a signed-in user appears in
/// [authStateProvider]. On web the Google PKCE redirect reloads the page, so
/// this fires after the session is restored, never inside signInWithGoogle().
final guestMigrationProvider = FutureProvider<GuestMigrationReport?>((ref) async {
  final user = await ref.watch(authStateProvider.future);
  if (user.isGuest) return null;
  return ref.read(guestMigrationServiceProvider).migrateIfNeeded(user);
});

/// UI-facing auth actions. `state` carries loading / mapped [Failure] errors.
final authControllerProvider =
    AsyncNotifierProvider<AuthController, void>(AuthController.new);

class AuthController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<AuthUser?> signInWithEmail(String email, String password) =>
      _run(() => _repo.signInWithEmail(email, password));

  /// Returns [AuthUser.guest] when e-mail confirmation is pending.
  Future<AuthUser?> signUpWithEmail(
    String email,
    String password, {
    String? displayName,
  }) =>
      _run(() => _repo.signUpWithEmail(email, password, displayName: displayName));

  Future<bool> signInWithGoogle() async =>
      await _run(() async {
        await _repo.signInWithGoogle();
        return true;
      }) ??
      false;

  Future<bool> signOut() async =>
      await _run(() async {
        await _repo.signOut();
        return true;
      }) ??
      false;

  Future<T?> _run<T>(Future<T> Function() op) async {
    state = const AsyncLoading();
    try {
      final result = await op();
      if (ref.mounted) state = const AsyncData(null);
      return result;
    } catch (e, st) {
      if (ref.mounted) state = AsyncError(ErrorMapper.mapException(e), st);
      return null;
    }
  }
}
