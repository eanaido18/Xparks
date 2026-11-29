import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_local_data_source.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_remote_data_source.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';
import 'package:xparks/features/paper_trading/domain/repositories/paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/domain/services/paper_math.dart';

/// Signed-in paper trading: Supabase is the source of truth (orders only via
/// `execute_paper_order` / `reset_virtual_portfolio`). Hive `user_portfolio`
/// is a read cache used when offline; trading itself requires the server.
class CloudPaperTradingRepository implements PaperTradingRepository {
  CloudPaperTradingRepository({
    required PaperRemoteDataSource remote,
    required PaperLocalDataSource cache,
    DateTime Function()? clock,
  })  : _remote = remote,
        _cache = cache,
        _clock = clock ?? DateTime.now;

  final PaperRemoteDataSource _remote;
  final PaperLocalDataSource _cache;
  final DateTime Function() _clock;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  /// Reads fall back to the cache on transport failures (not on auth/validation).
  Future<T> _readOrCache<T>(Future<T> Function() op, T Function(PaperAccount) fromCache) async {
    try {
      return await _guard(op);
    } on Failure catch (f) {
      if (f is AuthFailure || f is ValidationFailure) rethrow;
      final cached = _cache.read();
      if (cached != null) return fromCache(cached);
      rethrow;
    }
  }

  Future<void> _updateCache({
    VirtualPortfolio? portfolio,
    List<PaperPosition>? positions,
    List<PaperOrder>? orders,
  }) async {
    final base = _cache.read() ?? PaperAccount.fresh(_clock().toUtc());
    await _cache.write(PaperAccount(
      portfolio: portfolio ?? base.portfolio,
      positions: positions ?? base.positions,
      orders: orders ?? base.orders,
    ));
  }

  @override
  Future<VirtualPortfolio> getPortfolio() => _readOrCache(() async {
        // handle_new_user() provisions the row; default covers a missing one.
        final p = await _remote.fetchPortfolio() ??
            PaperAccount.fresh(_clock().toUtc()).portfolio;
        await _updateCache(portfolio: p);
        return p;
      }, (c) => c.portfolio);

  @override
  Future<List<PaperPosition>> getPositions() => _readOrCache(() async {
        final p = await _remote.fetchPositions();
        await _updateCache(positions: p);
        return p;
      }, (c) => c.positions);

  @override
  Future<List<PaperOrder>> getOrderHistory({int limit = 50}) => _readOrCache(() async {
        final o = await _remote.fetchOrders(limit: limit);
        await _updateCache(orders: o);
        return o;
      }, (c) => c.orders.take(limit).toList());

  @override
  Future<PaperOrder> executeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double executionPrice,
  }) {
    if (!executionPrice.isFinite || executionPrice <= 0) {
      return Future.error(const ValidationFailure('INVALID_PRICE: No live price available'));
    }
    if (!quantity.isFinite || quantity <= 0) {
      return Future.error(const ValidationFailure('INVALID_QUANTITY: Quantity must be positive'));
    }
    return _guard(() => _remote.executeOrder(
          symbol: symbol.symbol,
          assetClass: symbol.assetClass.name,
          side: side.name,
          quantity: PaperMath.roundQty(quantity),
          price: executionPrice,
        ));
  }

  @override
  Future<void> resetVirtualAccount() async {
    await _guard(_remote.resetPortfolio);
    await _cache.clear();
  }
}
