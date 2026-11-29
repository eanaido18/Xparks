import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/data/repositories/alert_repositories.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/domain/repositories/alert_repository.dart';
import 'package:xparks/features/alerts/presentation/providers/alert_providers.dart';
import 'package:xparks/features/alerts/presentation/widgets/alert_banner_host.dart';
import 'package:xparks/features/alerts/presentation/widgets/alerts_panel.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

import 'alerts_data_test.dart' show draft, tick;

class MemoryAlertRepo implements AlertRepository {
  MemoryAlertRepo([List<PriceAlert>? seed]) : alerts = seed ?? [];

  List<PriceAlert> alerts;
  final marked = <String>[];
  bool otherDeviceWon = false;
  int n = 0;

  @override
  Future<List<PriceAlert>> getAlerts({bool activeOnly = false}) async =>
      activeOnly ? alerts.where((a) => a.isActive).toList() : List.of(alerts);

  @override
  Future<PriceAlert> createAlert(PriceAlert alert) async {
    if (activeCount(alerts) >= QuotaLimits.maxActiveAlertsFreeTier) throw alertQuotaFailure;
    final a = draft(alert.symbol, alert.condition, alert.targetPrice, id: 'm${++n}');
    alerts = [a, ...alerts];
    return a;
  }

  @override
  Future<bool> markTriggered(String alertId) async {
    marked.add(alertId);
    alerts = [for (final a in alerts) a.id == alertId ? AlertDto.triggered(a, DateTime.utc(2026)) : a];
    return !otherDeviceWon;
  }

  @override
  Future<void> deleteAlert(String alertId) async => alerts = alerts.where((a) => a.id != alertId).toList();
}

void main() {
  late StreamController<Map<String, TickerTick>> prices;

  setUp(() => prices = StreamController<Map<String, TickerTick>>.broadcast());
  tearDown(() => prices.close());

  Future<void> pump(WidgetTester tester, MemoryAlertRepo repo) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        isGuestProvider.overrideWithValue(true),
        alertRepositoryProvider.overrideWithValue(repo),
        livePricesProvider.overrideWith((ref, request) => prices.stream),
      ],
      child: const MaterialApp(
        home: Scaffold(body: AlertBannerHost(child: AlertsPanel())),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('creating an alert for the active symbol', (tester) async {
    final repo = MemoryAlertRepo();
    await pump(tester, repo);
    expect(find.text('No alerts yet.'), findsOneWidget);
    expect(find.text('0/20 active'), findsOneWidget);

    await tester.tap(find.byKey(const Key('alerts-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('alert-price')), '100000');
    await tester.tap(find.byKey(const Key('alert-create')));
    await tester.pumpAndSettle();

    expect(repo.alerts.single.symbol, 'BTCUSDT');
    expect(repo.alerts.single.condition, AlertCondition.crossingUp);
    expect(find.text('1/20 active'), findsOneWidget);
    expect(find.text('Alerts only fire while Xparks is open.'), findsOneWidget);
  });

  testWidgets('add is disabled at 20 active alerts', (tester) async {
    final repo = MemoryAlertRepo([
      for (var i = 0; i < 20; i++) draft('S$i', AlertCondition.gte, 1, id: 'a$i'),
    ]);
    await pump(tester, repo);
    expect(find.text('20/20 active'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('alerts-add'))).onPressed, isNull);
  });

  testWidgets('a crossing on the live stream marks the alert and shows a banner once', (tester) async {
    final repo = MemoryAlertRepo([draft('BTCUSDT', AlertCondition.crossingUp, 100000, id: 'x1')]);
    await pump(tester, repo);

    prices.add({'BTCUSDT': tick('BTCUSDT', 99000)});
    await tester.pumpAndSettle();
    expect(repo.marked, isEmpty, reason: 'first tick only seeds the previous price');

    prices.add({'BTCUSDT': tick('BTCUSDT', 100500)});
    await tester.pumpAndSettle();
    expect(repo.marked, ['x1']);
    expect(find.text('BTCUSDT crossed above 100,000'), findsOneWidget);
    expect(find.text('0/20 active'), findsOneWidget);

    prices.add({'BTCUSDT': tick('BTCUSDT', 101000)});
    await tester.pumpAndSettle();
    expect(repo.marked, ['x1'], reason: 'fires once');
  });

  testWidgets('no banner when another tab/device already triggered it', (tester) async {
    final repo = MemoryAlertRepo([draft('BTCUSDT', AlertCondition.gte, 100, id: 'x2')])..otherDeviceWon = true;
    await pump(tester, repo);

    prices.add({'BTCUSDT': tick('BTCUSDT', 150)});
    await tester.pumpAndSettle();
    expect(repo.marked, ['x2']);
    expect(find.textContaining('is at or above'), findsNothing);
  });

  testWidgets('delete removes the alert', (tester) async {
    final repo = MemoryAlertRepo([draft('BTCUSDT', AlertCondition.gte, 100, id: 'd1')]);
    await pump(tester, repo);
    await tester.tap(find.byKey(const Key('alert-delete-d1')));
    await tester.pumpAndSettle();
    expect(repo.alerts, isEmpty);
    expect(find.text('No alerts yet.'), findsOneWidget);
  });
}
