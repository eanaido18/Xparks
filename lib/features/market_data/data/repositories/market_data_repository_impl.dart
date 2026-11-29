import 'package:xparks/features/market_data/data/datasources/binance_rest_datasource.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/data/datasources/hive_candle_cache.dart';
import 'package:xparks/features/market_data/data/datasources/proxy_market_datasource.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';
import 'package:xparks/features/market_data/domain/repositories/market_data_repository.dart';

/// Decoupled Repository routing Crypto directly to Binance and Stocks/Forex
/// through Supabase Edge Function `market-proxy`, backed by Hive L0 cache.
class MarketDataRepositoryImpl implements MarketDataRepository {
  MarketDataRepositoryImpl({
    required BinanceRestDatasource binanceRest,
    required BinanceWsService binanceWs,
    required ProxyMarketDatasource proxyDatasource,
    required HiveCandleCache candleCache,
  })  : _binanceRest = binanceRest,
        _binanceWs = binanceWs,
        _proxyDatasource = proxyDatasource,
        _candleCache = candleCache;

  final BinanceRestDatasource _binanceRest;
  final BinanceWsService _binanceWs;
  final ProxyMarketDatasource _proxyDatasource;
  final HiveCandleCache _candleCache;

  @override
  Future<List<Candle>> getHistoricalCandles({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    int limit = 300,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final fresh = _candleCache.getFresh(symbol, timeframe);
      if (fresh != null) return fresh;
    }

    try {
      if (symbol.assetClass == AssetClass.crypto) {
        final candles = await _binanceRest.getKlines(
          symbol: symbol.symbol,
          timeframe: timeframe,
          limit: limit,
        );
        await _candleCache.put(symbol, timeframe, candles);
        return candles;
      } else {
        final result = await _proxyDatasource.getKlinesWithMeta(
          symbol: symbol.symbol,
          timeframe: timeframe,
          limit: limit,
        );
        // Do not cache stale L2 responses as fresh in Hive L0.
        if (!result.isStale) {
          await _candleCache.put(symbol, timeframe, result.candles);
        }
        return result.candles;
      }
    } catch (_) {
      final stale = _candleCache.getStale(symbol, timeframe);
      if (stale != null && stale.isNotEmpty) return stale;
      rethrow;
    }
  }

  @override
  Future<List<Candle>> getCandlesSince({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    required int afterTimeSec,
  }) async {
    final fetched = symbol.assetClass == AssetClass.crypto
        ? await _binanceRest.getKlines(
            symbol: symbol.symbol,
            timeframe: timeframe,
            limit: 300,
            startTimeMs: (afterTimeSec + 1) * 1000,
          )
        : await _proxyDatasource.getKlines(
            symbol: symbol.symbol,
            timeframe: timeframe,
            limit: 200,
            afterSec: afterTimeSec,
          );

    final newer = fetched.where((c) => c.timeSec > afterTimeSec).toList();
    if (newer.isNotEmpty) {
      final existing = _candleCache.getStale(symbol, timeframe) ?? const [];
      final mergedMap = <int, Candle>{
        for (final c in existing) c.timeSec: c,
        for (final c in newer) c.timeSec: c,
      };
      final mergedList = mergedMap.values.toList()
        ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
      await _candleCache.put(symbol, timeframe, mergedList);
    }
    return newer;
  }

  @override
  Stream<Candle> watchKlineStream({
    required MarketSymbol symbol,
    required Timeframe timeframe,
  }) {
    if (symbol.assetClass != AssetClass.crypto) {
      return const Stream.empty();
    }
    return _binanceWs.watchKline(symbol: symbol.symbol, timeframe: timeframe);
  }

  @override
  Future<List<MarketSymbol>> searchSymbols(
    String query, {
    AssetClass? filter,
  }) async {
    final results = <MarketSymbol>[];
    if (filter == null || filter == AssetClass.crypto) {
      results.addAll(_binanceRest.searchCrypto(query));
    }
    if (filter == null || filter != AssetClass.crypto) {
      final nonCrypto = await _proxyDatasource.searchSupportedSymbols(
        query,
        filter: filter,
      );
      results.addAll(nonCrypto);
    }
    return results;
  }
}
