import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/domain/services/alert_evaluator.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';

/// Stateful client-side evaluator (MVP: alerts fire only while the app is
/// open). Keeps the previous price per symbol so crossings need two real
/// observations, and remembers fired ids so a burst of ticks fires once.
class AlertMonitorEngine {
  final Map<String, double> _prevPrices = {};
  final Set<String> _fired = {};

  /// Returns alerts that fire on this price snapshot, oldest-created first.
  List<PriceAlert> evaluate(
    List<PriceAlert> activeAlerts,
    Map<String, TickerTick> prices,
  ) {
    final fired = <PriceAlert>[];
    for (final alert in activeAlerts) {
      if (!alert.isActive || _fired.contains(alert.id)) continue;
      final tick = prices[alert.symbol];
      if (tick == null) continue;
      if (AlertEvaluator.shouldFire(alert, _prevPrices[alert.symbol], tick.price)) {
        _fired.add(alert.id);
        fired.add(alert);
      }
    }
    for (final e in prices.entries) {
      _prevPrices[e.key] = e.value.price;
    }
    fired.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return fired;
  }

  /// Lets an alert fire again (e.g. markTriggered failed transiently).
  void forget(String alertId) => _fired.remove(alertId);
}
