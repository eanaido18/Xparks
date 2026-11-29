import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/data/datasources/proxy_market_datasource.dart';
import 'package:xparks/features/market_data/data/repositories/live_price_hub_impl.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';

class _MockBinanceWsService extends Mock implements BinanceWsService {}
class _MockProxyDatasource extends Mock implements ProxyMarketDatasource {}

void main() {
  late _MockBinanceWsService mockWs;
  late _MockProxyDatasource mockProxy;
  late StreamController<TickerTick> miniTickerCtrl;

  const btc = MarketSymbol(symbol: 'BTCUSDT', displayName: 'BTC', assetClass: AssetClass.crypto, exchange: 'BINANCE');
  const eth = MarketSymbol(symbol: 'ETHUSDT', displayName: 'ETH', assetClass: AssetClass.crypto, exchange: 'BINANCE');
  const aapl = MarketSymbol(symbol: 'AAPL', displayName: 'Apple', assetClass: AssetClass.stock, exchange: 'NASDAQ');

  setUp(() {
    mockWs = _MockBinanceWsService();
    mockProxy = _MockProxyDatasource();
    miniTickerCtrl = StreamController<TickerTick>.broadcast();

    when(() => mockWs.miniTickerStream).thenAnswer((_) => miniTickerCtrl.stream);
    when(() => mockWs.setMiniTickerSymbols(any())).thenReturn(null);
    when(() => mockWs.disconnect()).thenReturn(null);
    when(() => mockWs.reconnect()).thenReturn(null);
    when(() => mockProxy.getQuote('AAPL')).thenAnswer(
      (_) async => const TickerTick(
        symbol: 'AAPL',
        price: 235.5,
        changePercent24h: 1.2,
        high24h: 237,
        low24h: 233,
        timestampSec: 1700000000,
      ),
    );
  });

  tearDown(() async {
    await miniTickerCtrl.close();
  });

  test('computes ref-counted union across leases and scans ticks before throttling', () async {
    final hub = LivePriceHubImpl(
      wsService: mockWs,
      proxyDatasource: mockProxy,
      throttleDuration: const Duration(milliseconds: 50),
    );
    addTearDown(hub.dispose);

    final l1 = hub.acquire('watchlist', {btc});
    final l2 = hub.acquire('paper', {btc, eth});

    verify(() => mockWs.setMiniTickerSymbols({'BTCUSDT', 'ETHUSDT'})).called(1);

    final snapshots = <Map<String, TickerTick>>[];
    final sub = hub.watchPrices().listen(snapshots.add);
    addTearDown(sub.cancel);

    // Emit BTC and ETH within 2ms — scan-before-throttle keeps BOTH in merged map
    miniTickerCtrl.add(const TickerTick(
      symbol: 'BTCUSDT',
      price: 95000,
      changePercent24h: 2.0,
      high24h: 96000,
      low24h: 93000,
      timestampSec: 1700000001,
    ));
    miniTickerCtrl.add(const TickerTick(
      symbol: 'ETHUSDT',
      price: 3500,
      changePercent24h: 1.5,
      high24h: 3550,
      low24h: 3400,
      timestampSec: 1700000001,
    ));

    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(snapshots.last.keys, containsAll(['BTCUSDT', 'ETHUSDT']));
    expect(hub.latest('ETHUSDT')?.price, 3500);

    // Releasing l1 keeps BTCUSDT because l2 still holds it
    l1.release();
    verify(() => mockWs.setMiniTickerSymbols({'BTCUSDT', 'ETHUSDT'})).called(1);

    l2.release();
    verify(() => mockWs.setMiniTickerSymbols(const {})).called(1);
  });

  test('polls stocks/forex on lease and handles background grace + resume resync', () async {
    final hub = LivePriceHubImpl(
      wsService: mockWs,
      proxyDatasource: mockProxy,
      pollInterval: const Duration(milliseconds: 80),
      backgroundGraceDuration: const Duration(milliseconds: 40),
    );
    addTearDown(hub.dispose);

    var resyncCount = 0;
    final resyncSub = hub.resyncSignals.listen((_) => resyncCount++);
    addTearDown(resyncSub.cancel);

    final lease = hub.acquire('alerts', {aapl});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(hub.latest('AAPL')?.price, 235.5);

    hub.onBackgrounded();
    await Future<void>.delayed(const Duration(milliseconds: 70));
    verify(() => mockWs.disconnect()).called(1);

    hub.onResumed();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verify(() => mockWs.reconnect()).called(1);
    expect(resyncCount, 1);

    lease.release();
  });

  test('Gate 1 R1 regression: releasing old lease after re-acquire for same consumerId keeps new lease active', () {
    final hub = LivePriceHubImpl(
      wsService: mockWs,
      proxyDatasource: mockProxy,
    );
    addTearDown(hub.dispose);

    final oldLease = hub.acquire('watchlist', {btc});
    verify(() => mockWs.setMiniTickerSymbols({'BTCUSDT'})).called(1);

    // Riverpod autoDispose family acquires new lease before disposing old one
    final newLease = hub.acquire('watchlist', {btc, eth});
    verify(() => mockWs.setMiniTickerSymbols({'BTCUSDT', 'ETHUSDT'})).called(1);

    // Releasing oldLease must NOT drop the newLease's {BTCUSDT, ETHUSDT}
    oldLease.release();
    verifyNever(() => mockWs.setMiniTickerSymbols(const {}));

    newLease.release();
    verify(() => mockWs.setMiniTickerSymbols(const {})).called(1);
  });
}
