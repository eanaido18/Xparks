import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_local_data_source.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

/// Guest Mode watchlist: Hive `guest_watchlist` only, zero network.
class GuestWatchlistRepository implements WatchlistRepository {
  GuestWatchlistRepository(this._local);

  final WatchlistLocalDataSource _local;

  @override
  Future<List<WatchlistItem>> getWatchlist() async => _local.read();

  @override
  Future<void> addSymbol(MarketSymbol symbol) async {
    final current = _local.read();
    final next = WatchlistOps.append(current, symbol);
    if (!identical(next, current)) await _local.write(next);
  }

  @override
  Future<void> removeSymbol(String symbolCode) =>
      _local.write(WatchlistOps.remove(_local.read(), symbolCode));

  @override
  Future<void> reorder(List<String> orderedSymbols) =>
      _local.write(WatchlistOps.reorder(_local.read(), orderedSymbols));

  @override
  Future<List<String>> migrateGuestToCloud() =>
      Future.error(const AuthFailure('Sign in to sync your watchlist'));
}
