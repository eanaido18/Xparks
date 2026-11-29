import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_local_data_source.dart';
import 'package:xparks/features/watchlist/data/datasources/watchlist_remote_data_source.dart';
import 'package:xparks/features/watchlist/data/repositories/cloud_watchlist_repository.dart';
import 'package:xparks/features/watchlist/data/repositories/guest_watchlist_repository.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';
import 'package:xparks/features/watchlist/domain/repositories/watchlist_repository.dart';

const String kWatchlistPriceConsumerId = 'watchlist';

final guestWatchlistRepositoryProvider = Provider<WatchlistRepository>(
  (ref) => GuestWatchlistRepository(
    WatchlistLocalDataSource(Hive.box<String>(HiveBoxes.guestWatchlist)),
  ),
);

final watchlistRemoteDataSourceProvider = Provider<WatchlistRemoteDataSource>((ref) {
  if (!AppBootstrap.isSupabaseReady) {
    throw StateError('Supabase is not configured; cloud watchlist unavailable');
  }
  return SupabaseWatchlistRemoteDataSource(Supabase.instance.client);
});

final cloudWatchlistRepositoryProvider = Provider<WatchlistRepository>(
  (ref) => CloudWatchlistRepository(
    remote: ref.watch(watchlistRemoteDataSourceProvider),
    cache: WatchlistLocalDataSource(Hive.box<String>(HiveBoxes.userWatchlist)),
    guest: WatchlistLocalDataSource(Hive.box<String>(HiveBoxes.guestWatchlist)),
  ),
);

/// Guest -> Hive `guest_watchlist`; signed in -> Supabase + `user_watchlist`.
final watchlistRepositoryProvider = Provider<WatchlistRepository>(
  (ref) => ref.watch(isGuestProvider)
      ? ref.watch(guestWatchlistRepositoryProvider)
      : ref.watch(cloudWatchlistRepositoryProvider),
);

/// Seam with the exact signature of `livePricesProvider` (API_CONTRACTS.md §5,
/// owned by Antigravity in `market_data`, CP-1A).
///
/// Until CP-1A is merged it emits an empty map (prices render as "—").
/// At CP-3 integration either override it in the root ProviderScope or make
/// the body delegate to `livePricesProvider(request)`. Tests override it.
final watchlistLivePricesProvider = StreamProvider.autoDispose
    .family<Map<String, TickerTick>, LivePriceRequest>(
  (ref, request) => Stream.value(const <String, TickerTick>{}),
);

final watchlistControllerProvider =
    AsyncNotifierProvider<WatchlistController, List<WatchlistItem>>(
  WatchlistController.new,
);

/// Optimistic local list state; the repository persists the delta. Mutations
/// rethrow [Failure]s (e.g. QuotaExceededFailure) for the UI to display.
class WatchlistController extends AsyncNotifier<List<WatchlistItem>> {
  @override
  Future<List<WatchlistItem>> build() async {
    final repo = ref.watch(watchlistRepositoryProvider);
    final isGuest = ref.watch(isGuestProvider);
    final migration = isGuest ? null : ref.watch(guestMigrationProvider.future);
    if (migration != null) {
      try {
        await migration; // load the merged list, not the pre-migration one
      } on Object {
        // Reported by GuestMigrationListener; still show the cloud list.
      }
    }
    return repo.getWatchlist();
  }

  WatchlistRepository get _repo => ref.read(watchlistRepositoryProvider);
  List<WatchlistItem> get _current => state.value ?? const [];

  Future<void> add(MarketSymbol symbol) async {
    final next = WatchlistOps.append(_current, symbol); // throws when full
    if (identical(next, _current)) return;
    await _repo.addSymbol(symbol);
    state = AsyncData(next);
  }

  Future<void> remove(String symbolCode) async {
    await _repo.removeSymbol(symbolCode);
    state = AsyncData(WatchlistOps.remove(_current, symbolCode));
  }

  /// Applied immediately (drag feels instant) and reverted if the sync fails.
  Future<void> move(int oldIndex, int newIndex) async {
    final before = _current;
    if (oldIndex < 0 || oldIndex >= before.length) return;
    final codes = before.map((i) => i.symbol.symbol).toList();
    final moved = codes.removeAt(oldIndex);
    codes.insert(newIndex.clamp(0, codes.length), moved);
    state = AsyncData(WatchlistOps.reorder(before, codes));
    try {
      await _repo.reorder(codes);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}
