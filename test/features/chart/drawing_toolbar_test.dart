// Claude-owned (CP-2B): DrawingToolbar, activeDrawingToolProvider, IndicatorModal.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/drawing_point.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_tool_provider.dart';
import 'package:xparks/features/chart/presentation/widgets/drawing_toolbar.dart';
import 'package:xparks/features/chart/presentation/widgets/indicator_modal.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

class MemoryWorkspaceRepo implements WorkspaceRepository {
  MemoryWorkspaceRepo(this.workspace);

  ChartWorkspace workspace;

  @override
  Future<ChartWorkspace> loadWorkspace(MarketSymbol symbol) async => workspace;
  @override
  Future<void> saveLocalImmediate(ChartWorkspace ws) async => workspace = ws;
  @override
  Future<ChartWorkspace> syncToCloudIfChanged(ChartWorkspace ws) async => ws.copyWith(isDirty: false);
  @override
  Future<void> syncDirtyWorkspaces() async {}
  @override
  Future<List<String>> migrateGuestToCloud() async => const [];
}

ChartWorkspace ws({List<DrawingObject> drawings = const [], List<IndicatorConfig>? indicators}) => ChartWorkspace(
      symbol: 'BTCUSDT',
      assetClass: AssetClass.crypto,
      timeframe: Timeframe.h1,
      chartType: ChartSeriesType.candlestick,
      drawings: drawings,
      indicators: indicators ??
          const [IndicatorConfig(id: 'ema_20', type: IndicatorType.ema, period: 20)],
      payloadHash: 'h',
      updatedAt: DateTime.utc(2026),
    );

void main() {
  group('DrawingToolNotifier', () {
    test('toggle arms / disarms; completeDrawing returns to cursor', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(activeDrawingToolProvider.notifier);
      expect(c.read(activeDrawingToolProvider), DrawingToolType.none);
      n.toggle(DrawingToolType.trendline);
      expect(c.read(activeDrawingToolProvider), DrawingToolType.trendline);
      n.toggle(DrawingToolType.trendline);
      expect(c.read(activeDrawingToolProvider), DrawingToolType.none);
      n.select(DrawingToolType.fibonacci);
      n.completeDrawing();
      expect(c.read(activeDrawingToolProvider), DrawingToolType.none);
    });
  });

  group('IndicatorModal.uniqueId', () {
    test('suffixes on collision', () {
      expect(IndicatorModal.uniqueId(IndicatorType.ema, 20, const []), 'ema_20');
      expect(IndicatorModal.uniqueId(IndicatorType.ema, 20, const ['ema_20', 'ema_20_2']), 'ema_20_3');
    });
  });

  late MemoryWorkspaceRepo repo;
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, ChartWorkspace initial) async {
    repo = MemoryWorkspaceRepo(initial);
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        isGuestProvider.overrideWithValue(true),
        workspaceRepositoryProvider.overrideWithValue(repo),
        workspaceSaveDebounceDurationProvider.overrideWithValue(const Duration(milliseconds: 10)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: Row(children: [SizedBox(width: 48, child: DrawingToolbar())])),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Let the 10ms debounce fire so nothing is pending at dispose.
  Future<void> settleSync(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  testWidgets('tool buttons drive activeDrawingToolProvider', (tester) async {
    await pump(tester, ws());
    await tester.tap(find.byKey(const Key('tool-tl')));
    await tester.pump();
    expect(container.read(activeDrawingToolProvider), DrawingToolType.trendline);
    await tester.tap(find.byKey(const Key('tool-fib')));
    await tester.pump();
    expect(container.read(activeDrawingToolProvider), DrawingToolType.fibonacci);
    await tester.tap(find.byKey(const Key('tool-none')));
    await tester.pump();
    expect(container.read(activeDrawingToolProvider), DrawingToolType.none);
  });

  testWidgets('indicator modal: add RSI (singleton), change period, apply to workspace', (tester) async {
    await pump(tester, ws());
    await tester.tap(find.byKey(const Key('tool-indicators')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('indicator-add-rsi')));
    await tester.pumpAndSettle();
    final rsiChip = tester.widget<ActionChip>(find.byKey(const Key('indicator-add-rsi')));
    expect(rsiChip.onPressed, isNull, reason: 'only one RSI pane');

    await tester.enterText(find.byKey(const Key('indicator-period-ema_20')), '50');
    await tester.tap(find.byKey(const Key('indicator-apply')));
    await tester.pumpAndSettle();
    await settleSync(tester);

    final inds = repo.workspace.indicators;
    expect(inds.map((i) => i.id), ['ema_20', 'rsi_14']);
    expect(inds.first.period, 50);
  });

  testWidgets('cancel leaves indicators untouched', (tester) async {
    await pump(tester, ws());
    await tester.tap(find.byKey(const Key('tool-indicators')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('indicator-remove-ema_20')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.workspace.indicators.single.id, 'ema_20');
  });

  testWidgets('clear drawings asks first and is disabled when there are none', (tester) async {
    await pump(tester, ws(drawings: const [
      DrawingObject(id: 'd1', type: DrawingToolType.horizontalLine, points: [DrawingPoint(1, 100)]),
    ]));
    await tester.tap(find.byKey(const Key('tool-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    await settleSync(tester);
    expect(repo.workspace.drawings, isEmpty);

    final clear = tester.widget<IconButton>(
      find.descendant(of: find.byKey(const Key('tool-clear')), matching: find.byType(IconButton)),
    );
    expect(clear.onPressed, isNull);
  });
}
