import '../entities/price_alert.dart';

/// Pure domain evaluator. Alerts fire ONLY while app is open (MVP).
/// `crossingUp`/`crossingDown` never fire on the first tick (`prevPrice == null`).
abstract final class AlertEvaluator {
  static bool shouldFire(PriceAlert alert, double? prevPrice, double price) =>
      switch (alert.condition) {
        AlertCondition.gte => price >= alert.targetPrice,
        AlertCondition.lte => price <= alert.targetPrice,
        AlertCondition.crossingUp =>
          prevPrice != null && prevPrice < alert.targetPrice && price >= alert.targetPrice,
        AlertCondition.crossingDown =>
          prevPrice != null && prevPrice > alert.targetPrice && price <= alert.targetPrice,
      };
}
