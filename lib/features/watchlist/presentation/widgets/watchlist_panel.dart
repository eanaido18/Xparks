import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/presentation/providers/watchlist_providers.dart';
import 'package:xparks/features/watchlist/presentation/widgets/add_symbol_dialog.dart';

/// Right-hand Watchlist panel (300px on web, full tab on mobile).
class WatchlistPanel extends ConsumerWidget {
  const WatchlistPanel({super.key, this.onSymbolSelected});

  /// Wired to `activeSymbolProvider` at CP-3 integration.
  final ValueChanged<WatchlistItem>? onSymbolSelected;

  static String formatPrice(TickerTick tick, AssetClass assetClass) {
    final decimals = switch (assetClass) {
      AssetClass.forex => 5,
      _ when tick.price.abs() < 1 => 6,
      _ => 2,
    };
    return NumberFormat.decimalPatternDigits(decimalDigits: decimals).format(tick.price);
  }

  static String formatChange(double percent) =>
      '${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(2)}%';

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } on Failure catch (f) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(watchlistControllerProvider);
    final items = itemsAsync.value ?? const <WatchlistItem>[];
    final controller = ref.read(watchlistControllerProvider.notifier);

    final prices = ref
            .watch(
              watchlistLivePricesProvider(
                LivePriceRequest(
                  kWatchlistPriceConsumerId,
                  {for (final i in items) i.symbol},
                ),
              ),
            )
            .value ??
        const <String, TickerTick>{};

    final isFull = items.length >= QuotaLimits.maxWatchlistFreeTier;

    return Material(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                const Text(
                  'Watchlist',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${items.length}/${QuotaLimits.maxWatchlistFreeTier}',
                  key: const Key('watchlist-count'),
                  style: TextStyle(
                    color: isFull ? AppColors.bearish : AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: const Key('watchlist-add'),
                  tooltip: isFull ? 'Watchlist is full (max 30)' : 'Add symbol',
                  icon: const Icon(Icons.add),
                  onPressed: isFull
                      ? null
                      : () => _guard(context, () async {
                            final symbol = await AddSymbolDialog.show(context);
                            if (symbol != null) await controller.add(symbol);
                          }),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch (itemsAsync) {
              AsyncError(:final error) when itemsAsync.value == null => _Message(
                  error is Failure ? error.message : 'Could not load watchlist',
                  onRetry: () => ref.invalidate(watchlistControllerProvider),
                ),
              _ when itemsAsync.isLoading && itemsAsync.value == null =>
                const Center(child: CircularProgressIndicator()),
              _ when items.isEmpty => const _Message(
                  'No symbols yet. Tap + to add one.',
                ),
              _ => ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (oldIndex, newIndex) => _guard(
                    context,
                    // ReorderableListView reports newIndex past the removed slot.
                    () => controller.move(
                      oldIndex,
                      newIndex > oldIndex ? newIndex - 1 : newIndex,
                    ),
                  ),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _WatchlistRow(
                      key: ValueKey(item.symbol.symbol),
                      index: index,
                      item: item,
                      tick: prices[item.symbol.symbol],
                      onTap: onSymbolSelected == null
                          ? null
                          : () => onSymbolSelected!(item),
                      onRemove: () => _guard(
                        context,
                        () => controller.remove(item.symbol.symbol),
                      ),
                    );
                  },
                ),
            },
          ),
        ],
      ),
    );
  }
}

class _WatchlistRow extends StatelessWidget {
  const _WatchlistRow({
    super.key,
    required this.index,
    required this.item,
    required this.tick,
    required this.onRemove,
    this.onTap,
  });

  final int index;
  final WatchlistItem item;
  final TickerTick? tick;
  final VoidCallback onRemove;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = tick;
    final changeColor = t == null
        ? AppColors.textMuted
        : (t.changePercent24h >= 0 ? AppColors.bullish : AppColors.bearish);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_indicator, size: 18, color: AppColors.textMuted),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.symbol.symbol,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    item.symbol.exchange,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Tooltip(
                  message: (t?.isStale ?? false) ? 'Delayed (cached) price' : '',
                  child: Text(
                    t == null ? '—' : WatchlistPanel.formatPrice(t, item.symbol.assetClass),
                    key: Key('price-${item.symbol.symbol}'),
                    style: TextStyle(
                      color: (t?.isStale ?? false)
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  t == null ? '' : WatchlistPanel.formatChange(t.changePercent24h),
                  key: Key('change-${item.symbol.symbol}'),
                  style: TextStyle(color: changeColor, fontSize: 12),
                ),
              ],
            ),
            IconButton(
              key: Key('remove-${item.symbol.symbol}'),
              tooltip: 'Remove ${item.symbol.symbol}',
              icon: const Icon(Icons.close, size: 16),
              color: AppColors.textMuted,
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted),
              ),
              if (onRetry != null)
                TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      );
}
