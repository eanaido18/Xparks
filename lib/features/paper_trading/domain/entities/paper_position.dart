import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/asset_class.dart';

@immutable
class PaperPosition extends Equatable {
  final String symbol;
  final AssetClass assetClass;
  final double quantity;
  final double avgEntryPrice;

  const PaperPosition({
    required this.symbol,
    required this.assetClass,
    required this.quantity,
    required this.avgEntryPrice,
  });

  @override
  List<Object?> get props => [symbol, assetClass, quantity, avgEntryPrice];
}
