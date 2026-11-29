import 'package:hive_ce_flutter/hive_flutter.dart';

/// Registry of Hive CE boxes split strictly by scope (guest vs user vs shared cache).
abstract final class HiveBoxes {
  // Shared cache
  static const String candleCache = 'candle_cache';

  // App metadata
  static const String appMeta = 'app_meta';
  static const String migratedForUserIdKey = 'migratedForUserId';

  // Guest-scoped boxes
  static const String guestWorkspaces = 'guest_workspaces';
  static const String guestWatchlist = 'guest_watchlist';
  static const String guestPortfolio = 'guest_portfolio';
  static const String guestAlerts = 'guest_alerts';
  static const String guestBackup = 'guest_backup';

  // User-scoped boxes (wiped completely on sign-out)
  static const String userWorkspaces = 'user_workspaces';
  static const String userWatchlist = 'user_watchlist';
  static const String userPortfolio = 'user_portfolio';
  static const String userAlerts = 'user_alerts';

  static const List<String> allBoxNames = [
    candleCache,
    appMeta,
    guestWorkspaces,
    guestWatchlist,
    guestPortfolio,
    guestAlerts,
    guestBackup,
    userWorkspaces,
    userWatchlist,
    userPortfolio,
    userAlerts,
  ];

  static const List<String> userScopedBoxNames = [
    userWorkspaces,
    userWatchlist,
    userPortfolio,
    userAlerts,
  ];

  /// Opens all boxes idempotently during app bootstrap.
  static Future<void> openAll() async {
    await Future.wait(allBoxNames.map(Hive.openBox<String>));
  }

  /// Wipes ALL user-scoped Hive boxes on sign-out (never relabels as guest).
  static Future<void> wipeUserScopedBoxes() async {
    for (final name in userScopedBoxNames) {
      if (Hive.isBoxOpen(name)) {
        await Hive.box<String>(name).clear();
      }
    }
    if (Hive.isBoxOpen(appMeta)) {
      await Hive.box<String>(appMeta).delete(migratedForUserIdKey);
    }
  }
}
