import 'dart:convert';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';

/// Whole alert list as one JSON array under `items` in `guest_alerts` /
/// `user_alerts` (newest first).
class AlertLocalDataSource {
  AlertLocalDataSource(this._box);

  final Box<String> _box;
  static const itemsKey = 'items';

  List<PriceAlert> read() {
    final raw = _box.get(itemsKey);
    if (raw == null || raw.isEmpty) return const [];
    final out = <PriceAlert>[];
    for (final e in jsonDecode(raw) as List) {
      if (e is! Map<String, dynamic>) continue;
      try {
        out.add(AlertDto.fromLocal(e));
      } on Object {
        // skip a corrupt entry
      }
    }
    return out;
  }

  Future<void> write(List<PriceAlert> alerts) =>
      _box.put(itemsKey, jsonEncode([for (final a in alerts) AlertDto.toLocal(a)]));

  Future<void> clear() => _box.delete(itemsKey);
}
