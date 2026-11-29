import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/chart/data/datasources/workspace_local_data_source.dart';
import 'package:xparks/features/chart/data/datasources/workspace_remote_data_source.dart';
import 'package:xparks/features/chart/data/dto/canonical_json.dart';
import 'package:xparks/features/chart/data/dto/workspace_dto.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/chart/domain/repositories/workspace_repository.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Workspace repository supporting instant local Hive saves (Guest & offline)
/// plus delta-hashed optimistic cloud sync via `save_workspace` RPC.
class WorkspaceRepositoryImpl implements WorkspaceRepository {
  WorkspaceRepositoryImpl({
    required WorkspaceLocalDataSource guestLocal,
    required WorkspaceLocalDataSource userLocal,
    WorkspaceRemoteDataSource? remote,
    required bool isGuest,
    String? Function()? currentUserId,
    DateTime Function()? clock,
  })  : _guestLocal = guestLocal,
        _userLocal = userLocal,
        _remote = remote,
        _isGuest = isGuest,
        _currentUserId = currentUserId,
        _clock = clock ?? DateTime.now;

  final WorkspaceLocalDataSource _guestLocal;
  final WorkspaceLocalDataSource _userLocal;
  final WorkspaceRemoteDataSource? _remote;
  final bool _isGuest;
  final String? Function()? _currentUserId;
  final DateTime Function() _clock;

  bool get _canUseCloud => !_isGuest && _remote != null;
  WorkspaceLocalDataSource get _activeLocal =>
      _canUseCloud ? _userLocal : _guestLocal;

  ChartWorkspace defaultWorkspace(MarketSymbol symbol) {
    final raw = ChartWorkspace(
      symbol: symbol.symbol,
      assetClass: symbol.assetClass,
      timeframe: symbol.assetClass == AssetClass.crypto
          ? Timeframe.h1
          : Timeframe.d1,
      chartType: ChartSeriesType.candlestick,
      drawings: const [],
      indicators: const [
        IndicatorConfig(
          id: 'ema_20',
          type: IndicatorType.ema,
          period: 20,
          colorHex: '#FF9800',
          visible: true,
        ),
        IndicatorConfig(
          id: 'vol_1',
          type: IndicatorType.volume,
          period: 1,
          colorHex: '#26A69A',
          visible: true,
        ),
      ],
      payloadHash: '',
      version: 0,
      isDirty: false,
      updatedAt: _clock().toUtc(),
    );
    return raw.copyWith(payloadHash: CanonicalJson.hashWorkspace(raw));
  }

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  @override
  Future<ChartWorkspace> loadWorkspace(MarketSymbol symbol) async {
    final local = _activeLocal.read(symbol.symbol);
    if (!_canUseCloud) {
      return local ?? defaultWorkspace(symbol);
    }

    // Preserve un-synced local edits first; syncDirtyWorkspaces will flush them.
    if (local != null && local.isDirty) {
      return local;
    }

    try {
      final remote = await _guard(() => _remote!.fetchBySymbol(symbol.symbol));
      if (remote == null) {
        return local ?? defaultWorkspace(symbol);
      }
      await _userLocal.write(remote, lastSyncedHash: remote.payloadHash);
      return remote;
    } on Failure catch (f) {
      if (f is AuthFailure) rethrow;
      if (local != null) return local;
      return defaultWorkspace(symbol);
    }
  }

  @override
  Future<void> saveLocalImmediate(ChartWorkspace workspace) async {
    final hash = CanonicalJson.hashWorkspace(workspace);
    final updated = workspace.copyWith(
      payloadHash: hash,
      isDirty: true,
      updatedAt: _clock().toUtc(),
    );
    WorkspaceDto.validateSizeCap(updated);
    await _activeLocal.write(updated);
  }

  Future<void> _persistAfterSync({
    required String symbol,
    required String sentHash,
    required ChartWorkspace synced,
    String? startUserId,
  }) async {
    // Sign-out guard: ignore an in-flight sync finishing after session reset.
    if (_currentUserId != null && _currentUserId() != startUserId) {
      return;
    }
    final currentLocal = _userLocal.read(symbol);
    if (currentLocal != null &&
        currentLocal.isDirty &&
        CanonicalJson.hashWorkspace(currentLocal) != sentHash) {
      // A newer local edit occurred while cloud sync was in flight: preserve it
      // and carry forward the server version while keeping isDirty = true.
      await _userLocal.write(
        currentLocal.copyWith(version: synced.version, isDirty: true),
        lastSyncedHash: synced.payloadHash,
      );
      return;
    }
    await _userLocal.write(synced, lastSyncedHash: synced.payloadHash);
  }

  @override
  Future<ChartWorkspace> syncToCloudIfChanged(ChartWorkspace workspace) async {
    final hash = CanonicalJson.hashWorkspace(workspace);
    final normalized = workspace.copyWith(payloadHash: hash);
    WorkspaceDto.validateSizeCap(normalized);

    if (!_canUseCloud) return normalized;

    final startUserId = _currentUserId?.call();
    final lastSyncedHash = _userLocal.getLastSyncedHash(normalized.symbol);
    if (!normalized.isDirty && (hash == lastSyncedHash || normalized.version == 0)) {
      return normalized;
    }

    try {
      final newVer = await _guard(
        () => _remote!.saveWorkspace(
          symbol: normalized.symbol,
          assetClass: normalized.assetClass,
          payload: WorkspaceDto.toRpcPayload(normalized),
          hash: hash,
          expectedVersion: normalized.version,
        ),
      );
      final synced = normalized.copyWith(
        version: newVer,
        isDirty: false,
        updatedAt: _clock().toUtc(),
      );
      await _persistAfterSync(
        symbol: normalized.symbol,
        sentHash: hash,
        synced: synced,
        startUserId: startUserId,
      );
      return synced;
    } on VersionConflictFailure {
      final remote =
          await _guard(() => _remote!.fetchBySymbol(normalized.symbol));
      if (remote == null) {
        // Row was deleted remotely; retry once as a fresh insert (expectedVersion: 0).
        final newVer = await _guard(
          () => _remote!.saveWorkspace(
            symbol: normalized.symbol,
            assetClass: normalized.assetClass,
            payload: WorkspaceDto.toRpcPayload(normalized),
            hash: hash,
            expectedVersion: 0,
          ),
        );
        final synced = normalized.copyWith(
          version: newVer,
          isDirty: false,
          updatedAt: _clock().toUtc(),
        );
        await _persistAfterSync(
          symbol: normalized.symbol,
          sentHash: hash,
          synced: synced,
          startUserId: startUserId,
        );
        return synced;
      }

      final outcome = WorkspaceMergeOps.merge(
        local: normalized,
        remote: remote,
      );
      if (outcome.exceedsCap) {
        throw const ValidationFailure(
          'Merged workspace exceeds 256 KB free-tier limit',
        );
      }
      final merged = outcome.merged;
      final newVer = await _guard(
        () => _remote!.saveWorkspace(
          symbol: merged.symbol,
          assetClass: merged.assetClass,
          payload: WorkspaceDto.toRpcPayload(merged),
          hash: merged.payloadHash,
          expectedVersion: remote.version,
        ),
      );
      final synced = merged.copyWith(
        version: newVer,
        isDirty: false,
        updatedAt: _clock().toUtc(),
      );
      await _persistAfterSync(
        symbol: normalized.symbol,
        sentHash: hash,
        synced: synced,
        startUserId: startUserId,
      );
      return synced;
    }
  }

  @override
  Future<void> syncDirtyWorkspaces() async {
    if (!_canUseCloud) return;
    final dirty = _userLocal.readDirty();
    for (final ws in dirty) {
      await syncToCloudIfChanged(ws);
    }
  }

  @override
  Future<List<String>> migrateGuestToCloud() async {
    if (!_canUseCloud) {
      throw const AuthFailure('Sign in to migrate guest workspaces');
    }

    final guestList = _guestLocal.readAll();
    if (guestList.isEmpty) return const [];

    final keptInBackup = <String>[];

    for (final guest in guestList) {
      final remote = await _guard(() => _remote!.fetchBySymbol(guest.symbol));

      if (remote == null) {
        if (WorkspaceDto.exceedsJsonCap(guest)) {
          await _guestLocal.saveBackup(guest.symbol, guest);
          keptInBackup.add(guest.symbol);
          continue;
        }
        final hash = CanonicalJson.hashWorkspace(guest);
        final ver = await _guard(
          () => _remote!.saveWorkspace(
            symbol: guest.symbol,
            assetClass: guest.assetClass,
            payload: WorkspaceDto.toRpcPayload(guest),
            hash: hash,
            expectedVersion: 0,
          ),
        );
        final synced = guest.copyWith(
          payloadHash: hash,
          version: ver,
          isDirty: false,
        );
        await _userLocal.write(synced, lastSyncedHash: hash);
      } else {
        final outcome = WorkspaceMergeOps.merge(
          local: guest,
          remote: remote,
          keepRemoteMeta: true, // keep cloud timeframe & chartType
        );
        if (outcome.exceedsCap) {
          await _guestLocal.saveBackup(guest.symbol, guest);
          await _userLocal.write(remote, lastSyncedHash: remote.payloadHash);
          keptInBackup.add(guest.symbol);
          continue;
        }
        final merged = outcome.merged;
        final ver = await _guard(
          () => _remote!.saveWorkspace(
            symbol: merged.symbol,
            assetClass: merged.assetClass,
            payload: WorkspaceDto.toRpcPayload(merged),
            hash: merged.payloadHash,
            expectedVersion: remote.version,
          ),
        );
        final synced = merged.copyWith(version: ver, isDirty: false);
        await _userLocal.write(synced, lastSyncedHash: synced.payloadHash);
      }
    }

    await _guestLocal.clear();
    return keptInBackup;
  }
}
