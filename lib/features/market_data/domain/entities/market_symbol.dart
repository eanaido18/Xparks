import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import 'asset_class.dart';

@immutable
class MarketSymbol extends Equatable {
  final String symbol;
  final String displayName;
  final AssetClass assetClass;
  final String exchange;

  const MarketSymbol({
    required this.symbol,
    required this.displayName,
    required this.assetClass,
    required this.exchange,
  });

  @override
  List<Object?> get props => [symbol, assetClass];
}
