import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class Candle extends Equatable {
  final int timeSec;
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;
  final bool isClosed;

  const Candle({
    required this.timeSec,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
    this.isClosed = true,
  });

  @override
  List<Object?> get props => [timeSec, open, high, low, close, volume, isClosed];
}
