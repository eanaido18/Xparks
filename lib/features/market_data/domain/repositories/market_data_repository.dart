import '../entities/asset_class.dart';
import '../entities/candle.dart';
import '../entities/market_symbol.dart';
import '../entities/timeframe.dart';

abstract interface class MarketDataRepository {
  Future<List<Candle>> getHistoricalCandles({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    int limit = 300,
    bool forceRefresh = false,
  });

  /// Candles strictly after [afterTimeSec]; used for gap resync on app resume.
  Future<List<Candle>> getCandlesSince({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    required int afterTimeSec,
  });

  Stream<Candle> watchKlineStream({
    required MarketSymbol symbol,
    required Timeframe timeframe,
  });

  Future<List<MarketSymbol>> searchSymbols(String query, {AssetClass? filter});
}
