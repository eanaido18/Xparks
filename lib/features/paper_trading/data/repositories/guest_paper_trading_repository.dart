import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_local_data_source.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';
import 'package:xparks/features/paper_trading/domain/repositories/paper_trading_repository.dart';

/// Guest Mode: $10,000 virtual account simulated locally in Hive
/// `guest_portfolio` with [PaperEngine] (same rules as the RPC). Never synced;
/// archived read-only by GuestMigrationService on sign-in.
class GuestPaperTradingRepository implements PaperTradingRepository {
  GuestPaperTradingRepository(
    this._local, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PaperLocalDataSource _local;
  final DateTime Function() _clock;
  int _seq = 0;

  PaperAccount _account() => _local.read() ?? PaperAccount.fresh(_clock().toUtc());

  @override
  Future<VirtualPortfolio> getPortfolio() async => _account().portfolio;

  @override
  Future<List<PaperPosition>> getPositions() async => _account().positions;

  @override
  Future<List<PaperOrder>> getOrderHistory({int limit = 50}) async =>
      _account().orders.take(limit).toList();

  @override
  Future<PaperOrder> executeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double executionPrice,
  }) async {
    final now = _clock().toUtc();
    final result = PaperEngine.execute(
      account: _account(),
      symbol: symbol,
      side: side,
      quantity: quantity,
      price: executionPrice,
      orderId: 'g_${now.microsecondsSinceEpoch.toRadixString(36)}_${++_seq}',
      now: now,
    );
    await _local.write(result.account);
    return result.order;
  }

  @override
  Future<void> resetVirtualAccount() => _local.clear();
}
