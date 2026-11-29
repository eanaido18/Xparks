import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/data/services/guest_migration_service_impl.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

class FakeCloudWatchlist implements WatchlistRepository {
  int migrateCalls = 0;
  List<String> drops = const [];
  Failure? failNext;

  @override
  Future<List<String>> migrateGuestToCloud() async {
    migrateCalls++;
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
    return drops;
  }

  @override
  Future<List<WatchlistItem>> getWatchlist() async => const [];
  @override
  Future<void> addSymbol(MarketSymbol symbol) async {}
  @override
  Future<void> removeSymbol(String symbolCode) async {}
  @override
  Future<void> reorder(List<String> orderedSymbols) async {}
}

class FakeWorkspaces implements WorkspaceRepository {
  int migrateCalls = 0;
  List<String> keptInBackup = const [];

  @override
  Future<List<String>> migrateGuestToCloud() async {
    migrateCalls++;
    return keptInBackup;
  }

  @override
  Future<ChartWorkspace> loadWorkspace(MarketSymbol symbol) => throw UnimplementedError();
  @override
  Future<void> saveLocalImmediate(ChartWorkspace workspace) => throw UnimplementedError();
  @override
  Future<ChartWorkspace> syncToCloudIfChanged(ChartWorkspace workspace) =>
      throw UnimplementedError();
  @override
  Future<void> syncDirtyWorkspaces() => throw UnimplementedError();
}

void main() {
  const user = AuthUser(id: 'user-1', email: 'a@b.co', isGuest: false);
  final fixedNow = DateTime.utc(2026, 11, 29, 6, 0);

  late Directory dir;
  late Box<String> appMeta;
  late Box<String> guestPortfolio;
  late Box<String> guestBackup;
  late FakeCloudWatchlist watchlist;
  late FakeWorkspaces workspaces;

  GuestMigrationServiceImpl service({bool withWorkspaces = true}) => GuestMigrationServiceImpl(
        cloudWatchlist: watchlist,
        workspaces: withWorkspaces ? workspaces : null,
        appMeta: appMeta,
        guestPortfolio: guestPortfolio,
        guestBackup: guestBackup,
        clock: () => fixedNow,
      );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('xparks_migration');
    Hive.init(dir.path);
    appMeta = await Hive.openBox<String>(HiveBoxes.appMeta);
    guestPortfolio = await Hive.openBox<String>(HiveBoxes.guestPortfolio);
    guestBackup = await Hive.openBox<String>(HiveBoxes.guestBackup);
    watchlist = FakeCloudWatchlist();
    workspaces = FakeWorkspaces();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // ignore Windows file locks
    }
  });

  test('guest user -> nothing happens', () async {
    final report = await service().migrateIfNeeded(AuthUser.guest);
    expect(report.droppedWatchlistSymbols, isEmpty);
    expect(watchlist.migrateCalls, 0);
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), isNull);
  });

  test('signed-in user -> watchlist RPC + workspaces, then marks migratedForUserId', () async {
    watchlist.drops = ['DOGEUSDT'];
    workspaces.keptInBackup = ['BTCUSDT'];

    final report = await service().migrateIfNeeded(user);

    expect(watchlist.migrateCalls, 1);
    expect(workspaces.migrateCalls, 1);
    expect(report.droppedWatchlistSymbols, ['DOGEUSDT']);
    expect(report.workspacesKeptInBackup, ['BTCUSDT']);
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), 'user-1');
  });

  test('idempotent: a second sign-in for the same user does nothing', () async {
    final s = service();
    await s.migrateIfNeeded(user);
    await s.migrateIfNeeded(user);
    await service().migrateIfNeeded(user); // fresh instance, same Hive marker
    expect(watchlist.migrateCalls, 1);
    expect(workspaces.migrateCalls, 1);
  });

  test('concurrent calls (initialSession + signedIn) share one run', () async {
    final s = service();
    await Future.wait([s.migrateIfNeeded(user), s.migrateIfNeeded(user)]);
    expect(watchlist.migrateCalls, 1);
  });

  test('a different user on the same device migrates again', () async {
    await service().migrateIfNeeded(user);
    await service().migrateIfNeeded(const AuthUser(id: 'user-2', isGuest: false));
    expect(watchlist.migrateCalls, 2);
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), 'user-2');
  });

  test('without WorkspaceRepository (pre CP-1A) the user is NOT marked', () async {
    final s = service(withWorkspaces: false);
    await s.migrateIfNeeded(user);
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), isNull);
    await s.migrateIfNeeded(user);
    expect(watchlist.migrateCalls, 2, reason: 'retries until the workspace step can run');
  });

  test('guest paper trading is archived read-only, never migrated', () async {
    await guestPortfolio.put('portfolio', '{"cash":8500}');
    await guestPortfolio.put('orders', '[{"id":"o1"}]');

    final report = await service().migrateIfNeeded(user);

    expect(report.guestPaperDataArchived, isTrue);
    expect(guestPortfolio.isEmpty, isTrue);
    final key = GuestMigrationServiceImpl.paperArchiveKey('user-1', fixedNow.millisecondsSinceEpoch);
    final archive = jsonDecode(guestBackup.get(key)!) as Map<String, dynamic>;
    expect(archive['userId'], 'user-1');
    expect(archive['entries'], {'portfolio': '{"cash":8500}', 'orders': '[{"id":"o1"}]'});
  });

  test('no guest paper data -> nothing archived', () async {
    final report = await service().migrateIfNeeded(user);
    expect(report.guestPaperDataArchived, isFalse);
    expect(guestBackup.isEmpty, isTrue);
  });

  test('watchlist failure propagates and leaves the user unmarked for retry', () async {
    watchlist.failNext = const NetworkFailure();
    final s = service();
    await expectLater(s.migrateIfNeeded(user), throwsA(isA<NetworkFailure>()));
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), isNull);

    await s.migrateIfNeeded(user);
    expect(appMeta.get(HiveBoxes.migratedForUserIdKey), 'user-1');
  });
}
