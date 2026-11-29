import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_local_data_source.dart';
import 'package:xparks/features/watchlist/data/repositories/guest_watchlist_repository.dart';

import 'watchlist_test_helpers.dart';

void main() {
  final hive = TempHive();
  late WatchlistLocalDataSource local;
  late GuestWatchlistRepository repo;

  setUp(() async {
    await hive.setUp();
    local = WatchlistLocalDataSource(await hive.open(HiveBoxes.guestWatchlist));
    repo = GuestWatchlistRepository(local);
  });

  tearDown(() => hive.tearDown());

  test('add / remove / reorder persist to Hive guest_watchlist', () async {
    await repo.addSymbol(sym('BTCUSDT'));
    await repo.addSymbol(sym('ETHUSDT'));
    await repo.addSymbol(sym('SOLUSDT'));
    await repo.removeSymbol('ETHUSDT');
    await repo.reorder(['SOLUSDT', 'BTCUSDT']);

    // A fresh repository instance reads the same persisted state.
    final reloaded = GuestWatchlistRepository(local);
    final items = await reloaded.getWatchlist();
    expect(codesOf(items), ['SOLUSDT', 'BTCUSDT']);
    expect(items.map((i) => i.sortOrder), [0, 1]);
  });

  test('duplicate add is a no-op', () async {
    await repo.addSymbol(sym('BTCUSDT'));
    await repo.addSymbol(sym('BTCUSDT'));
    expect(await repo.getWatchlist(), hasLength(1));
  });

  test('31st symbol throws QuotaExceededFailure and is not stored', () async {
    for (var i = 0; i < 30; i++) {
      await repo.addSymbol(sym('S$i'));
    }
    await expectLater(
      repo.addSymbol(sym('ONEMORE')),
      throwsA(isA<QuotaExceededFailure>()),
    );
    expect(await repo.getWatchlist(), hasLength(30));
  });

  test('corrupt local entries are skipped, not fatal', () async {
    final box = await hive.open(HiveBoxes.guestWatchlist);
    await box.put(
      WatchlistLocalDataSource.itemsKey,
      '[{"s":"BTCUSDT","n":"BTC","a":"crypto","e":"BINANCE","o":0},{"s":"BAD","a":"bonds"}]',
    );
    expect(codesOf(await repo.getWatchlist()), ['BTCUSDT']);
  });

  test('migrateGuestToCloud requires sign-in', () {
    expect(repo.migrateGuestToCloud(), throwsA(isA<AuthFailure>()));
  });
}
