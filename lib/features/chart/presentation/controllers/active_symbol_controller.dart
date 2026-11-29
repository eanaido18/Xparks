import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';

const MarketSymbol kDefaultActiveSymbol = MarketSymbol(
  symbol: 'BTCUSDT',
  displayName: 'BTC / USDT',
  assetClass: AssetClass.crypto,
  exchange: 'BINANCE',
);

/// Public contract (API_CONTRACTS.md §5): Active chart symbol shared across
/// Chart, Watchlist, Paper Trading, and Alerts.
final activeSymbolProvider =
    NotifierProvider<ActiveSymbolNotifier, MarketSymbol>(
  ActiveSymbolNotifier.new,
);

class ActiveSymbolNotifier extends Notifier<MarketSymbol> {
  @override
  MarketSymbol build() => kDefaultActiveSymbol;

  void select(MarketSymbol symbol) {
    if (state == symbol) return;
    state = symbol;
  }
}
