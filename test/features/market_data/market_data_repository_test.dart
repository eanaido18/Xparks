import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/data/datasources/binance_rest_datasource.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/data/datasources/hive_candle_cache.dart';
import 'package:xparks/features/market_data/data/datasources/proxy_market_datasource.dart';
import 'package:xparks/features/market_data/data/repositories/market_data_repository_impl.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

class _MockBinanceRest extends Mock implements BinanceRestDatasource {}
class _MockBinanceWs extends Mock implements BinanceWsService {}
class _MockProxyDs extends Mock implements ProxyMarketDatasource {}

void main() {
  late Directory tempDir;
  late Box<String> box;
  late _MockBinanceRest mockRest;
  late _MockBinanceWs mockWs;
  late _MockProxyDs mockProxy;
  late MarketDataRepositoryImpl repo;
  late DateTime now;

  const btc = MarketSymbol(symbol: 'BTCUSDT', displayName: 'BTC / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE');
  const aapl = MarketSymbol(symbol: 'AAPL', displayName: 'Apple Inc.', assetClass: AssetClass.stock, exchange: 'NASDAQ');

  const c1 = Candle(timeSec: 1700000000, open: 100, high: 102, low: 99, close: 101, volume: 10);
  const c2 = Candle(timeSec: 1700003600, open: 101, high: 104, low: 100, close: 103, volume: 12);

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('xparks_repo_');
    Hive.init(tempDir.path);
    box = await Hive.openBox<String>('repo_cache_test');
    now = DateTime.utc(2026, 11, 29, 12, 0, 0);

    mockRest = _MockBinanceRest();
    mockWs = _MockBinanceWs();
    mockProxy = _MockProxyDs();

    repo = MarketDataRepositoryImpl(
      binanceRest: mockRest,
      binanceWs: mockWs,
      proxyDatasource: mockProxy,
      candleCache: HiveCandleCache(box, clock: () => now),
    );
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteFromDisk();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('routes crypto to Binance, caches in Hive, and falls back to stale cache on failure', () async {
    when(() => mockRest.getKlines(symbol: 'BTCUSDT', timeframe: Timeframe.h1, limit: 300))
        .thenAnswer((_) async => [c1]);

    // 1st call -> network
    final first = await repo.getHistoricalCandles(symbol: btc, timeframe: Timeframe.h1);
    expect(first, [c1]);
    verify(() => mockRest.getKlines(symbol: 'BTCUSDT', timeframe: Timeframe.h1, limit: 300)).called(1);

    // 2nd call within TTL -> Hive hit (0 network calls)
    final second = await repo.getHistoricalCandles(symbol: btc, timeframe: Timeframe.h1);
    expect(second, [c1]);
    verifyNever(() => mockRest.getKlines(symbol: 'BTCUSDT', timeframe: Timeframe.h1, limit: 300));

    // Expire TTL and fail network -> falls back to stale cache
    now = now.add(const Duration(seconds: 120));
    when(() => mockRest.getKlines(symbol: 'BTCUSDT', timeframe: Timeframe.h1, limit: 300))
        .thenThrow(const NetworkFailure('offline'));
    final stale = await repo.getHistoricalCandles(symbol: btc, timeframe: Timeframe.h1);
    expect(stale, [c1]);
  });

  test('routes stocks/forex to Edge proxy, skips Hive L0 on stale L2, and merges gap candles', () async {
    when(() => mockProxy.getKlinesWithMeta(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200))
        .thenAnswer((_) async => (candles: [c1], isStale: false));
    when(() => mockProxy.getKlines(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200, afterSec: 1700000000))
        .thenAnswer((_) async => [c2]);

    final hist = await repo.getHistoricalCandles(symbol: aapl, timeframe: Timeframe.d1, limit: 200);
    expect(hist, [c1]);
    verify(() => mockProxy.getKlinesWithMeta(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200)).called(1);

    final gap = await repo.getCandlesSince(symbol: aapl, timeframe: Timeframe.d1, afterTimeSec: 1700000000);
    expect(gap, [c2]);

    // Cache now holds merged [c1, c2] (0 network calls)
    final cachedMerged = await repo.getHistoricalCandles(symbol: aapl, timeframe: Timeframe.d1, limit: 200);
    expect(cachedMerged, [c1, c2]);
    verifyNever(() => mockProxy.getKlinesWithMeta(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200));

    // Stale L2 response is NOT cached as fresh
    now = now.add(const Duration(seconds: 4000));
    when(() => mockProxy.getKlinesWithMeta(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200))
        .thenAnswer((_) async => (candles: [c1], isStale: true));
    final staleResp = await repo.getHistoricalCandles(symbol: aapl, timeframe: Timeframe.d1, limit: 200);
    expect(staleResp, [c1]);
    // Subsequent call still hits proxy because stale was not cached as fresh
    await repo.getHistoricalCandles(symbol: aapl, timeframe: Timeframe.d1, limit: 200);
    verify(() => mockProxy.getKlinesWithMeta(symbol: 'AAPL', timeframe: Timeframe.d1, limit: 200)).called(2);
  });
}
