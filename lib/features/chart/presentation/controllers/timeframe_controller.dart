import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Public contract (API_CONTRACTS.md §5): Active chart timeframe.
final activeTimeframeProvider =
    NotifierProvider<TimeframeNotifier, Timeframe>(
  TimeframeNotifier.new,
);

class TimeframeNotifier extends Notifier<Timeframe> {
  @override
  Timeframe build() => Timeframe.h1;

  void select(Timeframe timeframe) {
    if (state == timeframe) return;
    state = timeframe;
  }
}
