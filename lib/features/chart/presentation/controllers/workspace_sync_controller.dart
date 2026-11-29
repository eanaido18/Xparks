import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/core/utils/debouncer.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/chart/data/datasources/workspace_local_data_source.dart';
import 'package:xparks/features/chart/data/datasources/workspace_remote_data_source.dart';
import 'package:xparks/features/chart/data/dto/canonical_json.dart';
import 'package:xparks/features/chart/data/repositories/workspace_repository_impl.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

final workspaceSaveDebounceDurationProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: QuotaLimits.workspaceSaveDebounceMs),
);

final workspaceRepositoryProvider = Provider<WorkspaceRepository>((ref) {
  final isGuest = ref.watch(isGuestProvider);
  final guestBox = Hive.box<String>(HiveBoxes.guestWorkspaces);
  final userBox = Hive.box<String>(HiveBoxes.userWorkspaces);
  final backupBox = Hive.box<String>(HiveBoxes.guestBackup);

  final remote = !isGuest && AppBootstrap.isSupabaseReady
      ? SupabaseWorkspaceRemoteDataSource(Supabase.instance.client)
      : null;

  return WorkspaceRepositoryImpl(
    guestLocal: WorkspaceLocalDataSource(guestBox, backupBox: backupBox),
    userLocal: WorkspaceLocalDataSource(userBox, backupBox: backupBox),
    remote: remote,
    isGuest: isGuest,
    currentUserId: () => AppBootstrap.isSupabaseReady
        ? Supabase.instance.client.auth.currentUser?.id
        : null,
  );
});

/// Public contract (API_CONTRACTS.md §5): Manages active symbol workspace,
/// instant local Hive persistence, and 2-second debounced cloud JSONB sync.
final activeWorkspaceProvider =
    AsyncNotifierProvider<WorkspaceSyncController, ChartWorkspace>(
  WorkspaceSyncController.new,
);

class WorkspaceSyncController extends AsyncNotifier<ChartWorkspace> {
  Debouncer? _debouncer;
  ChartWorkspace? _pendingWorkspace;
  bool _syncDirtyChecked = false;
  bool _syncInFlight = false;

  @override
  Future<ChartWorkspace> build() async {
    final symbol = ref.watch(activeSymbolProvider);
    final isGuest = ref.watch(isGuestProvider);
    final repo = ref.watch(workspaceRepositoryProvider);
    final delay = ref.watch(workspaceSaveDebounceDurationProvider);

    final debouncer = Debouncer(delay: delay);
    _debouncer = debouncer;

    ref.onDispose(() {
      debouncer.dispose();
      final pending = _pendingWorkspace;
      _pendingWorkspace = null;
      if (pending != null) {
        unawaited(
          repo.syncToCloudIfChanged(pending).catchError((_) => pending),
        );
      }
    });

    if (!isGuest && !_syncDirtyChecked) {
      _syncDirtyChecked = true;
      unawaited(repo.syncDirtyWorkspaces().catchError((_) {}));
    } else if (isGuest) {
      _syncDirtyChecked = false;
    }

    return repo.loadWorkspace(symbol);
  }

  Future<void> setChartType(ChartSeriesType chartType) async {
    final current = state.value;
    if (current == null || current.chartType == chartType) return;
    await _applyLocalAndScheduleSync(current.copyWith(chartType: chartType));
  }

  Future<void> setTimeframe(Timeframe timeframe) async {
    final current = state.value;
    if (current == null || current.timeframe == timeframe) return;
    await _applyLocalAndScheduleSync(current.copyWith(timeframe: timeframe));
  }

  Future<void> addDrawing(DrawingObject drawing) async {
    final current = state.value;
    if (current == null) return;
    final nextDrawings = [
      for (final d in current.drawings)
        if (d.id != drawing.id) d,
      drawing,
    ];
    await _applyLocalAndScheduleSync(current.copyWith(drawings: nextDrawings));
  }

  Future<void> updateDrawing(DrawingObject drawing) => addDrawing(drawing);

  Future<void> removeDrawing(String drawingId) async {
    final current = state.value;
    if (current == null) return;
    final nextDrawings =
        current.drawings.where((d) => d.id != drawingId).toList();
    await _applyLocalAndScheduleSync(current.copyWith(drawings: nextDrawings));
  }

  Future<void> clearDrawings() async {
    final current = state.value;
    if (current == null || current.drawings.isEmpty) return;
    await _applyLocalAndScheduleSync(current.copyWith(drawings: const []));
  }

  Future<void> setIndicators(List<IndicatorConfig> indicators) async {
    final current = state.value;
    if (current == null) return;
    await _applyLocalAndScheduleSync(current.copyWith(indicators: indicators));
  }

  Future<void> toggleIndicator(String id) async {
    final current = state.value;
    if (current == null) return;
    final next = [
      for (final ind in current.indicators)
        if (ind.id == id)
          IndicatorConfig(
            id: ind.id,
            type: ind.type,
            period: ind.period,
            stdDev: ind.stdDev,
            colorHex: ind.colorHex,
            visible: !ind.visible,
          )
        else
          ind,
    ];
    await setIndicators(next);
  }

  /// Flushes any pending 2s debounced save immediately (symbol switch / pause / dispose).
  Future<void> flushPendingSync() async {
    _debouncer?.cancel();
    final pending = _pendingWorkspace;
    if (pending != null && ref.mounted) {
      await _performCloudSync(pending, ref.read(workspaceRepositoryProvider));
    }
  }

  Future<void> _applyLocalAndScheduleSync(ChartWorkspace nextRaw) async {
    final repo = ref.read(workspaceRepositoryProvider);
    final hash = CanonicalJson.hashWorkspace(nextRaw);
    final next = nextRaw.copyWith(
      payloadHash: hash,
      isDirty: true,
      updatedAt: DateTime.now().toUtc(),
    );

    await repo.saveLocalImmediate(next);
    if (!ref.mounted) return;
    state = AsyncData(next);
    _pendingWorkspace = next;

    _debouncer?.run(() {
      final target = _pendingWorkspace;
      if (target != null && ref.mounted) {
        unawaited(_performCloudSync(target, repo));
      }
    });
  }

  Future<void> _performCloudSync(
    ChartWorkspace target,
    WorkspaceRepository repo,
  ) async {
    if (_syncInFlight) {
      _pendingWorkspace = target;
      return;
    }
    _syncInFlight = true;
    final targetHash = target.payloadHash;
    if (_pendingWorkspace?.payloadHash == targetHash) {
      _pendingWorkspace = null;
    }
    try {
      final synced = await repo.syncToCloudIfChanged(target);
      if (!ref.mounted) return;
      final current = state.value;
      if (current == null || current.symbol != synced.symbol) return;

      if (current.payloadHash == targetHash) {
        state = AsyncData(synced);
      } else {
        // Newer edit happened while sync(target) was in flight: preserve it,
        // carry forward the new server version, and keep isDirty = true.
        final carried = current.copyWith(
          version: synced.version,
          isDirty: true,
        );
        state = AsyncData(carried);
        if (_pendingWorkspace != null &&
            _pendingWorkspace!.symbol == carried.symbol) {
          _pendingWorkspace = carried;
        }
      }
    } catch (_) {
      // Keeps local isDirty = true so syncDirtyWorkspaces retries on next launch.
    } finally {
      _syncInFlight = false;
      final nextPending = _pendingWorkspace;
      if (nextPending != null &&
          nextPending.symbol == target.symbol &&
          !(_debouncer?.hasPending ?? false) &&
          ref.mounted) {
        unawaited(_performCloudSync(nextPending, repo));
      }
    }
  }
}
