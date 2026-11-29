import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';
import '../../../market_data/domain/entities/candle.dart';

@immutable
class IndicatorPoint extends Equatable {
  final int timeSec;
  final double value;

  const IndicatorPoint(this.timeSec, this.value);

  @override
  List<Object?> get props => [timeSec, value];
}

@immutable
class BollingerPoint extends Equatable {
  final int timeSec;
  final double upper;
  final double middle;
  final double lower;

  const BollingerPoint({
    required this.timeSec,
    required this.upper,
    required this.middle,
    required this.lower,
  });

  @override
  List<Object?> get props => [timeSec, upper, middle, lower];
}

/// Pure Dart client-side technical indicator engine (O(n) sliding windows).
abstract final class IndicatorCalculator {
  static List<IndicatorPoint> sma(List<Candle> candles, int period) {
    if (period <= 0 || candles.length < period) return const [];
    final out = <IndicatorPoint>[];
    double sum = 0;
    for (int i = 0; i < candles.length; i++) {
      sum += candles[i].close;
      if (i >= period) sum -= candles[i - period].close;
      if (i >= period - 1) {
        out.add(IndicatorPoint(candles[i].timeSec, sum / period));
      }
    }
    return out;
  }

  static List<IndicatorPoint> ema(List<Candle> candles, int period) {
    if (period <= 0 || candles.length < period) return const [];
    final out = <IndicatorPoint>[];
    final k = 2.0 / (period + 1);
    double sum = 0;
    for (int i = 0; i < period; i++) {
      sum += candles[i].close;
    }
    double prev = sum / period;
    out.add(IndicatorPoint(candles[period - 1].timeSec, prev));
    for (int i = period; i < candles.length; i++) {
      prev = (candles[i].close - prev) * k + prev;
      out.add(IndicatorPoint(candles[i].timeSec, prev));
    }
    return out;
  }

  static List<BollingerPoint> bollingerBands(
    List<Candle> candles, {
    int period = 20,
    double multiplier = 2.0,
  }) {
    if (period <= 1 || candles.length < period) return const [];
    final out = <BollingerPoint>[];
    double sum = 0;
    for (int i = 0; i < candles.length; i++) {
      sum += candles[i].close;
      if (i >= period) sum -= candles[i - period].close;
      if (i >= period - 1) {
        final mean = sum / period;
        double sq = 0;
        for (int j = i - period + 1; j <= i; j++) {
          final diff = candles[j].close - mean;
          sq += diff * diff;
        }
        final sd = math.sqrt(sq / period);
        out.add(BollingerPoint(
          timeSec: candles[i].timeSec,
          upper: mean + multiplier * sd,
          middle: mean,
          lower: mean - multiplier * sd,
        ));
      }
    }
    return out;
  }

  static List<IndicatorPoint> rsi(List<Candle> candles, {int period = 14}) {
    if (period <= 0 || candles.length <= period) return const [];
    final out = <IndicatorPoint>[];
    double gainSum = 0;
    double lossSum = 0;
    for (int i = 1; i <= period; i++) {
      final delta = candles[i].close - candles[i - 1].close;
      if (delta >= 0) {
        gainSum += delta;
      } else {
        lossSum += -delta;
      }
    }
    double avgGain = gainSum / period;
    double avgLoss = lossSum / period;
    out.add(IndicatorPoint(candles[period].timeSec, _computeRsi(avgGain, avgLoss)));
    for (int i = period + 1; i < candles.length; i++) {
      final delta = candles[i].close - candles[i - 1].close;
      final gain = delta > 0 ? delta : 0.0;
      final loss = delta < 0 ? -delta : 0.0;
      avgGain = ((avgGain * (period - 1)) + gain) / period;
      avgLoss = ((avgLoss * (period - 1)) + loss) / period;
      out.add(IndicatorPoint(candles[i].timeSec, _computeRsi(avgGain, avgLoss)));
    }
    return out;
  }

  static double _computeRsi(double avgGain, double avgLoss) {
    if (avgLoss == 0) return 100.0;
    final rs = avgGain / avgLoss;
    return 100.0 - (100.0 / (1.0 + rs));
  }
}
