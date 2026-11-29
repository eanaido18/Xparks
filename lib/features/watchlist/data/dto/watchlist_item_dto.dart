import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';

/// JSON mapping for [WatchlistItem]: compact keys for Hive, snake_case
/// columns for the Supabase `watchlists` table / `merge_guest_watchlist` RPC.
abstract final class WatchlistItemDto {
  static AssetClass parseAssetClass(Object? value) => AssetClass.values.firstWhere(
        (a) => a.name == value,
        orElse: () => throw FormatException('Unknown asset class: $value'),
      );

  static Map<String, dynamic> toLocal(WatchlistItem item) => {
        's': item.symbol.symbol,
        'n': item.symbol.displayName,
        'a': item.symbol.assetClass.name,
        'e': item.symbol.exchange,
        'o': item.sortOrder,
      };

  static WatchlistItem fromLocal(Map<String, dynamic> json) => WatchlistItem(
        symbol: MarketSymbol(
          symbol: json['s'] as String,
          displayName: json['n'] as String? ?? json['s'] as String,
          assetClass: parseAssetClass(json['a']),
          exchange: json['e'] as String? ?? '',
        ),
        sortOrder: (json['o'] as num?)?.toInt() ?? 0,
      );

  static Map<String, dynamic> toRow(WatchlistItem item) => {
        'symbol': item.symbol.symbol,
        'display_name': item.symbol.displayName,
        'asset_class': item.symbol.assetClass.name,
        'exchange': item.symbol.exchange,
        'sort_order': item.sortOrder,
      };

  static WatchlistItem fromRow(Map<String, dynamic> row) => WatchlistItem(
        symbol: MarketSymbol(
          symbol: row['symbol'] as String,
          displayName: row['display_name'] as String? ?? row['symbol'] as String,
          assetClass: parseAssetClass(row['asset_class']),
          exchange: row['exchange'] as String? ?? '',
        ),
        sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
      );
}
