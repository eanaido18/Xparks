import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';

abstract interface class AlertRemoteDataSource {
  Future<List<PriceAlert>> fetchAll();
  Future<PriceAlert> insert(PriceAlert alert);

  /// `mark_alert_triggered(p_alert_id)`: true only for the first caller.
  Future<bool> markTriggered(String alertId);
  Future<void> delete(String alertId);
}

class SupabaseAlertRemoteDataSource implements AlertRemoteDataSource {
  SupabaseAlertRemoteDataSource(this._client);

  final SupabaseClient _client;
  static const table = 'price_alerts';
  static const _columns =
      'id, symbol, asset_class, condition, target_price, note, is_active, triggered_at, created_at';

  String get _userId {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthFailure('Not signed in');
    return user.id;
  }

  @override
  Future<List<PriceAlert>> fetchAll() async {
    final rows = await _client
        .from(table)
        .select(_columns)
        .eq('user_id', _userId)
        .order('created_at', ascending: false);
    return rows.map(AlertDto.fromRow).toList();
  }

  @override
  Future<PriceAlert> insert(PriceAlert alert) async {
    final row = await _client
        .from(table)
        .insert(AlertDto.toInsertRow(alert, _userId))
        .select(_columns)
        .single();
    return AlertDto.fromRow(row);
  }

  @override
  Future<bool> markTriggered(String alertId) async {
    final result = await _client.rpc<dynamic>(
      'mark_alert_triggered',
      params: {'p_alert_id': alertId},
    );
    return result == true;
  }

  @override
  Future<void> delete(String alertId) async {
    await _client.from(table).delete().eq('user_id', _userId).eq('id', alertId);
  }
}
