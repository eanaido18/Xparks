import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/market_symbol.dart';

@immutable
class WatchlistItem extends Equatable {
  final MarketSymbol symbol;
  final int sortOrder;

  const WatchlistItem({required this.symbol, required this.sortOrder});

  @override
  List<Object?> get props => [symbol, sortOrder];
}
