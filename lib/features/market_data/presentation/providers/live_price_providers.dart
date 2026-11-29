import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/network/dio_client.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/market_data/data/datasources/binance_rest_datasource.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/data/datasources/hive_candle_cache.dart';
import 'package:xparks/features/market_data/data/datasources/proxy_market_datasource.dart';
import 'package:xparks/features/market_data/data/repositories/live_price_hub_impl.dart';
import 'package:xparks/features/market_data/data/repositories/market_data_repository_impl.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/repositories/live_price_hub.dart';
import 'package:xparks/features/market_data/domain/repositories/market_data_repository.dart';

final marketDioProvider = Provider<Dio>((ref) {
  final dio = DioClientFactory.create();
  ref.onDispose(dio.close);
  return dio;
});

final hiveCandleCacheProvider = Provider<HiveCandleCache>(
  (ref) => HiveCandleCache(Hive.box<String>(HiveBoxes.candleCache)),
);

final binanceRestDatasourceProvider = Provider<BinanceRestDatasource>(
  (ref) => BinanceRestDatasource(ref.watch(marketDioProvider)),
);

final proxyMarketDatasourceProvider = Provider<ProxyMarketDatasource>(
  (ref) => ProxyMarketDatasource(
    ref.watch(marketDioProvider),
    supabaseClient:
        AppBootstrap.isSupabaseReady ? Supabase.instance.client : null,
  ),
);

final binanceWsServiceProvider = Provider<BinanceWsService>((ref) {
  final ws = BinanceWsService();
  ref.onDispose(ws.dispose);
  return ws;
});

final marketDataRepositoryProvider = Provider<MarketDataRepository>(
  (ref) => MarketDataRepositoryImpl(
    binanceRest: ref.watch(binanceRestDatasourceProvider),
    binanceWs: ref.watch(binanceWsServiceProvider),
    proxyDatasource: ref.watch(proxyMarketDatasourceProvider),
    candleCache: ref.watch(hiveCandleCacheProvider),
  ),
);

/// Public contract (API_CONTRACTS.md §5): Single ref-counted LivePriceHub.
final livePriceHubProvider = Provider<LivePriceHub>((ref) {
  final hub = LivePriceHubImpl(
    wsService: ref.watch(binanceWsServiceProvider),
    proxyDatasource: ref.watch(proxyMarketDatasourceProvider),
  );
  ref.onDispose(hub.dispose);
  return hub;
});

/// Acquires a lease on [livePriceHubProvider] and releases it on dispose.
Stream<Map<String, TickerTick>> acquireLivePricesStream(
  Ref ref,
  LivePriceRequest request,
) {
  final hub = ref.watch(livePriceHubProvider);
  final lease = hub.acquire(request.consumerId, request.symbols);
  ref.onDispose(lease.release);
  return hub.watchPrices();
}

/// Public contract (API_CONTRACTS.md §5): Acquires a lease on build and
/// releases it automatically in `ref.onDispose` (autoDispose prevents leaks).
final livePricesProvider = StreamProvider.autoDispose
    .family<Map<String, TickerTick>, LivePriceRequest>(
  acquireLivePricesStream,
);
