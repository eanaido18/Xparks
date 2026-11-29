import 'dart:convert';

import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/chart/data/dto/canonical_json.dart';
import 'package:xparks/features/chart/domain/entities/chart_series_type.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/chart/domain/entities/drawing_object.dart';
import 'package:xparks/features/chart/domain/entities/drawing_point.dart';
import 'package:xparks/features/chart/domain/entities/drawing_tool_type.dart';
import 'package:xparks/features/chart/domain/entities/indicator_config.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Compact JSONB & Hive envelope serializer for [ChartWorkspace].
abstract final class WorkspaceDto {
  static Map<String, dynamic> drawingToCompact(DrawingObject d) => {
        'id': d.id,
        't': d.type.code,
        'p': [
          for (final pt in d.points) [pt.timeSec, pt.price],
        ],
        'c': d.colorHex.toUpperCase(),
        'w': d.lineWidth,
      };

  static DrawingObject drawingFromCompact(Map<String, dynamic> map) {
    final rawPts = map['p'] as List<dynamic>? ?? const [];
    return DrawingObject(
      id: map['id'].toString(),
      type: DrawingToolType.fromCode(map['t']?.toString() ?? 'none'),
      points: [
        for (final pt in rawPts)
          if (pt is List && pt.length >= 2)
            DrawingPoint((pt[0] as num).toInt(), (pt[1] as num).toDouble()),
      ],
      colorHex: (map['c']?.toString() ?? '#2962FF').toUpperCase(),
      lineWidth: (map['w'] as num?)?.toDouble() ?? 1.5,
    );
  }

  static Map<String, dynamic> indicatorToCompact(IndicatorConfig ind) => {
        'id': ind.id,
        'type': ind.type.name,
        'period': ind.period,
        'sd': ind.stdDev,
        'c': ind.colorHex.toUpperCase(),
        'v': ind.visible,
      };

  static IndicatorConfig indicatorFromCompact(Map<String, dynamic> map) {
    final typeName = map['type']?.toString() ?? 'ema';
    final type = IndicatorType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => IndicatorType.ema,
    );
    return IndicatorConfig(
      id: map['id'].toString(),
      type: type,
      period: (map['period'] as num?)?.toInt() ?? 20,
      stdDev: (map['sd'] as num?)?.toDouble() ?? 2.0,
      colorHex: (map['c']?.toString() ?? '#FF9800').toUpperCase(),
      visible: map['v'] as bool? ?? true,
    );
  }

  /// Payload passed to `save_workspace` RPC (`API_CONTRACTS.md` §3.3).
  static Map<String, dynamic> toRpcPayload(ChartWorkspace ws) => {
        'tf': ws.timeframe.label,
        'ct': ws.chartType.name,
        'd': [for (final d in ws.drawings) drawingToCompact(d)],
        'i': [for (final ind in ws.indicators) indicatorToCompact(ind)],
      };

  static ChartWorkspace fromSupabaseRow(Map<String, dynamic> row) {
    final rawDrawings = row['drawings'] as List<dynamic>? ?? const [];
    final rawIndicators = row['indicators'] as List<dynamic>? ?? const [];
    final tf = Timeframe.fromLabel(row['timeframe']?.toString() ?? '1H');
    final ctName = row['chart_type']?.toString() ?? 'candlestick';
    final ct = ChartSeriesType.values.firstWhere(
      (e) => e.name == ctName,
      orElse: () => ChartSeriesType.candlestick,
    );
    final acName = row['asset_class']?.toString() ?? 'crypto';
    final ac = AssetClass.values.firstWhere(
      (e) => e.name == acName,
      orElse: () => AssetClass.crypto,
    );

    final ws = ChartWorkspace(
      symbol: row['symbol'].toString(),
      assetClass: ac,
      timeframe: tf,
      chartType: ct,
      drawings: [
        for (final d in rawDrawings)
          if (d is Map<String, dynamic>) drawingFromCompact(d),
      ],
      indicators: [
        for (final ind in rawIndicators)
          if (ind is Map<String, dynamic>) indicatorFromCompact(ind),
      ],
      payloadHash: row['payload_hash']?.toString() ?? '',
      version: (row['version'] as num?)?.toInt() ?? 1,
      isDirty: false,
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
    );
    return ws.copyWith(payloadHash: CanonicalJson.hashWorkspace(ws));
  }

  static String toLocalEnvelope(
    ChartWorkspace ws, {
    String? lastSyncedHash,
  }) {
    return jsonEncode({
      'symbol': ws.symbol,
      'assetClass': ws.assetClass.name,
      'payload': toRpcPayload(ws),
      'payloadHash': ws.payloadHash,
      'lastSyncedHash': lastSyncedHash ?? '',
      'version': ws.version,
      'isDirty': ws.isDirty,
      'updatedAt': ws.updatedAt.toUtc().toIso8601String(),
    });
  }

  static ({ChartWorkspace workspace, String lastSyncedHash}) fromLocalEnvelope(
    String raw,
  ) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final payload = map['payload'] as Map<String, dynamic>? ?? const {};
    final rawD = payload['d'] as List<dynamic>? ?? const [];
    final rawI = payload['i'] as List<dynamic>? ?? const [];

    final tf = Timeframe.fromLabel(payload['tf']?.toString() ?? '1H');
    final ctName = payload['ct']?.toString() ?? 'candlestick';
    final ct = ChartSeriesType.values.firstWhere(
      (e) => e.name == ctName,
      orElse: () => ChartSeriesType.candlestick,
    );
    final acName = map['assetClass']?.toString() ?? 'crypto';
    final ac = AssetClass.values.firstWhere(
      (e) => e.name == acName,
      orElse: () => AssetClass.crypto,
    );

    final ws = ChartWorkspace(
      symbol: map['symbol'].toString(),
      assetClass: ac,
      timeframe: tf,
      chartType: ct,
      drawings: [
        for (final d in rawD)
          if (d is Map<String, dynamic>) drawingFromCompact(d),
      ],
      indicators: [
        for (final ind in rawI)
          if (ind is Map<String, dynamic>) indicatorFromCompact(ind),
      ],
      payloadHash: map['payloadHash']?.toString() ?? '',
      version: (map['version'] as num?)?.toInt() ?? 0,
      isDirty: map['isDirty'] as bool? ?? false,
      updatedAt:
          DateTime.tryParse(map['updatedAt']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
    );

    final hash = ws.payloadHash.isEmpty
        ? CanonicalJson.hashWorkspace(ws)
        : ws.payloadHash;

    return (
      workspace: ws.copyWith(payloadHash: hash),
      lastSyncedHash: map['lastSyncedHash']?.toString() ?? '',
    );
  }

  static bool exceedsJsonCap(ChartWorkspace ws) {
    final payload = toRpcPayload(ws);
    final dBytes = utf8.encode(jsonEncode(payload['d'])).length;
    final iBytes = utf8.encode(jsonEncode(payload['i'])).length;
    return dBytes > QuotaLimits.maxWorkspaceJsonBytes ||
        iBytes > QuotaLimits.maxWorkspaceJsonBytes;
  }

  static void validateSizeCap(ChartWorkspace ws) {
    if (exceedsJsonCap(ws)) {
      throw const ValidationFailure(
        'Workspace drawings/indicators exceed 256 KB free-tier limit',
      );
    }
  }
}

/// Deterministic conflict & guest->cloud merge rules (API_CONTRACTS.md §3.2).
abstract final class WorkspaceMergeOps {
  static ({ChartWorkspace merged, bool exceedsCap}) merge({
    required ChartWorkspace local,
    required ChartWorkspace remote,
    bool keepRemoteMeta = false,
  }) {
    final drawingsById = <String, DrawingObject>{
      for (final d in remote.drawings) d.id: d,
      for (final d in local.drawings) d.id: d, // local wins on same id
    };

    final indicatorsById = <String, IndicatorConfig>{
      for (final ind in remote.indicators) ind.id: ind,
      for (final ind in local.indicators) ind.id: ind,
    };

    final mergedRaw = ChartWorkspace(
      symbol: remote.symbol,
      assetClass: remote.assetClass,
      timeframe: keepRemoteMeta ? remote.timeframe : local.timeframe,
      chartType: keepRemoteMeta ? remote.chartType : local.chartType,
      drawings: drawingsById.values.toList(),
      indicators: indicatorsById.values.toList(),
      payloadHash: '',
      version: remote.version,
      isDirty: true,
      updatedAt: DateTime.now().toUtc(),
    );

    final merged = mergedRaw.copyWith(
      payloadHash: CanonicalJson.hashWorkspace(mergedRaw),
    );

    return (
      merged: merged,
      exceedsCap: WorkspaceDto.exceedsJsonCap(merged),
    );
  }
}
