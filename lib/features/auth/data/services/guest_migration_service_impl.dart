import 'dart:convert';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/entities/guest_migration_report.dart';
import 'package:xparks/features/auth/domain/services/guest_migration_service.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

/// One-time Guest -> Cloud migration (API_CONTRACTS.md §3.2).
///
/// Every step is idempotent on its own (guest boxes are emptied after a
/// successful step), and `migratedForUserId` is written only once ALL steps
/// succeed. If [workspaces] is not available yet (CP-1A/CP-2A not merged),
/// the user is not marked, so the workspace step runs on a later sign-in.
class GuestMigrationServiceImpl implements GuestMigrationService {
  GuestMigrationServiceImpl({
    required WatchlistRepository cloudWatchlist,
    required WorkspaceRepository? workspaces,
    required Box<String> appMeta,
    required Box<String> guestPortfolio,
    required Box<String> guestBackup,
    DateTime Function()? clock,
  })  : _cloudWatchlist = cloudWatchlist,
        _workspaces = workspaces,
        _appMeta = appMeta,
        _guestPortfolio = guestPortfolio,
        _guestBackup = guestBackup,
        _clock = clock ?? DateTime.now;

  final WatchlistRepository _cloudWatchlist;
  final WorkspaceRepository? _workspaces;
  final Box<String> _appMeta;
  final Box<String> _guestPortfolio;
  final Box<String> _guestBackup;
  final DateTime Function() _clock;

  final Map<String, Future<GuestMigrationReport>> _inFlight = {};

  static String paperArchiveKey(String userId, int epochMs) =>
      'paper_archive:$userId:$epochMs';

  @override
  Future<GuestMigrationReport> migrateIfNeeded(AuthUser user) {
    if (user.isGuest) return Future.value(const GuestMigrationReport());
    if (_appMeta.get(HiveBoxes.migratedForUserIdKey) == user.id) {
      return Future.value(const GuestMigrationReport());
    }
    // Auth streams can emit the same user twice in quick succession
    // (initialSession + signedIn); share one run per user.
    // Block body on purpose: returning the removed Future from whenComplete
    // would make the Future wait on itself (deadlock).
    return _inFlight[user.id] ??= _run(user).whenComplete(() {
      _inFlight.remove(user.id);
    });
  }

  Future<GuestMigrationReport> _run(AuthUser user) async {
    final archived = await _archiveGuestPaperTrading(user.id);
    final dropped = await _cloudWatchlist.migrateGuestToCloud();
    final keptInBackup = await _workspaces?.migrateGuestToCloud();

    if (keptInBackup != null) {
      await _appMeta.put(HiveBoxes.migratedForUserIdKey, user.id);
    }

    return GuestMigrationReport(
      droppedWatchlistSymbols: dropped,
      workspacesKeptInBackup: keptInBackup ?? const [],
      guestPaperDataArchived: archived,
    );
  }

  /// Guest paper trading is NEVER migrated: it is copied read-only into
  /// `guest_backup` and the guest portfolio box is emptied.
  Future<bool> _archiveGuestPaperTrading(String userId) async {
    if (_guestPortfolio.isEmpty) return false;
    final now = _clock().toUtc();
    final entries = <String, String>{
      for (final key in _guestPortfolio.keys)
        key.toString(): _guestPortfolio.get(key) ?? '',
    };
    await _guestBackup.put(
      paperArchiveKey(userId, now.millisecondsSinceEpoch),
      jsonEncode({
        'archivedAt': now.toIso8601String(),
        'userId': userId,
        'entries': entries,
      }),
    );
    await _guestPortfolio.clear();
    return true;
  }
}
