import '../../../market_data/domain/entities/market_symbol.dart';
import '../entities/watchlist_item.dart';

abstract interface class WatchlistRepository {
  Future<List<WatchlistItem>> getWatchlist();

  /// Throws [QuotaExceededFailure] if count >= 30.
  Future<void> addSymbol(MarketSymbol symbol);
  Future<void> removeSymbol(String symbolCode);
  Future<void> reorder(List<String> orderedSymbols);

  /// Calls `merge_guest_watchlist` RPC. Returns dropped symbols.
  Future<List<String>> migrateGuestToCloud();
}
