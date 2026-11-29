import 'package:dio/dio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/config/env_config.dart';
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Calls Supabase Edge Function `market-proxy` for allowlisted Stocks & Forex.
class ProxyMarketDatasource {
  ProxyMarketDatasource(
    this._dio, {
    SupabaseClient? supabaseClient,
    String? baseUrl,
    String? anonKey,
  })  : _supabaseClient = supabaseClient,
        _baseUrl = baseUrl ?? EnvConfig.supabaseUrl,
        _anonKey = anonKey ?? EnvConfig.supabaseAnonKey;

  final Dio _dio;
  final SupabaseClient? _supabaseClient;
  final String _baseUrl;
  final String _anonKey;

  static const List<MarketSymbol> fallbackSupportedSymbols = [
    MarketSymbol(symbol: 'AAPL', displayName: 'Apple Inc.', assetClass: AssetClass.stock, exchange: 'NASDAQ'),
    MarketSymbol(symbol: 'MSFT', displayName: 'Microsoft Corp.', assetClass: AssetClass.stock, exchange: 'NASDAQ'),
    MarketSymbol(symbol: 'NVDA', displayName: 'NVIDIA Corp.', assetClass: AssetClass.stock, exchange: 'NASDAQ'),
    MarketSymbol(symbol: 'GOOGL', displayName: 'Alphabet Inc.', assetClass: AssetClass.stock, exchange: 'NASDAQ'),
    MarketSymbol(symbol: 'TSLA', displayName: 'Tesla Inc.', assetClass: AssetClass.stock, exchange: 'NASDAQ'),
    MarketSymbol(symbol: 'SPY', displayName: 'SPDR S&P 500 ETF', assetClass: AssetClass.stock, exchange: 'NYSE'),
    MarketSymbol(symbol: 'EUR/USD', displayName: 'Euro / US Dollar', assetClass: AssetClass.forex, exchange: 'FOREX'),
    MarketSymbol(symbol: 'GBP/USD', displayName: 'British Pound / US Dollar', assetClass: AssetClass.forex, exchange: 'FOREX'),
    MarketSymbol(symbol: 'USD/JPY', displayName: 'US Dollar / Japanese Yen', assetClass: AssetClass.forex, exchange: 'FOREX'),
    MarketSymbol(symbol: 'XAU/USD', displayName: 'Gold / US Dollar', assetClass: AssetClass.forex, exchange: 'FOREX'),
  ];

  Map<String, String> _authHeaders() {
    final accessToken =
        _supabaseClient?.auth.currentSession?.accessToken ?? _anonKey;
    return {
      'apikey': _anonKey,
      'Authorization': 'Bearer $accessToken',
    };
  }

  String get _endpointUrl => '$_baseUrl/functions/v1/market-proxy';

  Future<List<Candle>> getKlines({
    required String symbol,
    required Timeframe timeframe,
    int limit = 200,
    int? afterSec,
  }) async {
    final result = await getKlinesWithMeta(
      symbol: symbol,
      timeframe: timeframe,
      limit: limit,
      afterSec: afterSec,
    );
    return result.candles;
  }

  Future<({List<Candle> candles, bool isStale})> getKlinesWithMeta({
    required String symbol,
    required Timeframe timeframe,
    int limit = 200,
    int? afterSec,
  }) async {
    if (_baseUrl.isEmpty || _anonKey.isEmpty) {
      throw const ValidationFailure('Supabase configuration missing for stocks/forex');
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        _endpointUrl,
        options: Options(headers: _authHeaders()),
        queryParameters: {
          'type': 'klines',
          'symbol': symbol.toUpperCase(),
          'interval': timeframe.label,
          'limit': limit.clamp(10, 500),
          'after': ?afterSec,
        },
      );

      final body = response.data ?? const <String, dynamic>{};
      final rawCandles = body['candles'] as List<dynamic>? ?? const [];
      final isStale = body['stale'] as bool? ?? false;
      final candles = [
        for (final c in rawCandles)
          if (c is Map<String, dynamic>)
            Candle(
              timeSec: (c['time'] as num).toInt(),
              open: (c['open'] as num).toDouble(),
              high: (c['high'] as num).toDouble(),
              low: (c['low'] as num).toDouble(),
              close: (c['close'] as num).toDouble(),
              volume: (c['volume'] as num?)?.toDouble() ?? 0,
              isClosed: true,
            ),
      ];
      return (candles: candles, isStale: isStale);
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  Future<TickerTick> getQuote(String symbol) async {
    if (_baseUrl.isEmpty || _anonKey.isEmpty) {
      throw const ValidationFailure('Supabase configuration missing for stocks/forex');
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        _endpointUrl,
        options: Options(headers: _authHeaders()),
        queryParameters: {
          'type': 'quote',
          'symbol': symbol.toUpperCase(),
        },
      );
      final q = response.data ?? const <String, dynamic>{};
      return TickerTick(
        symbol: (q['symbol'] ?? symbol).toString().toUpperCase(),
        price: (q['price'] as num).toDouble(),
        changePercent24h: (q['changePercent'] as num?)?.toDouble() ?? 0,
        high24h: (q['high'] as num?)?.toDouble() ?? 0,
        low24h: (q['low'] as num?)?.toDouble() ?? 0,
        timestampSec: (q['timestamp'] as num?)?.toInt() ??
            (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000),
        isStale: q['stale'] as bool? ?? false,
      );
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  Future<List<MarketSymbol>> searchSupportedSymbols(
    String query, {
    AssetClass? filter,
  }) async {
    final q = query.trim().toUpperCase();
    final client = _supabaseClient;

    if (client != null) {
      try {
        var builder = client
            .from('supported_symbols')
            .select('symbol, display_name, asset_class, exchange')
            .eq('is_active', true);

        if (filter != null && filter != AssetClass.crypto) {
          builder = builder.eq('asset_class', filter.name);
        }

        final rows = await builder.order('symbol', ascending: true);
        final mapped = [
          for (final row in rows)
            MarketSymbol(
              symbol: row['symbol'].toString(),
              displayName: row['display_name'].toString(),
              assetClass: AssetClass.values.byName(row['asset_class'].toString()),
              exchange: row['exchange'].toString(),
            ),
        ];
        return _filterQuery(mapped, q, filter);
      } catch (_) {
        // Fallback to bundled allowlist when offline
      }
    }

    return _filterQuery(fallbackSupportedSymbols, q, filter);
  }

  List<MarketSymbol> _filterQuery(
    List<MarketSymbol> list,
    String q,
    AssetClass? filter,
  ) {
    return list.where((s) {
      if (filter != null && s.assetClass != filter) return false;
      if (q.isEmpty) return true;
      return s.symbol.toUpperCase().contains(q) ||
          s.displayName.toUpperCase().contains(q);
    }).toList();
  }
}
