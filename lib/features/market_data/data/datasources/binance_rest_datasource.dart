import 'package:dio/dio.dart';
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Direct Client <-> Binance Public API REST datasource ($0 Supabase egress).
/// Uses `data-api.binance.vision` as primary (verified reachable from Indonesia)
/// with automatic fallback to `api.binance.com` on timeout or HTTP 451 geo-block.
class BinanceRestDatasource {
  BinanceRestDatasource(this._dio);

  final Dio _dio;

  static const List<String> hosts = [
    'https://data-api.binance.vision',
    'https://api.binance.com',
  ];

  static const List<MarketSymbol> curatedCryptoSymbols = [
    MarketSymbol(symbol: 'BTCUSDT', displayName: 'BTC / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'ETHUSDT', displayName: 'ETH / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'SOLUSDT', displayName: 'SOL / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'BNBUSDT', displayName: 'BNB / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'XRPUSDT', displayName: 'XRP / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'ADAUSDT', displayName: 'ADA / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'DOGEUSDT', displayName: 'DOGE / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'AVAXUSDT', displayName: 'AVAX / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'LINKUSDT', displayName: 'LINK / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'DOTUSDT', displayName: 'DOT / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'SUIUSDT', displayName: 'SUI / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'TONUSDT', displayName: 'TON / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'LTCUSDT', displayName: 'LTC / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'ARBUSDT', displayName: 'ARB / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
    MarketSymbol(symbol: 'NEARUSDT', displayName: 'NEAR / USDT', assetClass: AssetClass.crypto, exchange: 'BINANCE'),
  ];

  int _activeHostIndex = 0;

  Future<List<Candle>> getKlines({
    required String symbol,
    required Timeframe timeframe,
    int limit = 300,
    int? startTimeMs,
  }) async {
    Object? lastError;

    for (var attempt = 0; attempt < hosts.length; attempt++) {
      final host = hosts[(_activeHostIndex + attempt) % hosts.length];
      try {
        final response = await _dio.get<List<dynamic>>(
          '$host/api/v3/klines',
          queryParameters: {
            'symbol': symbol.toUpperCase(),
            'interval': timeframe.binanceCode,
            'limit': limit.clamp(1, 1000),
            'startTime': ?startTimeMs,
          },
        );
        _activeHostIndex = (_activeHostIndex + attempt) % hosts.length;
        final rows = response.data ?? const [];
        return _parseKlines(rows);
      } on DioException catch (e) {
        lastError = e;
        final status = e.response?.statusCode;
        // Rotate on timeout, network failure, 451 geo-block, or 5xx
        if (status == null || status == 451 || status >= 500) {
          continue;
        }
        throw ErrorMapper.mapDio(e);
      } catch (e) {
        throw ErrorMapper.mapException(e);
      }
    }

    if (lastError != null) {
      throw ErrorMapper.mapException(lastError);
    }
    throw const NetworkFailure('Unable to reach Binance REST API');
  }

  List<MarketSymbol> searchCrypto(String query) {
    final q = query.trim().toUpperCase();
    if (q.isEmpty) return curatedCryptoSymbols;
    return curatedCryptoSymbols
        .where(
          (s) =>
              s.symbol.contains(q) ||
              s.displayName.toUpperCase().contains(q),
        )
        .toList();
  }

  List<Candle> _parseKlines(List<dynamic> rows) {
    return [
      for (final r in rows)
        if (r is List && r.length >= 6)
          Candle(
            timeSec: (r[0] as num).toInt() ~/ 1000,
            open: double.parse(r[1].toString()),
            high: double.parse(r[2].toString()),
            low: double.parse(r[3].toString()),
            close: double.parse(r[4].toString()),
            volume: double.parse(r[5].toString()),
            isClosed: true,
          ),
    ];
  }
}
