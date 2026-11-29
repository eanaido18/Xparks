import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_local_data_source.dart';
import 'package:xparks/features/watchlist/data/repositories/cloud_watchlist_repository.dart';

import 'watchlist_test_helpers.dart';

void main() {
  final hive = TempHive();
  late FakeWatchlistRemote remote;
  late WatchlistLocalDataSource cache;
  late WatchlistLocalDataSource guest;
  late CloudWatchlistRepository repo;

  setUp(() async {
    await hive.setUp();
    remote = FakeWatchlistRemote();
    cache = WatchlistLocalDataSource(await hive.open(HiveBoxes.userWatchlist));
    guest = WatchlistLocalDataSource(await hive.open(HiveBoxes.guestWatchlist));
    repo = CloudWatchlistRepository(remote: remote, cache: cache, guest: guest);
  });

  tearDown(() => hive.tearDown());

  group('getWatchlist', () {
    test('fetches from Supabase and refreshes the user_watchlist cache', () async {
      remote.rows = itemsOf(['BTCUSDT', 'AAPL']);
      expect(codesOf(await repo.getWatchlist()), ['BTCUSDT', 'AAPL']);
      expect(codesOf(cache.read()), ['BTCUSDT', 'AAPL']);
    });

    test('falls back to the cache when the network fails', () async {
      await cache.write(itemsOf(['ETHUSDT']));
      remote.nextError = Exception('SocketException: offline');
      expect(codesOf(await repo.getWatchlist()), ['ETHUSDT']);
    });

    test('does not hide auth failures behind the cache', () async {
      await cache.write(itemsOf(['ETHUSDT']));
      remote.nextError = const PostgrestException(message: 'JWT expired', code: 'PGRST301');
      await expectLater(repo.getWatchlist(), throwsA(isA<AuthFailure>()));
    });
  });

  group('delta sync', () {
    setUp(() async {
      remote.rows = itemsOf(['A', 'B', 'C']);
      await repo.getWatchlist();
    });

    test('add sends exactly one insert with the next sort order', () async {
      await repo.addSymbol(sym('D'));
      expect(remote.inserted.single.symbol.symbol, 'D');
      expect(remote.inserted.single.sortOrder, 3);
      expect(codesOf(cache.read()), ['A', 'B', 'C', 'D']);
    });

    test('duplicate add sends nothing', () async {
      await repo.addSymbol(sym('B'));
      expect(remote.inserted, isEmpty);
    });

    test('server QUOTA_WATCHLIST maps to QuotaExceededFailure, cache unchanged', () async {
      remote.nextError = const PostgrestException(
        message: 'QUOTA_WATCHLIST: max 30 symbols',
        code: 'P0001',
      );
      await expectLater(
        repo.addSymbol(sym('D')),
        throwsA(isA<QuotaExceededFailure>().having((f) => f.limit, 'limit', 30)),
      );
      expect(codesOf(cache.read()), ['A', 'B', 'C']);
    });

    test('31st symbol is rejected locally without a network call', () async {
      remote.rows = itemsOf([for (var i = 0; i < 30; i++) 'S$i']);
      await repo.getWatchlist();
      await expectLater(repo.addSymbol(sym('X')), throwsA(isA<QuotaExceededFailure>()));
      expect(remote.inserted, isEmpty);
    });

    test('remove sends one delete and re-indexes the cache', () async {
      await repo.removeSymbol('A');
      expect(remote.deleted, ['A']);
      expect(cache.read().map((i) => i.sortOrder), [0, 1]);
    });

    test('reorder sends only rows whose order changed', () async {
      await repo.reorder(['B', 'A', 'C']);
      expect(codesOf(remote.sortUpdates.single), ['B', 'A']);
      expect(codesOf(cache.read()), ['B', 'A', 'C']);
    });

    test('reorder to the same order sends nothing', () async {
      await repo.reorder(['A', 'B', 'C']);
      expect(remote.sortUpdates, isEmpty);
    });
  });

  group('migrateGuestToCloud', () {
    test('no guest items -> no RPC call', () async {
      expect(await repo.migrateGuestToCloud(), isEmpty);
      expect(remote.mergeCalls, isEmpty);
    });

    test('calls merge_guest_watchlist once, clears guest box, returns drops', () async {
      remote.rows = itemsOf(['A']);
      remote.mergeDrops = ['Z'];
      await guest.write(itemsOf(['A', 'B', 'Z']));

      expect(await repo.migrateGuestToCloud(), ['Z']);
      expect(codesOf(remote.mergeCalls.single), ['A', 'B', 'Z']);
      expect(guest.read(), isEmpty);
      expect(codesOf(cache.read()), ['A', 'B', 'Z']);

      // Idempotent: second call finds nothing to merge.
      expect(await repo.migrateGuestToCloud(), isEmpty);
      expect(remote.mergeCalls, hasLength(1));
    });

    test('failed RPC keeps guest data for a later retry', () async {
      await guest.write(itemsOf(['A']));
      remote.nextError = Exception('offline');
      await expectLater(repo.migrateGuestToCloud(), throwsA(isA<Failure>()));
      expect(codesOf(guest.read()), ['A']);
    });
  });
}
