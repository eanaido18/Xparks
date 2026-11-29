import 'dart:io';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_remote_data_source.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

MarketSymbol sym(String code, [AssetClass assetClass = AssetClass.crypto]) =>
    MarketSymbol(
      symbol: code,
      displayName: code,
      assetClass: assetClass,
      exchange: assetClass == AssetClass.crypto ? 'BINANCE' : 'US',
    );

List<WatchlistItem> itemsOf(List<String> codes) => [
      for (var i = 0; i < codes.length; i++)
        WatchlistItem(symbol: sym(codes[i]), sortOrder: i),
    ];

List<String> codesOf(List<WatchlistItem> items) =>
    items.map((i) => i.symbol.symbol).toList();

/// Real Hive CE on a temp directory (VM tests only, not inside testWidgets).
class TempHive {
  late Directory dir;

  Future<void> setUp() async {
    dir = await Directory.systemTemp.createTemp('xparks_hive_test');
    Hive.init(dir.path);
  }

  Future<Box<String>> open(String name) => Hive.openBox<String>(name);

  Future<void> tearDown() async {
    await Hive.deleteFromDisk();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a lock briefly; temp dir is cleaned by the OS.
    }
  }
}

/// In-memory stand-in for Supabase `watchlists` + `merge_guest_watchlist`.
class FakeWatchlistRemote implements WatchlistRemoteDataSource {
  List<WatchlistItem> rows = [];
  Object? nextError;
  int fetchCalls = 0;
  final List<WatchlistItem> inserted = [];
  final List<String> deleted = [];
  final List<List<WatchlistItem>> sortUpdates = [];
  final List<List<WatchlistItem>> mergeCalls = [];
  List<String> mergeDrops = [];

  void _maybeThrow() {
    final e = nextError;
    if (e != null) {
      nextError = null;
      throw e;
    }
  }

  @override
  Future<List<WatchlistItem>> fetchAll() async {
    fetchCalls++;
    _maybeThrow();
    return List.of(rows);
  }

  @override
  Future<void> insert(WatchlistItem item) async {
    _maybeThrow();
    inserted.add(item);
    rows.add(item);
  }

  @override
  Future<void> delete(String symbolCode) async {
    _maybeThrow();
    deleted.add(symbolCode);
    rows = WatchlistOps.remove(rows, symbolCode);
  }

  @override
  Future<void> updateSortOrders(List<WatchlistItem> changed) async {
    _maybeThrow();
    sortUpdates.add(changed);
    final orders = {for (final c in changed) c.symbol.symbol: c.sortOrder};
    rows = WatchlistOps.normalize([
      for (final r in rows)
        WatchlistItem(symbol: r.symbol, sortOrder: orders[r.symbol.symbol] ?? r.sortOrder),
    ]);
  }

  @override
  Future<List<String>> mergeGuest(List<WatchlistItem> guestItems) async {
    _maybeThrow();
    mergeCalls.add(guestItems);
    var merged = List.of(rows);
    for (final g in guestItems) {
      if (merged.length >= 30) break;
      if (!WatchlistOps.contains(merged, g.symbol.symbol)) {
        merged = [...merged, WatchlistItem(symbol: g.symbol, sortOrder: merged.length)];
      }
    }
    rows = merged;
    return mergeDrops;
  }
}

/// In-memory [WatchlistRepository] for widget tests (no Hive I/O in fake async).
class FakeWatchlistRepository implements WatchlistRepository {
  FakeWatchlistRepository(List<String> codes) : items = itemsOf(codes);

  List<WatchlistItem> items;
  Failure? failNext;
  final List<String> calls = [];

  void _maybeFail() {
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
  }

  @override
  Future<List<WatchlistItem>> getWatchlist() async => List.of(items);

  @override
  Future<void> addSymbol(MarketSymbol symbol) async {
    calls.add('add:${symbol.symbol}');
    _maybeFail();
    items = WatchlistOps.append(items, symbol);
  }

  @override
  Future<void> removeSymbol(String symbolCode) async {
    calls.add('remove:$symbolCode');
    _maybeFail();
    items = WatchlistOps.remove(items, symbolCode);
  }

  @override
  Future<void> reorder(List<String> orderedSymbols) async {
    calls.add('reorder:${orderedSymbols.join(',')}');
    _maybeFail();
    items = WatchlistOps.reorder(items, orderedSymbols);
  }

  @override
  Future<List<String>> migrateGuestToCloud() async => const [];
}
