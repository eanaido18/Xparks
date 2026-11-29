import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';

/// `price_alerts.condition` is snake_case in Postgres (`crossing_up`), the
/// Dart enum is camelCase (`crossingUp`). All mapping goes through here.
abstract final class AlertDto {
  static String conditionToDb(AlertCondition c) => switch (c) {
        AlertCondition.crossingUp => 'crossing_up',
        AlertCondition.crossingDown => 'crossing_down',
        AlertCondition.gte => 'gte',
        AlertCondition.lte => 'lte',
      };

  static AlertCondition conditionFromDb(Object? v) => switch (v?.toString()) {
        'crossing_up' => AlertCondition.crossingUp,
        'crossing_down' => AlertCondition.crossingDown,
        'gte' => AlertCondition.gte,
        'lte' => AlertCondition.lte,
        _ => throw FormatException('Unknown alert condition: $v'),
      };

  static double _d(Object? v) => v is num ? v.toDouble() : double.parse(v.toString());

  static DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toUtc();

  /// Insert payload (id/created_at/is_active come from DB defaults).
  static Map<String, dynamic> toInsertRow(PriceAlert a, String userId) => {
        'user_id': userId,
        'symbol': a.symbol,
        'asset_class': a.assetClass.name,
        'condition': conditionToDb(a.condition),
        'target_price': a.targetPrice,
        'note': a.note,
      };

  static PriceAlert fromRow(Map<String, dynamic> row) => PriceAlert(
        id: row['id'].toString(),
        symbol: row['symbol'].toString(),
        assetClass: AssetClass.values.byName(row['asset_class'].toString()),
        condition: conditionFromDb(row['condition']),
        targetPrice: _d(row['target_price']),
        note: row['note']?.toString() ?? '',
        isActive: row['is_active'] as bool? ?? true,
        triggeredAt: _date(row['triggered_at']),
        createdAt: _date(row['created_at']) ?? DateTime.now().toUtc(),
      );

  static Map<String, dynamic> toLocal(PriceAlert a) => {
        'id': a.id,
        'symbol': a.symbol,
        'asset_class': a.assetClass.name,
        'condition': conditionToDb(a.condition),
        'target_price': a.targetPrice,
        'note': a.note,
        'is_active': a.isActive,
        'triggered_at': a.triggeredAt?.toUtc().toIso8601String(),
        'created_at': a.createdAt.toUtc().toIso8601String(),
      };

  static PriceAlert fromLocal(Map<String, dynamic> m) => fromRow(m);

  static PriceAlert triggered(PriceAlert a, DateTime at) => PriceAlert(
        id: a.id,
        symbol: a.symbol,
        assetClass: a.assetClass,
        condition: a.condition,
        targetPrice: a.targetPrice,
        note: a.note,
        isActive: false,
        triggeredAt: at,
        createdAt: a.createdAt,
      );
}
