import '../entities/price_alert.dart';

abstract interface class AlertRepository {
  Future<List<PriceAlert>> getAlerts({bool activeOnly = false});

  /// Throws [QuotaExceededFailure] if active count >= 20.
  Future<PriceAlert> createAlert(PriceAlert alert);

  /// Idempotent: returns false if already triggered elsewhere (other tab/device).
  Future<bool> markTriggered(String alertId);
  Future<void> deleteAlert(String alertId);
}
