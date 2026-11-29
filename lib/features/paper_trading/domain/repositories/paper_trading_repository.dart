import '../../../market_data/domain/entities/market_symbol.dart';
import '../entities/paper_order.dart';
import '../entities/paper_position.dart';
import '../entities/virtual_portfolio.dart';

abstract interface class PaperTradingRepository {
  Future<VirtualPortfolio> getPortfolio();
  Future<List<PaperPosition>> getPositions();
  Future<List<PaperOrder>> getOrderHistory({int limit = 50});
  Future<PaperOrder> executeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double executionPrice,
  });
  Future<void> resetVirtualAccount();
}
