import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/timeframe_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

/// Top chart bar with Symbol, Live Price, Timeframes, Chart Type, OHLCV readout,
/// and Guest/Sync status badge.
class OhlcvHeaderBar extends ConsumerWidget {
  const OhlcvHeaderBar({
    super.key,
    required this.hoveredCandle,
    required this.latestCandle,
    this.workspace,
    this.trailingActions,
  });

  final Candle? hoveredCandle;
  final Candle? latestCandle;
  final ChartWorkspace? workspace;
  final List<Widget>? trailingActions;

  String _fmtPrice(double v, AssetClass ac) {
    final digits = ac == AssetClass.forex ? 5 : (v.abs() < 1 ? 6 : 2);
    return NumberFormat.decimalPatternDigits(decimalDigits: digits).format(v);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbol = ref.watch(activeSymbolProvider);
    final timeframe = ref.watch(activeTimeframeProvider);
    final isGuest = ref.watch(isGuestProvider);
    final prices = ref
            .watch(livePricesProvider(LivePriceRequest('chart_header', {symbol})))
            .value ??
        const {};
    final tick = prices[symbol.symbol];
    final activeCandle = hoveredCandle ?? latestCandle;
    final chartType = workspace?.chartType ?? ChartSeriesType.candlestick;
    final isDirty = workspace?.isDirty ?? false;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    symbol.symbol,
                    key: const Key('header-symbol'),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    symbol.exchange,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              if (tick != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _fmtPrice(tick.price, symbol.assetClass),
                      key: const Key('header-live-price'),
                      style: TextStyle(
                        color: tick.changePercent24h >= 0
                            ? AppColors.bullish
                            : AppColors.bearish,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${tick.changePercent24h >= 0 ? '+' : ''}${tick.changePercent24h.toStringAsFixed(2)}%',
                      style: TextStyle(
                        color: tick.changePercent24h >= 0
                            ? AppColors.bullish
                            : AppColors.bearish,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              // Timeframe chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final tf in Timeframe.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: ChoiceChip(
                          key: Key('tf-${tf.label}'),
                          label: Text(tf.label),
                          selected: tf == timeframe,
                          visualDensity: VisualDensity.compact,
                          labelStyle: TextStyle(
                            fontSize: 11,
                            color: tf == timeframe
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                          ),
                          selectedColor: AppColors.accent.withValues(alpha: 0.25),
                          backgroundColor: AppColors.background,
                          side: BorderSide(
                            color: tf == timeframe
                                ? AppColors.accent
                                : AppColors.divider,
                          ),
                          onSelected: (_) {
                            ref
                                .read(activeTimeframeProvider.notifier)
                                .select(tf);
                            ref
                                .read(activeWorkspaceProvider.notifier)
                                .setTimeframe(tf);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              // Chart Type toggle
              SegmentedButton<ChartSeriesType>(
                segments: const [
                  ButtonSegment(
                    value: ChartSeriesType.candlestick,
                    icon: Icon(Icons.candlestick_chart, size: 16),
                    tooltip: 'Candlestick',
                  ),
                  ButtonSegment(
                    value: ChartSeriesType.line,
                    icon: Icon(Icons.show_chart, size: 16),
                    tooltip: 'Line',
                  ),
                  ButtonSegment(
                    value: ChartSeriesType.area,
                    icon: Icon(Icons.area_chart, size: 16),
                    tooltip: 'Area',
                  ),
                ],
                selected: {chartType},
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onSelectionChanged: (set) {
                  if (set.isNotEmpty) {
                    ref
                        .read(activeWorkspaceProvider.notifier)
                        .setChartType(set.first);
                  }
                },
              ),
              // Sync badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Text(
                  isGuest
                      ? 'Guest (Local)'
                      : (isDirty ? 'Saving...' : 'Synced'),
                  key: const Key('sync-status-badge'),
                  style: TextStyle(
                    fontSize: 11,
                    color: isGuest
                        ? AppColors.textMuted
                        : (isDirty ? AppColors.warning : AppColors.bullish),
                  ),
                ),
              ),
              ...?trailingActions,
            ],
          ),
          if (activeCandle != null) ...[
            const SizedBox(height: 4),
            Text(
              'O ${_fmtPrice(activeCandle.open, symbol.assetClass)}  '
              'H ${_fmtPrice(activeCandle.high, symbol.assetClass)}  '
              'L ${_fmtPrice(activeCandle.low, symbol.assetClass)}  '
              'C ${_fmtPrice(activeCandle.close, symbol.assetClass)}  '
              'V ${NumberFormat.compact().format(activeCandle.volume)}',
              key: const Key('ohlcv-readout'),
              style: TextStyle(
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: activeCandle.close >= activeCandle.open
                    ? AppColors.bullish
                    : AppColors.bearish,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
