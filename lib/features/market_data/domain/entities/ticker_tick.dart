import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class TickerTick extends Equatable {
  final String symbol;
  final double price;
  final double changePercent24h;
  final double high24h;
  final double low24h;
  final int timestampSec;
  final bool isStale;

  const TickerTick({
    required this.symbol,
    required this.price,
    required this.changePercent24h,
    required this.high24h,
    required this.low24h,
    required this.timestampSec,
    this.isStale = false,
  });

  @override
  List<Object?> get props => [
        symbol,
        price,
        changePercent24h,
        high24h,
        low24h,
        timestampSec,
        isStale,
      ];
}
