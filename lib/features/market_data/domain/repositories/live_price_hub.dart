import '../entities/market_symbol.dart';
import '../entities/ticker_tick.dart';

abstract interface class LivePriceHub {
  LivePriceLease acquire(String consumerId, Set<MarketSymbol> symbols);
  Stream<Map<String, TickerTick>> watchPrices();
  TickerTick? latest(String symbolCode);
  void onBackgrounded();
  void onResumed();
}

abstract interface class LivePriceLease {
  void update(Set<MarketSymbol> symbols);
  void release();
}
