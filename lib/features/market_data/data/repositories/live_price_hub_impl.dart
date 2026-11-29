import 'dart:async';

import 'package:rxdart/rxdart.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/data/datasources/proxy_market_datasource.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/repositories/live_price_hub.dart';

/// Ref-counted live-price hub shared across Watchlist, Paper Trading, Alerts,
/// and Chart header (API_CONTRACTS.md §2.1 & ARCHITECTURE.md §7A).
///
/// Leases are keyed by unique per-acquire tokens (Gate 1 R1) so when an
/// autoDispose family updates its symbol set, releasing the old lease never
/// deletes the newly acquired lease.
class LivePriceHubImpl implements LivePriceHub {
  LivePriceHubImpl({
    required BinanceWsService wsService,
    required ProxyMarketDatasource proxyDatasource,
    Duration? pollInterval,
    Duration? throttleDuration,
    Duration? backgroundGraceDuration,
  })  : _wsService = wsService,
        _proxyDatasource = proxyDatasource,
        _pollInterval =
            pollInterval ?? const Duration(seconds: QuotaLimits.stocksForexPollSec),
        _throttleDuration = throttleDuration ??
            const Duration(milliseconds: QuotaLimits.wsUiThrottleMs),
        _backgroundGraceDuration = backgroundGraceDuration ??
            const Duration(seconds: QuotaLimits.wsBackgroundGraceSec) {
    _wsSub = _wsService.miniTickerStream.listen(_onTick);
  }

  final BinanceWsService _wsService;
  final ProxyMarketDatasource _proxyDatasource;
  final Duration _pollInterval;
  final Duration _throttleDuration;
  final Duration _backgroundGraceDuration;

  final Map<int, Set<MarketSymbol>> _leases = {};
  final Map<String, TickerTick> _latestPrices = {};

  final _mergedMapController =
      StreamController<Map<String, TickerTick>>.broadcast();
  final _resyncController = StreamController<void>.broadcast();

  late final StreamSubscription<TickerTick> _wsSub;
  Timer? _pollTimer;
  Timer? _graceTimer;
  bool _isBackgroundDisconnected = false;
  bool _isDisposed = false;
  int _nextToken = 1;
  Set<String> _activeNonCryptoSymbols = const {};

  /// Emits when app resumes after a grace-period disconnect so charts can run
  /// `getCandlesSince()` gap recovery.
  Stream<void> get resyncSignals => _resyncController.stream;

  @override
  LivePriceLease acquire(String consumerId, Set<MarketSymbol> symbols) {
    final token = _nextToken++;
    final lease = _LivePriceLeaseImpl(hub: this, token: token);
    _leases[token] = Set<MarketSymbol>.of(symbols);
    _recomputeSubscriptions();
    return lease;
  }

  void _updateLease(int token, Set<MarketSymbol> symbols) {
    if (_isDisposed || !_leases.containsKey(token)) return;
    _leases[token] = Set<MarketSymbol>.of(symbols);
    _recomputeSubscriptions();
  }

  void _releaseLease(int token) {
    if (_isDisposed) return;
    if (_leases.remove(token) != null) {
      _recomputeSubscriptions();
    }
  }

  @override
  TickerTick? latest(String symbolCode) =>
      _latestPrices[symbolCode.toUpperCase()];

  /// Emits merged `Map<symbol, TickerTick>` (scan-before-throttle) at max 10 FPS.
  @override
  Stream<Map<String, TickerTick>> watchPrices() {
    final initialSnapshot = Map<String, TickerTick>.unmodifiable(
      Map<String, TickerTick>.of(_latestPrices),
    );
    return _mergedMapController.stream
        .throttleTime(_throttleDuration, leading: true, trailing: true)
        .startWith(initialSnapshot);
  }

  @override
  void onBackgrounded() {
    if (_isDisposed) return;
    _graceTimer?.cancel();
    _graceTimer = Timer(_backgroundGraceDuration, () {
      if (_isDisposed) return;
      _isBackgroundDisconnected = true;
      _wsService.disconnect();
      _stopPolling();
    });
  }

  @override
  void onResumed() {
    if (_isDisposed) return;
    _graceTimer?.cancel();
    _graceTimer = null;
    if (_isBackgroundDisconnected) {
      _isBackgroundDisconnected = false;
      _wsService.reconnect();
      _syncNonCryptoPolling();
      _resyncController.add(null);
    }
  }

  void _onTick(TickerTick tick) {
    if (_isDisposed) return;
    _latestPrices[tick.symbol] = tick;
    _mergedMapController.add(
      Map<String, TickerTick>.unmodifiable(Map<String, TickerTick>.of(_latestPrices)),
    );
  }

  void _recomputeSubscriptions() {
    final cryptoSymbols = <String>{};
    final nonCryptoSymbols = <String>{};

    for (final set in _leases.values) {
      for (final s in set) {
        if (s.assetClass == AssetClass.crypto) {
          cryptoSymbols.add(s.symbol.toUpperCase());
        } else {
          nonCryptoSymbols.add(s.symbol.toUpperCase());
        }
      }
    }

    _wsService.setMiniTickerSymbols(cryptoSymbols);

    final prevHadNonCrypto = _activeNonCryptoSymbols.isNotEmpty;
    final addedNewNonCrypto =
        nonCryptoSymbols.difference(_activeNonCryptoSymbols).isNotEmpty;
    _activeNonCryptoSymbols = nonCryptoSymbols;

    if (!_isBackgroundDisconnected) {
      if (_activeNonCryptoSymbols.isEmpty) {
        _stopPolling();
      } else if (!prevHadNonCrypto || addedNewNonCrypto) {
        _syncNonCryptoPolling();
      }
    }
  }

  void _syncNonCryptoPolling() {
    _stopPolling();
    if (_activeNonCryptoSymbols.isEmpty || _isDisposed) return;

    unawaited(_pollNonCryptoQuotes());
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      unawaited(_pollNonCryptoQuotes());
    });
  }

  Future<void> _pollNonCryptoQuotes() async {
    final symbols = Set<String>.of(_activeNonCryptoSymbols);
    if (symbols.isEmpty || _isDisposed || _isBackgroundDisconnected) return;

    await Future.wait([
      for (final sym in symbols)
        _proxyDatasource.getQuote(sym).then(_onTick).catchError((_) {}),
    ]);
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> dispose() async {
    _isDisposed = true;
    _graceTimer?.cancel();
    _stopPolling();
    await _wsSub.cancel();
    await _mergedMapController.close();
    await _resyncController.close();
  }
}

class _LivePriceLeaseImpl implements LivePriceLease {
  _LivePriceLeaseImpl({
    required LivePriceHubImpl hub,
    required int token,
  })  : _hub = hub,
        _token = token;

  final LivePriceHubImpl _hub;
  final int _token;
  bool _released = false;

  @override
  void update(Set<MarketSymbol> symbols) {
    if (_released) return;
    _hub._updateLease(_token, symbols);
  }

  @override
  void release() {
    if (_released) return;
    _released = true;
    _hub._releaseLease(_token);
  }
}
