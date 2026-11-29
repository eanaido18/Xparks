import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/live_price_request.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/watchlist/presentation/providers/watchlist_providers.dart';
import 'package:xparks/features/watchlist/presentation/widgets/watchlist_panel.dart';

import 'watchlist_test_helpers.dart';

TickerTick tick(String symbol, double price, double change, {bool stale = false}) =>
    TickerTick(
      symbol: symbol,
      price: price,
      changePercent24h: change,
      high24h: price,
      low24h: price,
      timestampSec: 0,
      isStale: stale,
    );

void main() {
  late FakeWatchlistRepository repo;
  late StreamController<Map<String, TickerTick>> prices;
  late List<LivePriceRequest> requests;

  setUp(() {
    prices = StreamController<Map<String, TickerTick>>.broadcast();
    requests = [];
  });

  tearDown(() => prices.close());

  Future<void> pumpPanel(WidgetTester tester, List<String> codes) async {
    repo = FakeWatchlistRepository(codes);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          isGuestProvider.overrideWithValue(true),
          watchlistRepositoryProvider.overrideWithValue(repo),
          // Stub for the livePricesProvider contract until CP-1A merges.
          watchlistLivePricesProvider.overrideWith((ref, request) {
            requests.add(request);
            return prices.stream;
          }),
        ],
        child: const MaterialApp(home: Scaffold(body: WatchlistPanel())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders symbols, count and live prices from the contract', (tester) async {
    await pumpPanel(tester, ['BTCUSDT', 'ETHUSDT']);

    expect(find.text('BTCUSDT'), findsOneWidget);
    expect(find.text('2/30'), findsOneWidget);
    expect(find.byKey(const Key('price-BTCUSDT')), findsOneWidget);
    expect(find.text('—'), findsNWidgets(2));

    final request = requests.last;
    expect(request.consumerId, 'watchlist');
    expect(codesOf(repo.items).toSet(), request.symbols.map((s) => s.symbol).toSet());

    prices.add({
      'BTCUSDT': tick('BTCUSDT', 95400.5, 1.5),
      'ETHUSDT': tick('ETHUSDT', 0.123456, -2.25),
    });
    await tester.pumpAndSettle();

    expect(find.text('95,400.50'), findsOneWidget);
    expect(find.text('+1.50%'), findsOneWidget);
    expect(find.text('0.123456'), findsOneWidget);
    expect(find.text('-2.25%'), findsOneWidget);
  });

  testWidgets('remove updates the list and re-subscribes with the new symbol set', (tester) async {
    await pumpPanel(tester, ['BTCUSDT', 'ETHUSDT']);

    await tester.tap(find.byKey(const Key('remove-ETHUSDT')));
    await tester.pumpAndSettle();

    expect(repo.calls, ['remove:ETHUSDT']);
    expect(find.text('ETHUSDT'), findsNothing);
    expect(find.text('1/30'), findsOneWidget);
    expect(requests.last.symbols.map((s) => s.symbol), ['BTCUSDT']);
  });

  testWidgets('add is disabled at 30 symbols', (tester) async {
    await pumpPanel(tester, [for (var i = 0; i < 30; i++) 'S$i']);

    expect(find.text('30/30'), findsOneWidget);
    final add = tester.widget<IconButton>(find.byKey(const Key('watchlist-add')));
    expect(add.onPressed, isNull);
  });

  testWidgets('add dialog adds a symbol and shows quota failures as a SnackBar', (tester) async {
    await pumpPanel(tester, ['BTCUSDT']);

    await tester.tap(find.byKey(const Key('watchlist-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'solusdt');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(repo.calls, ['add:SOLUSDT']);
    expect(find.text('SOLUSDT'), findsOneWidget);

    repo.failNext = const QuotaExceededFailure(30, 'Watchlist limit reached (max 30 symbols on Free Tier)');
    await tester.tap(find.byKey(const Key('watchlist-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'XRPUSDT');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Watchlist limit reached (max 30 symbols on Free Tier)'), findsOneWidget);
    expect(find.text('XRPUSDT'), findsNothing);
  });

  testWidgets('empty state', (tester) async {
    await pumpPanel(tester, []);
    expect(find.text('No symbols yet. Tap + to add one.'), findsOneWidget);
  });
}
