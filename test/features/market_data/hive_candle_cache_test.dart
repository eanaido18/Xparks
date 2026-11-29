import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/features/market_data/data/datasources/hive_candle_cache.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

void main() {
  late Directory tempDir;
  late Box<String> box;
  late DateTime now;

  const btc = MarketSymbol(
    symbol: 'BTCUSDT',
    displayName: 'BTC / USDT',
    assetClass: AssetClass.crypto,
    exchange: 'BINANCE',
  );

  const sampleCandles = [
    Candle(timeSec: 1700000000, open: 100, high: 105, low: 98, close: 103, volume: 10),
  ];

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('xparks_candle_cache_');
    Hive.init(tempDir.path);
    box = await Hive.openBox<String>('candle_cache_test');
    now = DateTime.utc(2026, 11, 29, 12, 0, 0);
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteFromDisk();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('respects intraday (60s) vs daily (3600s) TTL and keeps stale fallback', () async {
    final cache = HiveCandleCache(box, clock: () => now);
    await cache.put(btc, Timeframe.h1, sampleCandles);
    await cache.put(btc, Timeframe.d1, sampleCandles);

    now = now.add(const Duration(seconds: 61));
    expect(cache.getFresh(btc, Timeframe.h1), isNull);
    expect(cache.getStale(btc, Timeframe.h1), sampleCandles);
    expect(cache.getFresh(btc, Timeframe.d1), sampleCandles);

    now = now.add(const Duration(seconds: 3600));
    expect(cache.getFresh(btc, Timeframe.d1), isNull);
  });

  test('evicts least-recently-accessed entries beyond maxEntries', () async {
    final cache = HiveCandleCache(box, clock: () => now, maxEntries: 2);

    const eth = MarketSymbol(
      symbol: 'ETHUSDT',
      displayName: 'ETH / USDT',
      assetClass: AssetClass.crypto,
      exchange: 'BINANCE',
    );
    const sol = MarketSymbol(
      symbol: 'SOLUSDT',
      displayName: 'SOL / USDT',
      assetClass: AssetClass.crypto,
      exchange: 'BINANCE',
    );

    await cache.put(btc, Timeframe.h1, sampleCandles);
    now = now.add(const Duration(milliseconds: 10));
    await cache.put(eth, Timeframe.h1, sampleCandles);

    // Touch BTC so ETH becomes least recently accessed
    now = now.add(const Duration(milliseconds: 10));
    expect(cache.getFresh(btc, Timeframe.h1), isNotNull);

    now = now.add(const Duration(milliseconds: 10));
    await cache.put(sol, Timeframe.h1, sampleCandles);

    expect(box.length, 2);
    expect(cache.getFresh(btc, Timeframe.h1), isNotNull);
    expect(cache.getFresh(eth, Timeframe.h1), isNull);
    expect(cache.getFresh(sol, Timeframe.h1), isNotNull);
  });
}
