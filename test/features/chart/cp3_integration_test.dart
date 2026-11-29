import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swm_chart/swm_chart.dart' show SwmChart;
import 'package:xparks/app.dart';
import 'package:xparks/core/router/app_router.dart';
import 'package:xparks/features/alerts/domain/repositories/alert_repository.dart';
import 'package:xparks/features/alerts/presentation/providers/alert_providers.dart';
import 'package:xparks/features/alerts/presentation/widgets/alerts_panel.dart';
import 'package:xparks/features/auth/domain/entities/auth_user.dart';
import 'package:xparks/features/auth/domain/repositories/auth_repository.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/chart/presentation/screens/chart_screen.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_tool_provider.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_toolbar.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';
import 'package:xparks/features/market_data/domain/repositories/live_price_hub.dart';
import 'package:xparks/features/market_data/domain/repositories/market_data_repository.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';
import 'package:xparks/features/paper_trading/domain/repositories/paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/presentation/providers/paper_trading_providers.dart';
import 'package:xparks/features/paper_trading/presentation/widgets/paper_trading_panel.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';
import 'package:xparks/features/watchlist/presentation/providers/watchlist_providers.dart';
import 'package:xparks/features/watchlist/presentation/widgets/watchlist_panel.dart';

class _MockMarketRepo extends Mock implements MarketDataRepository {}

class _MockWsRepo extends Mock implements WorkspaceRepository {}

class _MockLiveHub extends Mock implements LivePriceHub {}

class _MockLease extends Mock implements LivePriceLease {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockWatchlistRepo extends Mock implements WatchlistRepository {}

class _MockPaperRepo extends Mock implements PaperTradingRepository {}

class _MockAlertRepo extends Mock implements AlertRepository {}

void main() {
  const btc = MarketSymbol(
    symbol: 'BTCUSDT',
    displayName: 'BTC / USDT',
    assetClass: AssetClass.crypto,
    exchange: 'BINANCE',
  );
  const eth = MarketSymbol(
    symbol: 'ETHUSDT',
    displayName: 'ETH / USDT',
    assetClass: AssetClass.crypto,
    exchange: 'BINANCE',
  );

  final sampleCandles = [
    for (var i = 0; i < 30; i++)
      Candle(
        timeSec: 1700000000 + i * 3600,
        open: 90000 + i * 50.0,
        high: 90100 + i * 50.0,
        low: 89900 + i * 50.0,
        close: 90050 + i * 50.0,
        volume: 300 + i * 5.0,
      ),
  ];

  ChartWorkspace workspaceFor(MarketSymbol s) => ChartWorkspace(
        symbol: s.symbol,
        assetClass: s.assetClass,
        timeframe: Timeframe.h1,
        chartType: ChartSeriesType.candlestick,
        drawings: const [],
        indicators: const [],
        payloadHash: 'h_${s.symbol}',
        updatedAt: DateTime.utc(2026, 11, 29),
      );

  const ticks = {
    'BTCUSDT': TickerTick(
      symbol: 'BTCUSDT',
      price: 91500.0,
      changePercent24h: 1.8,
      high24h: 92000,
      low24h: 89000,
      timestampSec: 1700100000,
    ),
    'ETHUSDT': TickerTick(
      symbol: 'ETHUSDT',
      price: 3420.0,
      changePercent24h: -0.4,
      high24h: 3500,
      low24h: 3380,
      timestampSec: 1700100000,
    ),
  };

  setUpAll(() {
    registerFallbackValue(btc);
    registerFallbackValue(Timeframe.h1);
    registerFallbackValue(workspaceFor(btc));
  });

  Widget buildApp(Size size) {
    final mockMarket = _MockMarketRepo();
    final mockWsRepo = _MockWsRepo();
    final mockHub = _MockLiveHub();
    final mockLease = _MockLease();
    final mockAuth = _MockAuthRepo();
    final mockWatchlist = _MockWatchlistRepo();
    final mockPaper = _MockPaperRepo();
    final mockAlert = _MockAlertRepo();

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
    ).thenAnswer((_) => const Stream<Candle>.empty());
    when(
      () => mockWsRepo.loadWorkspace(any()),
    ).thenAnswer((inv) async => workspaceFor(inv.positionalArguments[0] as MarketSymbol));
    when(() => mockWsRepo.saveLocalImmediate(any())).thenAnswer((_) async {});
    when(() => mockWsRepo.syncToCloudIfChanged(any()))
        .thenAnswer((inv) async => inv.positionalArguments[0] as ChartWorkspace);

    when(() => mockHub.acquire(any(), any())).thenReturn(mockLease);
    when(() => mockLease.release()).thenReturn(null);
    when(() => mockHub.watchPrices()).thenAnswer((_) => Stream.value(ticks));
    when(() => mockHub.onBackgrounded()).thenReturn(null);
    when(() => mockHub.onResumed()).thenReturn(null);

    when(() => mockAuth.watchAuthState())
        .thenAnswer((_) => Stream.value(AuthUser.guest));
    when(() => mockWatchlist.getWatchlist()).thenAnswer(
      (_) async => const [
        WatchlistItem(symbol: btc, sortOrder: 0),
        WatchlistItem(symbol: eth, sortOrder: 1),
      ],
    );
    when(() => mockPaper.getPortfolio()).thenAnswer(
      (_) async => VirtualPortfolio(
        cashBalance: 10000,
        updatedAt: DateTime.utc(2026, 11, 29),
      ),
    );
    when(() => mockPaper.getPositions()).thenAnswer((_) async => const []);
    when(() => mockPaper.getOrderHistory(limit: any(named: 'limit')))
        .thenAnswer((_) async => const <PaperOrder>[]);
    when(() => mockAlert.getAlerts(activeOnly: any(named: 'activeOnly')))
        .thenAnswer((_) async => const []);

    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(mockAuth),
        authStateProvider.overrideWith((_) => Stream.value(AuthUser.guest)),
        isGuestProvider.overrideWithValue(true),
        marketDataRepositoryProvider.overrideWithValue(mockMarket),
        workspaceRepositoryProvider.overrideWithValue(mockWsRepo),
        migrationWorkspaceRepositoryProvider.overrideWith(
          (ref) => ref.watch(workspaceRepositoryProvider),
        ),
        livePriceHubProvider.overrideWithValue(mockHub),
        livePricesProvider.overrideWith(
          (_, LivePriceRequest _) => Stream.value(ticks),
        ),
        watchlistLivePricesProvider.overrideWith(acquireLivePricesStream),
        watchlistRepositoryProvider.overrideWithValue(mockWatchlist),
        paperTradingRepositoryProvider.overrideWithValue(mockPaper),
        alertRepositoryProvider.overrideWithValue(mockAlert),
        workspaceSaveDebounceDurationProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: XparksApp(router: createAppRouter()),
      ),
    );
  }

  testWidgets('CP-3 Desktop integration wires toolbar, watchlist, alerts, paper drawer and symbol switch', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildApp(const Size(1280, 800)));
    await tester.pumpAndSettle();

    expect(find.byType(DrawingToolbar), findsOneWidget);
    expect(find.byType(WatchlistPanel), findsOneWidget);
    expect(find.byKey(const Key('header-signin')), findsOneWidget);
    expect(find.byType(SwmChart), findsOneWidget);

    await tester.fling(find.byType(SwmChart), const Offset(80, 0), 500);
    await tester.pumpAndSettle();

    // Arm Horizontal Line tool from DrawingToolbar
    await tester.tap(find.byKey(const Key('tool-hl')));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChartScreen)),
    );
    expect(container.read(activeDrawingToolProvider), DrawingToolType.horizontalLine);

    // Toggle Paper Trading bottom drawer
    await tester.tap(find.byTooltip('Paper Trading Drawer'));
    await tester.pumpAndSettle();
    expect(find.byType(PaperTradingPanel), findsOneWidget);
    expect(find.byKey(const Key('paper-cash')), findsOneWidget);

    // Switch right side pane to Alerts
    await tester.tap(find.text('Alerts').first);
    await tester.pumpAndSettle();
    expect(find.byType(AlertsPanel), findsOneWidget);
    expect(find.byKey(const Key('alerts-count')), findsOneWidget);

    // Switch back to Watchlist & select ETHUSDT
    await tester.tap(find.text('Watchlist').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ETHUSDT'));
    await tester.pumpAndSettle();
    expect(container.read(activeSymbolProvider), eth);
  });

  testWidgets('CP-3 Mobile integration renders bottom tabs and switches to Chart on watchlist tap', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildApp(const Size(390, 844)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chart-mobile-layout')), findsOneWidget);
    expect(find.byKey(const Key('mobile-nav-bar')), findsOneWidget);

    await tester.fling(find.byType(SwmChart), const Offset(80, 0), 500);
    await tester.pumpAndSettle();

    // Open Chart Tools sheet on mobile and arm Horizontal Line tool
    await tester.tap(find.byKey(const Key('mobile-tools-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Chart Tools'), findsOneWidget);
    expect(find.byType(DrawingToolbar), findsOneWidget);
    await tester.tap(find.byKey(const Key('tool-hl')));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChartScreen)),
    );
    expect(container.read(activeDrawingToolProvider), DrawingToolType.horizontalLine);

    // Dismiss sheet before opening Watchlist tab
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Open Watchlist tab and pick ETHUSDT -> should switch active symbol and return to Chart tab
    await tester.tap(find.text('Watchlist').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ETHUSDT'));
    await tester.pumpAndSettle();

    expect(container.read(activeSymbolProvider), eth);
    expect(find.byKey(const Key('header-symbol')), findsOneWidget);
  });

  testWidgets('CP-3 Tablet integration renders endDrawer with Watchlist, Trade and Alerts tabs (R4)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildApp(const Size(900, 768)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chart-tablet-layout')), findsOneWidget);
    expect(find.byType(DrawingToolbar), findsOneWidget);
    expect(find.byType(SwmChart), findsOneWidget);

    await tester.fling(find.byType(SwmChart), const Offset(80, 0), 500);
    await tester.pumpAndSettle();

    // Open tablet endDrawer -> Watchlist default
    await tester.tap(find.byKey(const Key('tablet-drawer-btn')));
    await tester.pumpAndSettle();
    expect(find.byType(WatchlistPanel), findsOneWidget);

    // Switch to Trade tab (R4) -> PaperTradingPanel rendered
    await tester.tap(find.byKey(const Key('sidepane-tab-trade')));
    await tester.pumpAndSettle();
    expect(find.byType(PaperTradingPanel), findsOneWidget);
    expect(find.byKey(const Key('paper-cash')), findsOneWidget);

    // Switch to Alerts tab -> AlertsPanel rendered
    await tester.tap(find.byKey(const Key('sidepane-tab-alerts')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertsPanel), findsOneWidget);
    expect(find.byKey(const Key('alerts-count')), findsOneWidget);
  });
}
