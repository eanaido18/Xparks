import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';
import 'package:xparks/features/paper_trading/domain/repositories/paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/presentation/providers/paper_trading_providers.dart';
import 'package:xparks/features/paper_trading/presentation/widgets/paper_trading_panel.dart';

/// In-memory repo using the real PaperEngine (no Hive I/O inside fake async).
class MemoryPaperRepo implements PaperTradingRepository {
  PaperAccount account = PaperAccount.fresh(DateTime.utc(2026));
  int n = 0;

  @override
  Future<VirtualPortfolio> getPortfolio() async => account.portfolio;
  @override
  Future<List<PaperPosition>> getPositions() async => account.positions;
  @override
  Future<List<PaperOrder>> getOrderHistory({int limit = 50}) async => account.orders.take(limit).toList();

  @override
  Future<PaperOrder> executeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double executionPrice,
  }) async {
    final r = PaperEngine.execute(
      account: account,
      symbol: symbol,
      side: side,
      quantity: quantity,
      price: executionPrice,
      orderId: 'm${++n}',
      now: DateTime.utc(2026),
    );
    account = r.account;
    return r.order;
  }

  @override
  Future<void> resetVirtualAccount() async => account = PaperAccount.fresh(DateTime.utc(2026));
}

TickerTick tick(String s, double p) =>
    TickerTick(symbol: s, price: p, changePercent24h: 0, high24h: p, low24h: p, timestampSec: 0);

void main() {
  late MemoryPaperRepo repo;
  late StreamController<Map<String, TickerTick>> prices;

  setUp(() {
    repo = MemoryPaperRepo();
    prices = StreamController<Map<String, TickerTick>>.broadcast();
  });

  tearDown(() => prices.close());

  Future<void> pump(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        isGuestProvider.overrideWithValue(true),
        paperTradingRepositoryProvider.overrideWithValue(repo),
        livePricesProvider.overrideWith((ref, request) => prices.stream),
      ],
      child: const MaterialApp(home: Scaffold(body: PaperTradingPanel())),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> emit(WidgetTester tester, double btc) async {
    prices.add({'BTCUSDT': tick('BTCUSDT', btc)});
    await tester.pumpAndSettle();
  }

  testWidgets(r'shows $10,000 and disables trading until a live price arrives', (tester) async {
    await pump(tester);
    expect(find.text(r'$10,000.00'), findsNWidgets(2)); // cash + equity
    expect(find.text('Waiting for live price…'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('paper-qty')), '0.01');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('paper-buy'))).onPressed, isNull);
  });

  testWidgets('buy at live price, then PnL follows the price stream', (tester) async {
    await pump(tester);
    await emit(tester, 90000);

    await tester.enterText(find.byKey(const Key('paper-qty')), '0.01');
    await tester.pump();
    await tester.tap(find.byKey(const Key('paper-buy')));
    await tester.pumpAndSettle();

    expect(repo.account.positionFor('BTCUSDT')!.quantity, 0.01);
    expect(find.byKey(const Key('position-BTCUSDT')), findsOneWidget);
    expect(find.text(r'$9,100.00'), findsOneWidget); // cash after $900

    await emit(tester, 95000);
    expect(find.text(r'+$50.00 (+5.56%)'), findsOneWidget);
  });

  testWidgets('insufficient funds is shown as a friendly message', (tester) async {
    await pump(tester);
    await emit(tester, 90000);
    await tester.enterText(find.byKey(const Key('paper-qty')), '1');
    await tester.pump();
    await tester.tap(find.byKey(const Key('paper-buy')));
    await tester.pumpAndSettle();
    expect(find.text('Not enough virtual cash for this order.'), findsOneWidget);
    expect(repo.account.positions, isEmpty);
  });

  testWidgets('close position sells everything at market', (tester) async {
    await pump(tester);
    await emit(tester, 90000);
    await tester.enterText(find.byKey(const Key('paper-qty')), '0.01');
    await tester.pump();
    await tester.tap(find.byKey(const Key('paper-buy')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('close-BTCUSDT')));
    await tester.pumpAndSettle();
    expect(repo.account.positions, isEmpty);
    expect(find.text('Closed BTCUSDT'), findsOneWidget);
  });

  for (final width in [296.0, 360.0]) {
    testWidgets('fits a ${width.toInt()}px phone without overflow and can still trade', (tester) async {
      await pump(tester, size: Size(width, 800));
      await emit(tester, 90000);
      await tester.enterText(find.byKey(const Key('paper-qty')), '0.01');
      await tester.pump();
      await tester.tap(find.byKey(const Key('paper-buy')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('position-BTCUSDT')), findsOneWidget);
      expect(find.byKey(const Key('paper-reset')), findsOneWidget);
      expect(find.byKey(const Key('paper-sell')), findsOneWidget);
    });
  }

  testWidgets('reset asks for confirmation', (tester) async {
    await pump(tester);
    await emit(tester, 90000);
    await tester.enterText(find.byKey(const Key('paper-qty')), '0.01');
    await tester.pump();
    await tester.tap(find.byKey(const Key('paper-buy')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('paper-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
    await tester.pumpAndSettle();
    expect(repo.account.positions, isEmpty);
    expect(repo.account.portfolio.cashBalance, 10000);
  });
}
