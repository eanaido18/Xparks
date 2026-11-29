import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/data/datasources/workspace_local_data_source.dart';
import 'package:xparks/features/chart/data/datasources/workspace_remote_data_source.dart';
import 'package:xparks/features/chart/data/dto/canonical_json.dart';
import 'package:xparks/features/chart/data/repositories/workspace_repository_impl.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/drawing_point.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/presentation/controllers/workspace_sync_controller.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

class _MockRemoteDs extends Mock implements WorkspaceRemoteDataSource {}

void main() {
  late Directory tempDir;
  late Box<String> guestBox;
  late Box<String> userBox;
  late Box<String> backupBox;
  late _MockRemoteDs mockRemote;

  const btc = MarketSymbol(
    symbol: 'BTCUSDT',
    displayName: 'BTC / USDT',
    assetClass: AssetClass.crypto,
    exchange: 'BINANCE',
  );

  setUpAll(() {
    registerFallbackValue(AssetClass.crypto);
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('xparks_ws_sync_');
    Hive.init(tempDir.path);
    guestBox = await Hive.openBox<String>('guest_workspaces');
    userBox = await Hive.openBox<String>('user_workspaces');
    backupBox = await Hive.openBox<String>('guest_backup');
    mockRemote = _MockRemoteDs();
  });

  tearDown(() async {
    await guestBox.close();
    await userBox.close();
    await backupBox.close();
    await Hive.deleteFromDisk();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('debounces rapid drawing edits into 1 cloud write and supports immediate flush', () async {
    when(() => mockRemote.fetchBySymbol('BTCUSDT')).thenAnswer((_) async => null);
    when(
      () => mockRemote.saveWorkspace(
        symbol: any(named: 'symbol'),
        assetClass: any(named: 'assetClass'),
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    ).thenAnswer((_) async => 1);

    final repo = WorkspaceRepositoryImpl(
      guestLocal: WorkspaceLocalDataSource(guestBox, backupBox: backupBox),
      userLocal: WorkspaceLocalDataSource(userBox, backupBox: backupBox),
      remote: mockRemote,
      isGuest: false,
    );

    final container = ProviderContainer(
      overrides: [
        isGuestProvider.overrideWithValue(false),
        workspaceRepositoryProvider.overrideWithValue(repo),
        workspaceSaveDebounceDurationProvider.overrideWithValue(
          const Duration(milliseconds: 60),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(activeWorkspaceProvider.future);
    final ctrl = container.read(activeWorkspaceProvider.notifier);

    // 3 rapid edits collapse into 1 cloud write
    await ctrl.addDrawing(const DrawingObject(
      id: 'd1',
      type: DrawingToolType.horizontalLine,
      points: [DrawingPoint(1700000000, 90000)],
    ));
    await ctrl.addDrawing(const DrawingObject(
      id: 'd2',
      type: DrawingToolType.horizontalLine,
      points: [DrawingPoint(1700000000, 91000)],
    ));
    await ctrl.addDrawing(const DrawingObject(
      id: 'd3',
      type: DrawingToolType.horizontalLine,
      points: [DrawingPoint(1700000000, 92000)],
    ));

    // No cloud write yet during debounce window
    verifyNever(
      () => mockRemote.saveWorkspace(
        symbol: any(named: 'symbol'),
        assetClass: any(named: 'assetClass'),
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: any(named: 'expectedVersion'),
      ),
    );

    await Future<void>.delayed(const Duration(milliseconds: 100));
    verify(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 0,
      ),
    ).called(1);

    // Identical hash skips cloud write completely
    final synced = container.read(activeWorkspaceProvider).requireValue;
    expect(synced.isDirty, isFalse);
    expect(synced.version, 1);
    verify(() => mockRemote.fetchBySymbol('BTCUSDT')).called(1);
    await repo.syncToCloudIfChanged(synced);
    verifyNoMoreInteractions(mockRemote);

    // New edit + immediate flush bypasses debounce
    await ctrl.addDrawing(const DrawingObject(
      id: 'd4',
      type: DrawingToolType.horizontalLine,
      points: [DrawingPoint(1700000000, 93000)],
    ));
    await ctrl.flushPendingSync();
    verify(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 1,
      ),
    ).called(1);
  });

  test('resolves VersionConflictFailure via union-by-id merge and retries once', () async {
    final remoteRaw = ChartWorkspace(
      symbol: 'BTCUSDT',
      assetClass: AssetClass.crypto,
      timeframe: Timeframe.h1,
      chartType: ChartSeriesType.candlestick,
      drawings: const [
        DrawingObject(
          id: 'remote_d1',
          type: DrawingToolType.horizontalLine,
          points: [DrawingPoint(1700000000, 88000)],
        ),
        DrawingObject(
          id: 'shared_d',
          type: DrawingToolType.horizontalLine,
          points: [DrawingPoint(1700000000, 89000)],
        ),
      ],
      indicators: const [],
      payloadHash: '',
      version: 3,
      updatedAt: DateTime.utc(2026, 11, 29),
    );
    final remoteWs =
        remoteRaw.copyWith(payloadHash: CanonicalJson.hashWorkspace(remoteRaw));

    final repo = WorkspaceRepositoryImpl(
      guestLocal: WorkspaceLocalDataSource(guestBox, backupBox: backupBox),
      userLocal: WorkspaceLocalDataSource(userBox, backupBox: backupBox),
      remote: mockRemote,
      isGuest: false,
    );

    final localRaw = remoteWs.copyWith(
      version: 2,
      isDirty: true,
      drawings: const [
        DrawingObject(
          id: 'shared_d',
          type: DrawingToolType.horizontalLine,
          points: [DrawingPoint(1700000000, 95000)], // local wins on same id
        ),
      ],
    );

    when(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 2,
      ),
    ).thenThrow(const VersionConflictFailure());

    when(() => mockRemote.fetchBySymbol('BTCUSDT'))
        .thenAnswer((_) async => remoteWs);

    when(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 3,
      ),
    ).thenAnswer((_) async => 4);

    final resolved = await repo.syncToCloudIfChanged(localRaw);
    expect(resolved.version, 4);
    expect(resolved.isDirty, isFalse);
    expect(resolved.drawings.map((d) => d.id), containsAll(['remote_d1', 'shared_d']));
    final shared = resolved.drawings.firstWhere((d) => d.id == 'shared_d');
    expect(shared.points.first.price, 95000);
  });

  test('syncDirtyWorkspaces flushes pending Hive workspaces and migrateGuestToCloud backs up >256KB', () async {
    final repo = WorkspaceRepositoryImpl(
      guestLocal: WorkspaceLocalDataSource(guestBox, backupBox: backupBox),
      userLocal: WorkspaceLocalDataSource(userBox, backupBox: backupBox),
      remote: mockRemote,
      isGuest: false,
    );

    final guestLocal = WorkspaceLocalDataSource(guestBox, backupBox: backupBox);
    // Create oversized guest workspace (> 256 KB) for ETHUSDT
    final hugeDrawings = [
      for (var i = 0; i < 4500; i++)
        DrawingObject(
          id: 'huge_$i',
          type: DrawingToolType.horizontalLine,
          points: [DrawingPoint(1700000000 + i, 3500.0 + i)],
        ),
    ];
    final ethRaw = ChartWorkspace(
      symbol: 'ETHUSDT',
      assetClass: AssetClass.crypto,
      timeframe: Timeframe.h4,
      chartType: ChartSeriesType.line,
      drawings: hugeDrawings,
      indicators: const [],
      payloadHash: '',
      isDirty: true,
      updatedAt: DateTime.utc(2026, 11, 29),
    );
    await guestLocal.write(
      ethRaw.copyWith(payloadHash: CanonicalJson.hashWorkspace(ethRaw)),
    );

    // Small guest workspace for BTCUSDT
    final btcGuest = repo.defaultWorkspace(btc).copyWith(
      timeframe: Timeframe.m15,
      drawings: const [
        DrawingObject(
          id: 'g1',
          type: DrawingToolType.horizontalLine,
          points: [DrawingPoint(1700000000, 91000)],
        ),
      ],
    );
    await guestLocal.write(btcGuest);

    when(() => mockRemote.fetchBySymbol('ETHUSDT')).thenAnswer((_) async => null);
    when(() => mockRemote.fetchBySymbol('BTCUSDT')).thenAnswer((_) async => null);
    when(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 0,
      ),
    ).thenAnswer((_) async => 1);

    final keptInBackup = await repo.migrateGuestToCloud();
    expect(keptInBackup, ['ETHUSDT']);
    expect(backupBox.get('workspace_backup:ETHUSDT'), isNotNull);
    expect(guestBox.isEmpty, isTrue);

    // Dirty user workspace flush
    final userLocal = WorkspaceLocalDataSource(userBox, backupBox: backupBox);
    final dirtyUserWs = repo.defaultWorkspace(btc).copyWith(
      version: 1,
      isDirty: true,
      chartType: ChartSeriesType.area,
    );
    await userLocal.write(dirtyUserWs);
    when(
      () => mockRemote.saveWorkspace(
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        payload: any(named: 'payload'),
        hash: any(named: 'hash'),
        expectedVersion: 1,
      ),
    ).thenAnswer((_) async => 2);

    await repo.syncDirtyWorkspaces();
    expect(userLocal.read('BTCUSDT')?.isDirty, isFalse);
    expect(userLocal.read('BTCUSDT')?.version, 2);
  });
}
