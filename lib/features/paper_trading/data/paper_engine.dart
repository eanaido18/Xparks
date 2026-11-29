import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';
import 'package:xparks/features/paper_trading/domain/services/paper_math.dart';

/// Immutable account snapshot (portfolio + open positions + order history).
class PaperAccount {
  const PaperAccount({
    required this.portfolio,
    required this.positions,
    required this.orders,
  });

  factory PaperAccount.fresh(DateTime now) => PaperAccount(
        portfolio: VirtualPortfolio(
          cashBalance: QuotaLimits.initialVirtualBalanceUsd,
          initialBalance: QuotaLimits.initialVirtualBalanceUsd,
          updatedAt: now,
        ),
        positions: const [],
        orders: const [],
      );

  final VirtualPortfolio portfolio;
  final List<PaperPosition> positions;
  final List<PaperOrder> orders; // newest first

  PaperPosition? positionFor(String symbol) =>
      positions.where((p) => p.symbol == symbol).firstOrNull;
}

/// Pure Dart mirror of the `execute_paper_order` RPC (0001_initial_schema.sql)
/// used by Guest Mode, so guest and cloud accounts follow identical rules:
/// 8-dp rounding, insufficient funds / position checks, weighted average on
/// buy, and the epsilon full-close rule that never leaves dust positions.
abstract final class PaperEngine {
  static const maxOrderHistory = 200;

  static double round8(double v) => PaperMath.roundQty(v);

  static ({PaperAccount account, PaperOrder order}) execute({
    required PaperAccount account,
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double price,
    required String orderId,
    required DateTime now,
  }) {
    if (!price.isFinite || price <= 0) {
      throw const ValidationFailure('INVALID_PRICE: Price must be finite and positive');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw const ValidationFailure('INVALID_QUANTITY: Quantity must be finite and positive');
    }
    final qty = PaperMath.roundQty(quantity);
    final px = round8(price);
    if (qty <= 0) {
      throw const ValidationFailure('INVALID_QUANTITY: Quantity rounded to zero');
    }

    var cash = account.portfolio.cashBalance;
    final positions = List<PaperPosition>.of(account.positions);
    final index = positions.indexWhere((p) => p.symbol == symbol.symbol);
    final double filledQty;
    final double notional;

    switch (side) {
      case OrderSide.buy:
        notional = round8(qty * px);
        if (notional <= 0) {
          throw const ValidationFailure('INVALID_NOTIONAL: Notional value must be positive');
        }
        if (cash < notional) {
          throw InsufficientFundsFailure(
            'INSUFFICIENT_FUNDS: Available ${cash.toStringAsFixed(2)} < required ${notional.toStringAsFixed(2)}',
          );
        }
        cash = round8(cash - notional);
        if (index >= 0) {
          final p = positions[index];
          positions[index] = PaperPosition(
            symbol: p.symbol,
            assetClass: p.assetClass,
            quantity: round8(p.quantity + qty),
            avgEntryPrice: round8(PaperMath.newAvgEntry(p.quantity, p.avgEntryPrice, qty, px)),
          );
        } else {
          positions.add(PaperPosition(
            symbol: symbol.symbol,
            assetClass: symbol.assetClass,
            quantity: qty,
            avgEntryPrice: px,
          ));
        }
        filledQty = qty;

      case OrderSide.sell:
        final p = index >= 0 ? positions[index] : null;
        if (p == null || qty > p.quantity + QuotaLimits.quantityEpsilon) {
          throw const InsufficientPositionFailure(
            'INSUFFICIENT_POSITION: Not enough quantity to sell',
          );
        }
        if (PaperMath.isFullClose(qty, p.quantity)) {
          filledQty = p.quantity;
          positions.removeAt(index);
        } else {
          filledQty = qty;
          positions[index] = PaperPosition(
            symbol: p.symbol,
            assetClass: p.assetClass,
            quantity: round8(p.quantity - qty),
            avgEntryPrice: p.avgEntryPrice,
          );
        }
        notional = round8(filledQty * px);
        if (notional <= 0) {
          throw const ValidationFailure('INVALID_NOTIONAL: Notional value must be positive');
        }
        cash = round8(cash + notional);
    }

    final order = PaperOrder(
      id: orderId,
      symbol: symbol.symbol,
      assetClass: symbol.assetClass,
      side: side,
      quantity: filledQty,
      executionPrice: px,
      notionalValue: notional,
      createdAt: now,
    );

    return (
      account: PaperAccount(
        portfolio: VirtualPortfolio(
          cashBalance: cash,
          initialBalance: account.portfolio.initialBalance,
          updatedAt: now,
        ),
        positions: positions,
        orders: [order, ...account.orders].take(maxOrderHistory).toList(),
      ),
      order: order,
    );
  }
}

/// Mark-to-market helpers for live PnL.
abstract final class PaperPnl {
  static double unrealized(PaperPosition p, double lastPrice) =>
      (lastPrice - p.avgEntryPrice) * p.quantity;

  static double unrealizedPercent(PaperPosition p, double lastPrice) =>
      p.avgEntryPrice <= 0 ? 0 : (lastPrice / p.avgEntryPrice - 1) * 100;

  /// Cash + market value. Positions without a live price use their entry price.
  static double equity(PaperAccount account, Map<String, double> lastPrices) =>
      account.portfolio.cashBalance +
      account.positions.fold<double>(
        0,
        (sum, p) => sum + p.quantity * (lastPrices[p.symbol] ?? p.avgEntryPrice),
      );
}
