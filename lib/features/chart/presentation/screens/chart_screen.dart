import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/utils/responsive_layout.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/chart_candles_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/chart/presentation/widgets/ohlcv_header_bar.dart';
import 'package:xparks/features/chart/presentation/widgets/swm_chart_canvas.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

/// Responsive TradingView-style screen:
/// - Desktop/Web (>=1024px): 3-pane (Left Drawing Toolbar | Center Chart + Trade Drawer | Right Watchlist/Alerts)
/// - Tablet (768..1023px): Chart + right drawer
/// - Mobile/Android (<768px): Full-bleed chart + Bottom NavigationBar
class ChartScreen extends ConsumerStatefulWidget {
  const ChartScreen({
    super.key,
    this.activeTool = DrawingToolType.none,
    this.onDrawingCreated,
    this.leftToolbar,
    this.rightWatchlistPanel,
    this.alertsPanel,
    this.bottomTradePanel,
    this.headerActions,
  });

  final DrawingToolType activeTool;
  final VoidCallback? onDrawingCreated;
  final Widget? leftToolbar;
  final Widget? rightWatchlistPanel;
  final Widget? alertsPanel;
  final Widget? bottomTradePanel;
  final List<Widget>? headerActions;

  @override
  ConsumerState<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends ConsumerState<ChartScreen> {
  late final AppLifecycleListener _lifecycleListener;
  Candle? _hoveredCandle;
  int _mobileTab = 0;
  int _rightTab = 0;
  bool _showBottomDrawer = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onPause: _onBackground,
      onHide: _onBackground,
      onResume: _onResume,
    );
  }

  void _onBackground() {
    ref.read(livePriceHubProvider).onBackgrounded();
    ref.read(activeWorkspaceProvider.notifier).flushPendingSync();
  }

  void _onResume() {
    ref.read(livePriceHubProvider).onResumed();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<MarketSymbol>(activeSymbolProvider, (prev, next) {
      if (prev != next && _mobileTab == 1) {
        setState(() => _mobileTab = 0);
      }
    });

    final screenClass = ResponsiveLayout.of(context);
    final candlesAsync = ref.watch(chartCandlesProvider);
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    final workspace = workspaceAsync.value;
    final candles = candlesAsync.value ?? const <Candle>[];

    final chartArea = _buildChartArea(
      candlesAsync: candlesAsync,
      candles: candles,
      workspace: workspace,
    );

    if (screenClass == ScreenClass.desktop) {
      return Scaffold(
        key: const Key('chart-desktop-layout'),
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: widget.leftToolbar ?? const _DefaultLeftToolbar(),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    OhlcvHeaderBar(
                      hoveredCandle: _hoveredCandle,
                      latestCandle: candles.isEmpty ? null : candles.last,
                      workspace: workspace,
                      trailingActions: [
                        ...?widget.headerActions,
                        IconButton(
                          tooltip: 'Paper Trading Drawer',
                          icon: Icon(
                            _showBottomDrawer
                                ? Icons.keyboard_arrow_down
                                : Icons.candlestick_chart_outlined,
                            size: 18,
                          ),
                          onPressed: () => setState(
                            () => _showBottomDrawer = !_showBottomDrawer,
                          ),
                        ),
                      ],
                    ),
                    Expanded(child: chartArea),
                    if (_showBottomDrawer)
                      SizedBox(
                        height: 220,
                        child: Container(
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            border: Border(
                              top: BorderSide(color: AppColors.divider),
                            ),
                          ),
                          child: widget.bottomTradePanel ??
                              const _PanelPlaceholder(
                                label: r'Paper Trading ($10,000 Virtual)',
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              SizedBox(
                width: 300,
                child: _RightSidePane(
                  selectedIndex: _rightTab,
                  onSelectTab: (i) => setState(() => _rightTab = i),
                  watchlistPanel: widget.rightWatchlistPanel ??
                      const _PanelPlaceholder(label: 'Watchlist'),
                  alertsPanel: widget.alertsPanel ??
                      const _PanelPlaceholder(label: 'Price Alerts'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (screenClass == ScreenClass.tablet) {
      return Scaffold(
        key: const Key('chart-tablet-layout'),
        backgroundColor: AppColors.background,
        endDrawer: Drawer(
          width: _rightTab == 1 ? 600 : 320,
          backgroundColor: AppColors.surface,
          child: SafeArea(
            child: _RightSidePane(
              selectedIndex: _rightTab,
              onSelectTab: (i) => setState(() => _rightTab = i),
              watchlistPanel: widget.rightWatchlistPanel ??
                  const _PanelPlaceholder(label: 'Watchlist'),
              tradePanel: widget.bottomTradePanel ??
                  const _PanelPlaceholder(
                    label: r'Paper Trading ($10,000 Virtual)',
                  ),
              alertsPanel: widget.alertsPanel ??
                  const _PanelPlaceholder(label: 'Price Alerts'),
            ),
          ),
        ),
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: widget.leftToolbar ?? const _DefaultLeftToolbar(),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    Builder(
                      builder: (ctx) => OhlcvHeaderBar(
                        hoveredCandle: _hoveredCandle,
                        latestCandle: candles.isEmpty ? null : candles.last,
                        workspace: workspace,
                        trailingActions: [
                          ...?widget.headerActions,
                          IconButton(
                            key: const Key('tablet-drawer-btn'),
                            tooltip: 'Open Watchlist, Trade & Alerts',
                            icon: const Icon(Icons.menu_open),
                            onPressed: () => Scaffold.of(ctx).openEndDrawer(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: chartArea),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Mobile (< 768px)
    return Scaffold(
      key: const Key('chart-mobile-layout'),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: IndexedStack(
          index: _mobileTab,
          children: [
            Column(
              children: [
                OhlcvHeaderBar(
                  hoveredCandle: _hoveredCandle,
                  latestCandle: candles.isEmpty ? null : candles.last,
                  workspace: workspace,
                  trailingActions: [
                    IconButton(
                      key: const Key('mobile-tools-btn'),
                      tooltip: 'Chart Tools',
                      icon: const Icon(Icons.design_services_outlined, size: 18),
                      onPressed: () => _openMobileToolsSheet(context),
                    ),
                    ...?widget.headerActions,
                  ],
                ),
                Expanded(child: chartArea),
              ],
            ),
            widget.rightWatchlistPanel ??
                const _PanelPlaceholder(label: 'Watchlist'),
            widget.bottomTradePanel ??
                const _PanelPlaceholder(label: r'Paper Trading ($10,000 Virtual)'),
            widget.alertsPanel ??
                const _PanelPlaceholder(label: 'Price Alerts'),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('mobile-nav-bar'),
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.accent.withValues(alpha: 0.25),
        selectedIndex: _mobileTab,
        onDestinationSelected: (i) => setState(() => _mobileTab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.candlestick_chart_outlined),
            selectedIcon: Icon(Icons.candlestick_chart),
            label: 'Chart',
          ),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon: Icon(Icons.list_alt),
            label: 'Watchlist',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Trade',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_none),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
        ],
      ),
    );
  }

  Widget _buildChartArea({
    required AsyncValue<List<Candle>> candlesAsync,
    required List<Candle> candles,
    required ChartWorkspace? workspace,
  }) {
    if (candlesAsync.isLoading && candles.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (candlesAsync.hasError && candles.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Failed to load market data: ${candlesAsync.error}',
              style: const TextStyle(color: AppColors.textMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () =>
                  ref.read(chartCandlesProvider.notifier).refresh(),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return SwmChartCanvas(
      candles: candles,
      chartType: workspace?.chartType ?? ChartSeriesType.candlestick,
      indicators: workspace?.indicators ?? const [],
      drawings: workspace?.drawings ?? const [],
      activeTool: widget.activeTool,
      onDrawingCreated: (d) {
        ref.read(activeWorkspaceProvider.notifier).addDrawing(d);
        widget.onDrawingCreated?.call();
      },
      onDrawingChanged: (d) =>
          ref.read(activeWorkspaceProvider.notifier).updateDrawing(d),
      onCrosshairCandleChanged: (c) {
        if (mounted && c != _hoveredCandle) {
          setState(() => _hoveredCandle = c);
        }
      },
    );
  }
  void _openMobileToolsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Chart Tools',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: 64,
                child: widget.leftToolbar ?? const _DefaultLeftToolbar(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RightSidePane extends StatelessWidget {
  const _RightSidePane({
    required this.selectedIndex,
    required this.onSelectTab,
    required this.watchlistPanel,
    required this.alertsPanel,
    this.tradePanel,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final Widget watchlistPanel;
  final Widget alertsPanel;
  final Widget? tradePanel;

  @override
  Widget build(BuildContext context) {
    final hasTrade = tradePanel != null;
    final maxIdx = hasTrade ? 2 : 1;
    final idx = selectedIndex.clamp(0, maxIdx);

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const Key('sidepane-tab-watchlist'),
                  onPressed: () => onSelectTab(0),
                  child: Text(
                    'Watchlist',
                    style: TextStyle(
                      color: idx == 0
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
              if (hasTrade)
                Expanded(
                  child: TextButton(
                    key: const Key('sidepane-tab-trade'),
                    onPressed: () => onSelectTab(1),
                    child: Text(
                      'Trade',
                      style: TextStyle(
                        color: idx == 1
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: TextButton(
                  key: const Key('sidepane-tab-alerts'),
                  onPressed: () => onSelectTab(hasTrade ? 2 : 1),
                  child: Text(
                    'Alerts',
                    style: TextStyle(
                      color: idx == maxIdx
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: switch (idx) {
            0 => watchlistPanel,
            1 when hasTrade => tradePanel!,
            _ => alertsPanel,
          },
        ),
      ],
    );
  }
}

class _DefaultLeftToolbar extends StatelessWidget {
  const _DefaultLeftToolbar();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      child: const Column(
        children: [
          SizedBox(height: 12),
          Icon(Icons.show_chart, color: AppColors.textMuted, size: 20),
          SizedBox(height: 16),
          Icon(Icons.horizontal_rule, color: AppColors.textMuted, size: 20),
          SizedBox(height: 16),
          Icon(Icons.stacked_line_chart, color: AppColors.textMuted, size: 20),
        ],
      ),
    );
  }
}

class _PanelPlaceholder extends StatelessWidget {
  const _PanelPlaceholder({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
    );
  }
}
