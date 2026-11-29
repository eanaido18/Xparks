import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/chart/domain/services/indicator_calculator.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';

void main() {
  List<Candle> buildCandles(List<double> closes) {
    return [
      for (var i = 0; i < closes.length; i++)
        Candle(
          timeSec: 1700000000 + i * 60,
          open: closes[i],
          high: closes[i] + 1,
          low: closes[i] - 1,
          close: closes[i],
          volume: 100,
        ),
    ];
  }

  group('IndicatorCalculator', () {
    test('SMA computes exact sliding window average', () {
      final candles = buildCandles([10, 20, 30, 40, 50]);
      final sma = IndicatorCalculator.sma(candles, 3);
      expect(sma.map((e) => e.value).toList(), [20.0, 30.0, 40.0]);
    });

    test('EMA seeds with SMA and applies 2/(n+1) smoothing', () {
      final candles = buildCandles([10, 20, 30, 40]);
      final ema = IndicatorCalculator.ema(candles, 3);
      // seed = (10+20+30)/3 = 20; k = 2/4 = 0.5; next = (40-20)*0.5 + 20 = 30
      expect(ema.map((e) => e.value).toList(), [20.0, 30.0]);
    });

    test('Bollinger Bands returns upper > middle > lower on non-constant prices', () {
      final candles = buildCandles([10, 12, 11, 13, 15, 14, 16]);
      final bb = IndicatorCalculator.bollingerBands(candles, period: 3);
      expect(bb.length, 5);
      for (final point in bb) {
        expect(point.upper, greaterThan(point.middle));
        expect(point.middle, greaterThan(point.lower));
      }
    });

    test('RSI returns 100 on strictly rising sequence', () {
      final candles = buildCandles([10, 11, 12, 13, 14, 15]);
      final rsi = IndicatorCalculator.rsi(candles, period: 3);
      expect(rsi, isNotEmpty);
      expect(rsi.last.value, closeTo(100.0, 0.001));
    });
  });
}
