import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';

const btc = MarketSymbol(symbol: 'BTCUSDT', displayName: 'BTC', assetClass: AssetClass.crypto, exchange: 'BINANCE');
const aapl = MarketSymbol(symbol: 'AAPL', displayName: 'Apple', assetClass: AssetClass.stock, exchange: 'NASDAQ');
final now = DateTime.utc(2026, 11, 29);

({PaperAccount account, PaperOrder order}) trade(
  PaperAccount account,
  MarketSymbol s,
  OrderSide side,
  double qty,
  double price,
) =>
    PaperEngine.execute(
      account: account,
      symbol: s,
      side: side,
      quantity: qty,
      price: price,
      orderId: 'o${account.orders.length + 1}',
      now: now,
    );

void main() {
  final fresh = PaperAccount.fresh(now);

  test(r'fresh account has $10,000 cash and nothing else', () {
    expect(fresh.portfolio.cashBalance, 10000);
    expect(fresh.positions, isEmpty);
    expect(fresh.orders, isEmpty);
  });

  test('buy debits cash, opens position, records order', () {
    final r = trade(fresh, aapl, OrderSide.buy, 10, 235.8);
    expect(r.account.portfolio.cashBalance, closeTo(10000 - 2358, 1e-9));
    expect(r.account.positionFor('AAPL')!.quantity, 10);
    expect(r.account.positionFor('AAPL')!.avgEntryPrice, 235.8);
    expect(r.order.notionalValue, 2358);
    expect(r.account.orders.single.id, 'o1');
  });

  test('second buy uses the weighted average entry price', () {
    var a = trade(fresh, aapl, OrderSide.buy, 10, 200).account;
    a = trade(a, aapl, OrderSide.buy, 30, 240).account;
    expect(a.positionFor('AAPL')!.quantity, 40);
    expect(a.positionFor('AAPL')!.avgEntryPrice, closeTo(230, 1e-9));
  });

  test('partial sell keeps avg entry and credits cash', () {
    var a = trade(fresh, aapl, OrderSide.buy, 10, 200).account;
    a = trade(a, aapl, OrderSide.sell, 4, 250).account;
    expect(a.positionFor('AAPL')!.quantity, 6);
    expect(a.positionFor('AAPL')!.avgEntryPrice, 200);
    expect(a.portfolio.cashBalance, closeTo(10000 - 2000 + 1000, 1e-9));
  });

  test('dust full close mirrors the SQL smoke test (0.00012345 buy, 0.00012344 sell)', () {
    var r = trade(fresh, btc, OrderSide.buy, 0.00012345, 90000);
    expect(r.order.quantity, 0.00012345);
    r = trade(r.account, btc, OrderSide.sell, 0.00012344, 91000);
    expect(r.account.positionFor('BTCUSDT'), isNull, reason: 'no dust row');
    expect(r.order.quantity, 0.00012345, reason: 'sells the whole position');
  });

  test('quantity is rounded to 8 decimals', () {
    final r = trade(fresh, btc, OrderSide.buy, 0.123456789, 100);
    expect(r.order.quantity, 0.12345679);
  });

  test('insufficient funds', () {
    expect(
      () => trade(fresh, btc, OrderSide.buy, 1, 90000),
      throwsA(isA<InsufficientFundsFailure>()),
    );
  });

  test('cannot sell more than held or a symbol not held', () {
    final a = trade(fresh, aapl, OrderSide.buy, 1, 100).account;
    expect(() => trade(a, aapl, OrderSide.sell, 2, 100), throwsA(isA<InsufficientPositionFailure>()));
    expect(() => trade(a, btc, OrderSide.sell, 1, 100), throwsA(isA<InsufficientPositionFailure>()));
  });

  test('invalid price / quantity are ValidationFailures', () {
    for (final (q, p) in [(1.0, 0.0), (1.0, double.nan), (0.0, 1.0), (-1.0, 1.0), (1e-10, 1.0)]) {
      expect(() => trade(fresh, btc, OrderSide.buy, q, p), throwsA(isA<ValidationFailure>()), reason: '$q @ $p');
    }
  });

  test('order history is newest first and capped', () {
    var a = fresh;
    const total = PaperEngine.maxOrderHistory + 5;
    for (var i = 1; i <= total; i++) {
      a = PaperEngine.execute(
        account: a,
        symbol: aapl,
        side: OrderSide.buy,
        quantity: 0.001,
        price: 10,
        orderId: 'o$i',
        now: now,
      ).account;
    }
    expect(a.orders, hasLength(PaperEngine.maxOrderHistory));
    expect(a.orders.first.id, 'o$total');
    expect(a.orders.last.id, 'o6');
  });

  group('PaperPnl', () {
    test('unrealized PnL, percent and equity', () {
      final a = trade(fresh, aapl, OrderSide.buy, 10, 200).account;
      final p = a.positionFor('AAPL')!;
      expect(PaperPnl.unrealized(p, 210), closeTo(100, 1e-9));
      expect(PaperPnl.unrealizedPercent(p, 210), closeTo(5, 1e-9));
      expect(PaperPnl.equity(a, {'AAPL': 210}), closeTo(10100, 1e-9));
      expect(PaperPnl.equity(a, const {}), closeTo(10000, 1e-9), reason: 'falls back to entry price');
    });
  });
}
