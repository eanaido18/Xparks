import 'dart:convert';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/features/paper_trading/data/dto/paper_dto.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';

/// Stores a [PaperAccount] in a `Box<String>` (`guest_portfolio` or the
/// `user_portfolio` cache) under three keys.
class PaperLocalDataSource {
  PaperLocalDataSource(this._box);

  final Box<String> _box;

  static const portfolioKey = 'portfolio';
  static const positionsKey = 'positions';
  static const ordersKey = 'orders';

  bool get hasAccount => _box.containsKey(portfolioKey);

  PaperAccount? read() {
    final raw = _box.get(portfolioKey);
    if (raw == null) return null;
    try {
      return PaperAccount(
        portfolio: PaperDto.portfolioFromLocal(jsonDecode(raw) as Map<String, dynamic>),
        positions: [
          for (final m in _list(positionsKey)) PaperDto.positionFromLocal(m),
        ],
        orders: [
          for (final m in _list(ordersKey)) PaperDto.orderFromLocal(m),
        ],
      );
    } on Object {
      return null; // corrupt cache: treat as missing
    }
  }

  List<Map<String, dynamic>> _list(String key) {
    final raw = _box.get(key);
    if (raw == null || raw.isEmpty) return const [];
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> write(PaperAccount account) => _box.putAll({
        portfolioKey: jsonEncode(PaperDto.portfolioToLocal(account.portfolio)),
        positionsKey: jsonEncode([for (final p in account.positions) PaperDto.positionToLocal(p)]),
        ordersKey: jsonEncode([for (final o in account.orders) PaperDto.orderToLocal(o)]),
      });

  Future<void> clear() => _box.deleteAll([portfolioKey, positionsKey, ordersKey]);
}
