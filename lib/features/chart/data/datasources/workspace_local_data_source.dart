import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/features/chart/data/dto/workspace_dto.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';

/// Hive CE local storage wrapper for `guest_workspaces` or `user_workspaces`.
class WorkspaceLocalDataSource {
  WorkspaceLocalDataSource(
    this._box, {
    Box<String>? backupBox,
  }) : _backupBox = backupBox;

  final Box<String> _box;
  final Box<String>? _backupBox;

  ChartWorkspace? read(String symbol) {
    final raw = _box.get(symbol);
    if (raw == null || raw.isEmpty) return null;
    try {
      return WorkspaceDto.fromLocalEnvelope(raw).workspace;
    } catch (_) {
      return null;
    }
  }

  String getLastSyncedHash(String symbol) {
    final raw = _box.get(symbol);
    if (raw == null || raw.isEmpty) return '';
    try {
      return WorkspaceDto.fromLocalEnvelope(raw).lastSyncedHash;
    } catch (_) {
      return '';
    }
  }

  List<ChartWorkspace> readAll() {
    final list = <ChartWorkspace>[];
    for (final key in _box.keys) {
      final ws = read(key.toString());
      if (ws != null) list.add(ws);
    }
    return list;
  }

  List<ChartWorkspace> readDirty() =>
      readAll().where((ws) => ws.isDirty).toList();

  Future<void> write(
    ChartWorkspace workspace, {
    String? lastSyncedHash,
  }) {
    final existingLastSync =
        lastSyncedHash ?? getLastSyncedHash(workspace.symbol);
    return _box.put(
      workspace.symbol,
      WorkspaceDto.toLocalEnvelope(
        workspace,
        lastSyncedHash: existingLastSync,
      ),
    );
  }

  Future<void> saveBackup(String symbol, ChartWorkspace workspace) async {
    final backup = _backupBox;
    if (backup == null) return;
    await backup.put(
      'workspace_backup:$symbol',
      WorkspaceDto.toLocalEnvelope(workspace),
    );
  }

  Future<void> clear() => _box.clear();
}
