import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swm_chart/swm_chart.dart' show SwmChart;
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/chart/presentation/controllers/timeframe_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/chart/presentation/screens/chart_screen.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';
import 'package:xparks/features/market_data/domain/repositories/live_price_hub.dart';
import 'package:xparks/features/market_data/domain/repositories/market_data_repository.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

class _MockMarketRepo extends Mock implements MarketDataRepository {}
class _MockWorkspaceRepo extends Mock implements WorkspaceRepository {}
class _MockLiveHub extends Mock implements LivePriceHub {}
class _MockLease extends Mock implements LivePriceLease {}

void main() {
  late _MockMarketRepo mockMarket;
  late _MockWorkspaceRepo mockWsRepo;
  late _MockLiveHub mockHub;
  late _MockLease mockLease;

  final sampleCandles = [
    for (var i = 0; i < 30; i++)
      Candle(
        timeSec: 1700000000 + i * 3600,
        open: 90000 + i * 100.0,
        high: 90200 + i * 100.0,
        low: 89900 + i * 100.0,
        close: 90100 + i * 100.0,
        volume: 500 + i * 10.0,
      ),
  ];

  final sampleWorkspace = ChartWorkspace(
    symbol: 'BTCUSDT',
    assetClass: AssetClass.crypto,
    timeframe: Timeframe.h1,
    chartType: ChartSeriesType.candlestick,
    drawings: const [],
    indicators: const [
      IndicatorConfig(
        id: 'ema_20',
        type: IndicatorType.ema,
        period: 20,
        colorHex: '#FF9800',
        visible: true,
      ),
      IndicatorConfig(
        id: 'vol_1',
        type: IndicatorType.volume,
        period: 1,
        colorHex: '#26A69A',
        visible: true,
      ),
    ],
    payloadHash: 'hash',
    updatedAt: DateTime.utc(2026, 11, 29),
  );

  setUpAll(() {
    registerFallbackValue(
      const MarketSymbol(
        symbol: 'BTCUSDT',
        displayName: 'BTC / USDT',
        assetClass: AssetClass.crypto,
        exchange: 'BINANCE',
      ),
    );
    registerFallbackValue(Timeframe.h1);
    registerFallbackValue(sampleWorkspace);
  });

  setUp(() {
    mockMarket = _MockMarketRepo();
    mockWsRepo = _MockWorkspaceRepo();
    mockHub = _MockLiveHub();
    mockLease = _MockLease();

    when(
      () => mockMarket.getHistoricalCandles(
        symbol: any(named: 'symbol'),
        timeframe: any(named: 'timeframe'),
        limit: any(named: 'limit'),
        forceRefresh: any(named: 'forceRefresh'),
      ),
    ).thenAnswer((_) async => sampleCandles);

    when(
      () => mockMarket.watchKlineStream(
        symbol: any(named: 'symbol'),
        timeframe: any(named: 'timeframe'),
      ),
    ).thenAnswer((_) => const Stream.empty());

    when(() => mockWsRepo.loadWorkspace(any()))
        .thenAnswer((_) async => sampleWorkspace);
    when(() => mockWsRepo.saveLocalImmediate(any())).thenAnswer((_) async {});
    when(() => mockWsRepo.syncToCloudIfChanged(any()))
        .thenAnswer((inv) async => inv.positionalArguments.first as ChartWorkspace);

    when(() => mockHub.acquire(any(), any())).thenReturn(mockLease);
    when(() => mockHub.watchPrices()).thenAnswer(
      (_) => Stream.value({
        'BTCUSDT': const TickerTick(
          symbol: 'BTCUSDT',
          price: 93000.0,
          changePercent24h: 2.5,
          high24h: 93500,
          low24h: 89500,
          timestampSec: 1700100000,
        ),
      }),
    );
    when(() => mockHub.onBackgrounded()).thenReturn(null);
    when(() => mockHub.onResumed()).thenReturn(null);
    when(() => mockLease.release()).thenReturn(null);
  });

  Widget buildHarness(Size size) {
    return ProviderScope(
      overrides: [
        isGuestProvider.overrideWithValue(true),
        workspaceSaveDebounceDurationProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
        marketDataRepositoryProvider.overrideWithValue(mockMarket),
        workspaceRepositoryProvider.overrideWithValue(mockWsRepo),
        livePriceHubProvider.overrideWithValue(mockHub),
        livePricesProvider.overrideWith((ref, LivePriceRequest req) {
          return Stream.value({
            'BTCUSDT': const TickerTick(
              symbol: 'BTCUSDT',
              price: 93000.0,
              changePercent24h: 2.5,
              high24h: 93500,
              low24h: 89500,
              timestampSec: 1700100000,
            ),
          });
        }),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: const ChartScreen(),
        ),
      ),
    );
  }

  testWidgets('renders Desktop 3-pane layout, live price, OHLCV and timeframe switch', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildHarness(const Size(1280, 800)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chart-desktop-layout')), findsOneWidget);
    expect(find.byKey(const Key('header-symbol')), findsOneWidget);
    expect(find.byKey(const Key('header-live-price')), findsOneWidget);
    expect(find.byKey(const Key('ohlcv-readout')), findsOneWidget);
    expect(find.byKey(const Key('sync-status-badge')), findsOneWidget);
    expect(find.byType(SwmChart), findsOneWidget);

    // Fling chart to verify kinetic scroll & initialize SwmChart 0.20.0 ticker safely
    await tester.fling(find.byType(SwmChart), const Offset(80, 0), 500);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tf-4H')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChartScreen)),
    );
    expect(container.read(activeTimeframeProvider), Timeframe.h4);
  });

  testWidgets('renders Mobile layout with bottom NavigationBar tabs', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildHarness(const Size(390, 844)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chart-mobile-layout')), findsOneWidget);
    expect(find.byKey(const Key('mobile-nav-bar')), findsOneWidget);
    expect(find.byType(SwmChart), findsOneWidget);

    await tester.fling(find.byType(SwmChart), const Offset(80, 0), 500);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Watchlist'));
    await tester.pumpAndSettle();
    expect(find.text('Watchlist'), findsWidgets);
  });
}
