import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';

/// Pure list operations shared by the guest repo, the cloud cache and the
/// presentation controller, so all three apply identical rules.
abstract final class WatchlistOps {
  static const quotaFailure = QuotaExceededFailure(
    QuotaLimits.maxWatchlistFreeTier,
    'Watchlist limit reached (max 30 symbols on Free Tier)',
  );

  /// Stable sort by sortOrder, then re-index 0..n-1.
  static List<WatchlistItem> normalize(Iterable<WatchlistItem> items) {
    final indexed = items.toList().asMap().entries.toList()
      ..sort((a, b) {
        final byOrder = a.value.sortOrder.compareTo(b.value.sortOrder);
        return byOrder != 0 ? byOrder : a.key.compareTo(b.key);
      });
    return [
      for (var i = 0; i < indexed.length; i++)
        WatchlistItem(symbol: indexed[i].value.symbol, sortOrder: i),
    ];
  }

  static bool contains(List<WatchlistItem> items, String symbolCode) =>
      items.any((i) => i.symbol.symbol == symbolCode);

  /// Duplicate -> unchanged list. Full -> throws [QuotaExceededFailure].
  static List<WatchlistItem> append(
    List<WatchlistItem> items,
    MarketSymbol symbol,
  ) {
    if (contains(items, symbol.symbol)) return items;
    if (items.length >= QuotaLimits.maxWatchlistFreeTier) throw quotaFailure;
    return [...items, WatchlistItem(symbol: symbol, sortOrder: items.length)];
  }

  static List<WatchlistItem> remove(
    List<WatchlistItem> items,
    String symbolCode,
  ) =>
      normalize(items.where((i) => i.symbol.symbol != symbolCode));

  /// Unknown codes are ignored; items missing from [orderedSymbols] keep
  /// their relative order at the end.
  static List<WatchlistItem> reorder(
    List<WatchlistItem> items,
    List<String> orderedSymbols,
  ) {
    final byCode = {for (final i in items) i.symbol.symbol: i.symbol};
    final seen = <String>{};
    final result = <MarketSymbol>[];
    for (final code in orderedSymbols) {
      final symbol = byCode[code];
      if (symbol != null && seen.add(code)) result.add(symbol);
    }
    for (final item in normalize(items)) {
      if (seen.add(item.symbol.symbol)) result.add(item.symbol);
    }
    return [
      for (var i = 0; i < result.length; i++)
        WatchlistItem(symbol: result[i], sortOrder: i),
    ];
  }

  /// Items whose sortOrder differs between [before] and [after] (delta sync).
  static List<WatchlistItem> changedOrder(
    List<WatchlistItem> before,
    List<WatchlistItem> after,
  ) {
    final previous = {for (final i in before) i.symbol.symbol: i.sortOrder};
    return after.where((i) => previous[i.symbol.symbol] != i.sortOrder).toList();
  }
}
