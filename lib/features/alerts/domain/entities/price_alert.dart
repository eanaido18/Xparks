import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/asset_class.dart';

enum AlertCondition { crossingUp, crossingDown, gte, lte }

@immutable
class PriceAlert extends Equatable {
  final String id;
  final String symbol;
  final AssetClass assetClass;
  final AlertCondition condition;
  final double targetPrice;
  final String note;
  final bool isActive;
  final DateTime? triggeredAt;
  final DateTime createdAt;

  const PriceAlert({
    required this.id,
    required this.symbol,
    required this.assetClass,
    required this.condition,
    required this.targetPrice,
    this.note = '',
    this.isActive = true,
    this.triggeredAt,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
        id,
        symbol,
        assetClass,
        condition,
        targetPrice,
        note,
        isActive,
        triggeredAt,
        createdAt,
      ];
}
