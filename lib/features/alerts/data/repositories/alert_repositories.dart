import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/core/errors/error_mapper.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/alerts/data/datasources/alert_local_data_source.dart';
import 'package:xparks/features/alerts/data/datasources/alert_remote_data_source.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/domain/repositories/alert_repository.dart';

const alertQuotaFailure = QuotaExceededFailure(
  QuotaLimits.maxActiveAlertsFreeTier,
  'Active alerts limit reached (max 20 on Free Tier)',
);

int activeCount(Iterable<PriceAlert> alerts) => alerts.where((a) => a.isActive).length;

void _validate(PriceAlert alert) {
  if (!alert.targetPrice.isFinite || alert.targetPrice <= 0) {
    throw const ValidationFailure('Target price must be a positive number');
  }
}

/// Guest Mode alerts in Hive `guest_alerts` (not migrated to cloud).
class GuestAlertRepository implements AlertRepository {
  GuestAlertRepository(this._local, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final AlertLocalDataSource _local;
  final DateTime Function() _clock;
  int _seq = 0;

  @override
  Future<List<PriceAlert>> getAlerts({bool activeOnly = false}) async {
    final all = _local.read();
    return activeOnly ? all.where((a) => a.isActive).toList() : all;
  }

  @override
  Future<PriceAlert> createAlert(PriceAlert alert) async {
    _validate(alert);
    final all = _local.read();
    if (activeCount(all) >= QuotaLimits.maxActiveAlertsFreeTier) throw alertQuotaFailure;
    final now = _clock().toUtc();
    final created = PriceAlert(
      id: 'ga_${now.microsecondsSinceEpoch.toRadixString(36)}_${++_seq}',
      symbol: alert.symbol,
      assetClass: alert.assetClass,
      condition: alert.condition,
      targetPrice: alert.targetPrice,
      note: alert.note,
      createdAt: now,
    );
    await _local.write([created, ...all]);
    return created;
  }

  @override
  Future<bool> markTriggered(String alertId) async {
    final all = _local.read();
    final index = all.indexWhere((a) => a.id == alertId && a.isActive);
    if (index < 0) return false;
    final next = List<PriceAlert>.of(all);
    next[index] = AlertDto.triggered(all[index], _clock().toUtc());
    await _local.write(next);
    return true;
  }

  @override
  Future<void> deleteAlert(String alertId) =>
      _local.write(_local.read().where((a) => a.id != alertId).toList());
}

/// Signed-in alerts: Supabase `price_alerts` (trg_alert_limit is the quota
/// authority) with Hive `user_alerts` as an offline read cache.
class CloudAlertRepository implements AlertRepository {
  CloudAlertRepository({
    required AlertRemoteDataSource remote,
    required AlertLocalDataSource cache,
    DateTime Function()? clock,
  })  : _remote = remote,
        _cache = cache,
        _clock = clock ?? DateTime.now;

  final AlertRemoteDataSource _remote;
  final AlertLocalDataSource _cache;
  final DateTime Function() _clock;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw ErrorMapper.mapException(e);
    }
  }

  @override
  Future<List<PriceAlert>> getAlerts({bool activeOnly = false}) async {
    List<PriceAlert> all;
    try {
      all = await _guard(_remote.fetchAll);
      await _cache.write(all);
    } on Failure catch (f) {
      if (f is AuthFailure || f is ValidationFailure) rethrow;
      all = _cache.read();
      if (all.isEmpty) rethrow;
    }
    return activeOnly ? all.where((a) => a.isActive).toList() : all;
  }

  @override
  Future<PriceAlert> createAlert(PriceAlert alert) async {
    _validate(alert);
    final cached = _cache.read();
    if (activeCount(cached) >= QuotaLimits.maxActiveAlertsFreeTier) throw alertQuotaFailure;
    final created = await _guard(() => _remote.insert(alert));
    await _cache.write([created, ...cached]);
    return created;
  }

  @override
  Future<bool> markTriggered(String alertId) async {
    final first = await _guard(() => _remote.markTriggered(alertId));
    final cached = _cache.read();
    final index = cached.indexWhere((a) => a.id == alertId);
    if (index >= 0 && cached[index].isActive) {
      final next = List<PriceAlert>.of(cached);
      next[index] = AlertDto.triggered(cached[index], _clock().toUtc());
      await _cache.write(next);
    }
    return first;
  }

  @override
  Future<void> deleteAlert(String alertId) async {
    await _guard(() => _remote.delete(alertId));
    await _cache.write(_cache.read().where((a) => a.id != alertId).toList());
  }
}
