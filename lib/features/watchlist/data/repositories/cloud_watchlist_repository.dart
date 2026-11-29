import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_local_data_source.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_remote_data_source.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

/// Signed-in watchlist: Supabase is the source of truth, Hive `user_watchlist`
/// is a cache. Mutations send only the delta (1 insert / 1 delete / changed
/// sort orders) and update the cache after the server accepts them.
class CloudWatchlistRepository implements WatchlistRepository {
  CloudWatchlistRepository({
    required WatchlistRemoteDataSource remote,
    required WatchlistLocalDataSource cache,
    required WatchlistLocalDataSource guest,
  })  : _remote = remote,
        _cache = cache,
        _guest = guest;

  final WatchlistRemoteDataSource _remote;
  final WatchlistLocalDataSource _cache;
  final WatchlistLocalDataSource _guest;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  /// Falls back to the Hive cache when the fetch fails for transport reasons.
  /// Offline Supabase errors (SocketException / ClientException) currently map
  /// to UnknownFailure, so only auth/validation failures skip the cache.
  @override
  Future<List<WatchlistItem>> getWatchlist() async {
    try {
      final items = WatchlistOps.normalize(await _guard(_remote.fetchAll));
      await _cache.write(items);
      return items;
    } on Failure catch (failure) {
      if (failure is AuthFailure || failure is ValidationFailure) rethrow;
      final cached = _cache.read();
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  @override
  Future<void> addSymbol(MarketSymbol symbol) async {
    final current = _cache.read();
    // Local pre-check saves a round-trip; the DB trigger is still the authority.
    final next = WatchlistOps.append(current, symbol);
    if (identical(next, current)) return;
    await _guard(() => _remote.insert(next.last));
    await _cache.write(next);
  }

  @override
  Future<void> removeSymbol(String symbolCode) async {
    await _guard(() => _remote.delete(symbolCode));
    await _cache.write(WatchlistOps.remove(_cache.read(), symbolCode));
  }

  @override
  Future<void> reorder(List<String> orderedSymbols) async {
    final before = _cache.read();
    final after = WatchlistOps.reorder(before, orderedSymbols);
    final changed = WatchlistOps.changedOrder(before, after);
    if (changed.isEmpty) return;
    await _guard(() => _remote.updateSortOrders(changed));
    await _cache.write(after);
  }

  /// Calls `merge_guest_watchlist` once, then empties `guest_watchlist` so a
  /// repeated call is a no-op. Returns the symbols the server truncated.
  @override
  Future<List<String>> migrateGuestToCloud() async {
    final guestItems = _guest.read();
    if (guestItems.isEmpty) return const [];
    final dropped = await _guard(() => _remote.mergeGuest(guestItems));
    await _guest.clear();
    try {
      await getWatchlist();
    } on Failure {
      // Merge already succeeded; the cache refreshes on the next load.
    }
    return dropped;
  }
}
