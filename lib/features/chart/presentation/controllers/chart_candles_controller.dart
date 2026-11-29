import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/features/chart/presentation/controllers/active_symbol_controller.dart';
import 'package:xparks/features/chart/presentation/controllers/timeframe_controller.dart';
import 'package:xparks/features/market_data/data/repositories/live_price_hub_impl.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';
import 'package:xparks/features/market_data/presentation/providers/live_price_providers.dart';

/// Loads historical candles and applies throttled live WebSocket updates +
/// resume gap recovery via `getCandlesSince`.
final chartCandlesProvider =
    AsyncNotifierProvider<ChartCandlesController, List<Candle>>(
  ChartCandlesController.new,
);

class ChartCandlesController extends AsyncNotifier<List<Candle>> {
  StreamSubscription<Candle>? _klineSub;
  StreamSubscription<void>? _resyncSub;

  @override
  Future<List<Candle>> build() async {
    final symbol = ref.watch(activeSymbolProvider);
    final timeframe = ref.watch(activeTimeframeProvider);
    final repo = ref.watch(marketDataRepositoryProvider);
    final hub = ref.watch(livePriceHubProvider);

    await _klineSub?.cancel();
    await _resyncSub?.cancel();

    ref.onDispose(() {
      _klineSub?.cancel();
      _resyncSub?.cancel();
    });

    final candles = await repo.getHistoricalCandles(
      symbol: symbol,
      timeframe: timeframe,
    );

    _klineSub = repo
        .watchKlineStream(symbol: symbol, timeframe: timeframe)
        .listen(_onLiveCandle);

    if (hub is LivePriceHubImpl) {
      _resyncSub = hub.resyncSignals.listen((_) {
        unawaited(_resyncGap(symbol, timeframe));
      });
    }

    return candles;
  }

  void _onLiveCandle(Candle tick) {
    final current = state.value;
    if (current == null || !ref.mounted) return;
    if (current.isEmpty) {
      state = AsyncData([tick]);
      return;
    }

    final last = current.last;
    if (tick.timeSec == last.timeSec) {
      final updated = [...current]..[current.length - 1] = tick;
      state = AsyncData(updated);
    } else if (tick.timeSec > last.timeSec) {
      state = AsyncData([...current, tick]);
    }
  }

  Future<void> _resyncGap(MarketSymbol symbol, Timeframe timeframe) async {
    final current = state.value;
    if (current == null || current.isEmpty || !ref.mounted) return;
    final repo = ref.read(marketDataRepositoryProvider);
    try {
      final newer = await repo.getCandlesSince(
        symbol: symbol,
        timeframe: timeframe,
        afterTimeSec: current.last.timeSec,
      );
      if (newer.isEmpty || !ref.mounted) return;
      final merged = <int, Candle>{
        for (final c in current) c.timeSec: c,
        for (final c in newer) c.timeSec: c,
      };
      final sorted = merged.values.toList()
        ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
      state = AsyncData(sorted);
    } catch (_) {
      // Ignore transient resume gap failure
    }
  }

  Future<void> refresh() async {
    final symbol = ref.read(activeSymbolProvider);
    final timeframe = ref.read(activeTimeframeProvider);
    final repo = ref.read(marketDataRepositoryProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => repo.getHistoricalCandles(
        symbol: symbol,
        timeframe: timeframe,
        forceRefresh: true,
      ),
    );
  }
}
