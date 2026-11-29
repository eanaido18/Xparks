import 'dart:convert';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/features/watchlist/data/dto/watchlist_item_dto.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';

/// Stores the whole watchlist as one JSON list under a single key of a
/// `Box<String>` (`guest_watchlist` or `user_watchlist`).
class WatchlistLocalDataSource {
  WatchlistLocalDataSource(this._box);

  final Box<String> _box;
  static const itemsKey = 'items';

  List<WatchlistItem> read() {
    final raw = _box.get(itemsKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final items = <WatchlistItem>[];
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      try {
        items.add(WatchlistItemDto.fromLocal(entry));
      } on Object {
        // Skip a corrupt entry instead of losing the whole list.
      }
    }
    return WatchlistOps.normalize(items);
  }

  Future<void> write(List<WatchlistItem> items) => _box.put(
        itemsKey,
        jsonEncode([for (final i in items) WatchlistItemDto.toLocal(i)]),
      );

  bool get isEmpty => read().isEmpty;

  Future<void> clear() => _box.delete(itemsKey);
}
