import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/asset_class.dart';

enum OrderSide { buy, sell }

@immutable
class PaperOrder extends Equatable {
  final String id;
  final String symbol;
  final AssetClass assetClass;
  final OrderSide side;
  final double quantity;
  final double executionPrice;
  final double notionalValue;
  final DateTime createdAt;

  const PaperOrder({
    required this.id,
    required this.symbol,
    required this.assetClass,
    required this.side,
    required this.quantity,
    required this.executionPrice,
    required this.notionalValue,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
        id,
        symbol,
        assetClass,
        side,
        quantity,
        executionPrice,
        notionalValue,
        createdAt,
      ];
}
