import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/chart/data/dto/workspace_dto.dart';
import 'package:xparks/features/chart/domain/entities/chart_workspace.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';

abstract interface class WorkspaceRemoteDataSource {
  Future<ChartWorkspace?> fetchBySymbol(String symbol);

  /// Calls `save_workspace(p_symbol, p_asset_class, p_payload, p_hash, p_expected_version)`.
  Future<int> saveWorkspace({
    required String symbol,
    required AssetClass assetClass,
    required Map<String, dynamic> payload,
    required String hash,
    required int expectedVersion,
  });
}

class SupabaseWorkspaceRemoteDataSource implements WorkspaceRemoteDataSource {
  SupabaseWorkspaceRemoteDataSource(this._client);

  final SupabaseClient _client;

  String get _userId {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthFailure('Not signed in');
    return user.id;
  }

  @override
  Future<ChartWorkspace?> fetchBySymbol(String symbol) async {
    final row = await _client
        .from('chart_workspaces')
        .select(
          'symbol, asset_class, timeframe, chart_type, drawings, indicators, payload_hash, version, updated_at',
        )
        .eq('user_id', _userId)
        .eq('symbol', symbol)
        .maybeSingle();

    if (row == null) return null;
    return WorkspaceDto.fromSupabaseRow(row);
  }

  @override
  Future<int> saveWorkspace({
    required String symbol,
    required AssetClass assetClass,
    required Map<String, dynamic> payload,
    required String hash,
    required int expectedVersion,
  }) async {
    final result = await _client.rpc<dynamic>(
      'save_workspace',
      params: {
        'p_symbol': symbol,
        'p_asset_class': assetClass.name,
        'p_payload': payload,
        'p_hash': hash,
        'p_expected_version': expectedVersion,
      },
    );
    return (result as num).toInt();
  }
}
