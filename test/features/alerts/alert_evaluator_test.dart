import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/alerts/domain/services/alert_evaluator.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';

void main() {
  PriceAlert buildAlert(AlertCondition condition, double target) => PriceAlert(
        id: 'a1',
        symbol: 'BTCUSDT',
        assetClass: AssetClass.crypto,
        condition: condition,
        targetPrice: target,
        createdAt: DateTime.utc(2026, 11, 29),
      );

  group('AlertEvaluator', () {
    test('gte and lte trigger without prevPrice', () {
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.gte, 100), null, 100), isTrue);
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.gte, 100), null, 99.9), isFalse);
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.lte, 100), null, 99.5), isTrue);
    });

    test('crossingUp and crossingDown never fire on first tick (prevPrice == null)', () {
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.crossingUp, 100), null, 105), isFalse);
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.crossingDown, 100), null, 95), isFalse);
    });

    test('crossingUp and crossingDown trigger on true cross', () {
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.crossingUp, 100), 99, 100), isTrue);
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.crossingUp, 100), 101, 102), isFalse);
      expect(AlertEvaluator.shouldFire(buildAlert(AlertCondition.crossingDown, 100), 101, 99), isTrue);
    });
  });
}
