import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

enum IndicatorType { ema, sma, bollingerBands, rsi, volume }

@immutable
class IndicatorConfig extends Equatable {
  final String id;
  final IndicatorType type;
  final int period;
  final double stdDev;
  final String colorHex;
  final bool visible;

  const IndicatorConfig({
    required this.id,
    required this.type,
    required this.period,
    this.stdDev = 2.0,
    this.colorHex = '#FF9800',
    this.visible = true,
  });

  @override
  List<Object?> get props => [id, type, period, stdDev, colorHex, visible];
}
