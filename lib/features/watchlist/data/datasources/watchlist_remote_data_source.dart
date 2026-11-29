import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/watchlist/data/dto/watchlist_item_dto.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';

/// Thin Supabase boundary for the `watchlists` table. Errors are raised raw
/// (PostgrestException etc.); the repository maps them to [Failure].
abstract interface class WatchlistRemoteDataSource {
  Future<List<WatchlistItem>> fetchAll();
  Future<void> insert(WatchlistItem item);
  Future<void> delete(String symbolCode);

  /// Delta sync: only rows whose sort order changed.
  Future<void> updateSortOrders(List<WatchlistItem> changed);

  /// `merge_guest_watchlist(p_symbols jsonb) returns text[]` (dropped symbols).
  Future<List<String>> mergeGuest(List<WatchlistItem> guestItems);
}

class SupabaseWatchlistRemoteDataSource implements WatchlistRemoteDataSource {
  SupabaseWatchlistRemoteDataSource(this._client);

  final SupabaseClient _client;

  static const table = 'watchlists';
  static const _columns = 'symbol, display_name, asset_class, exchange, sort_order';

  String get _userId {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthFailure('Not signed in');
    return user.id;
  }

  @override
  Future<List<WatchlistItem>> fetchAll() async {
    final rows = await _client
        .from(table)
        .select(_columns)
        .eq('user_id', _userId)
        .order('sort_order', ascending: true);
    return rows.map(WatchlistItemDto.fromRow).toList();
  }

  @override
  Future<void> insert(WatchlistItem item) async {
    await _client
        .from(table)
        .insert({...WatchlistItemDto.toRow(item), 'user_id': _userId});
  }

  @override
  Future<void> delete(String symbolCode) async {
    await _client
        .from(table)
        .delete()
        .eq('user_id', _userId)
        .eq('symbol', symbolCode);
  }

  /// Plain UPDATEs, not UPSERT: `INSERT ... ON CONFLICT` fires BEFORE INSERT
  /// triggers, so an upsert at 30 rows would trip `trg_watchlist_limit`.
  @override
  Future<void> updateSortOrders(List<WatchlistItem> changed) async {
    if (changed.isEmpty) return;
    final userId = _userId;
    await Future.wait([
      for (final item in changed)
        _client
            .from(table)
            .update({'sort_order': item.sortOrder})
            .eq('user_id', userId)
            .eq('symbol', item.symbol.symbol),
    ]);
  }

  @override
  Future<List<String>> mergeGuest(List<WatchlistItem> guestItems) async {
    final result = await _client.rpc<dynamic>(
      'merge_guest_watchlist',
      params: {
        'p_symbols': [for (final i in guestItems) WatchlistItemDto.toRow(i)],
      },
    );
    if (result is List) return result.map((e) => e.toString()).toList();
    return const [];
  }
}
