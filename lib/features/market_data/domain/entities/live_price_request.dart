import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import 'market_symbol.dart';

/// Order-independent Riverpod family key for acquiring a [LivePriceLease].
@immutable
class LivePriceRequest extends Equatable {
  final String consumerId;
  final Set<MarketSymbol> symbols;

  const LivePriceRequest(this.consumerId, this.symbols);

  @override
  List<Object?> get props {
    final sorted = symbols.map((s) => '${s.assetClass.name}:${s.symbol}').toList()
      ..sort();
    return [consumerId, ...sorted];
  }
}
