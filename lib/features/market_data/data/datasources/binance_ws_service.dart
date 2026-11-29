import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:rxdart/rxdart.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

/// Single multiplexed Binance WebSocket client (ARCHITECTURE.md §7A):
/// - Primary: `wss://data-stream.binance.vision/stream` (fallback `stream.binance.com:9443`).
/// - Dynamic `SUBSCRIBE` / `UNSUBSCRIBE` control frames (rate-capped <= 5 msgs/sec).
/// - Closed klines (`k.x == true`) bypass the 100ms UI throttle.
/// - Exponential backoff + jitter (1s -> 30s), reset only after 60s stable connection.
class BinanceWsService {
  BinanceWsService({
    WebSocketChannelFactory? channelFactory,
    DateTime Function()? clock,
    Random? random,
  })  : _channelFactory = channelFactory ?? WebSocketChannel.connect,
        _clock = clock ?? DateTime.now,
        _random = random ?? Random();

  static const List<String> wsHosts = [
    'wss://data-stream.binance.vision/stream',
    'wss://stream.binance.com:9443/stream',
  ];

  final WebSocketChannelFactory _channelFactory;
  final DateTime Function() _clock;
  final Random _random;

  final _rawKlineController =
      StreamController<({String stream, Candle candle})>.broadcast();
  final _miniTickerController = StreamController<TickerTick>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _rawSub;
  Timer? _reconnectTimer;
  Timer? _controlBatchTimer;
  Timer? _stableTimer;

  int _hostIndex = 0;
  int _reconnectAttempt = 0;
  int _nextMsgId = 1;
  bool _disposed = false;
  bool _manuallyDisconnected = false;

  String? _activeKlineStream;
  Set<String> _miniTickerStreams = const {};
  final Set<String> _subscribedOnSocket = <String>{};

  Set<String> get _desiredStreams => {
        ?_activeKlineStream,
        ..._miniTickerStreams,
      };

  /// Throttles open intra-candle ticks to 10 FPS (100ms), while ALWAYS passing
  /// closed klines (`isClosed == true`) immediately without throttling.
  /// Filters strictly by `symbol@kline_<interval>` so late frames from a
  /// previously viewed symbol never leak into the active chart (Gate 1 R2).
  Stream<Candle> watchKline({
    required String symbol,
    required Timeframe timeframe,
  }) {
    final streamName = '${symbol.toLowerCase()}@kline_${timeframe.binanceCode}';
    if (_activeKlineStream != streamName) {
      _activeKlineStream = streamName;
      _ensureConnectedAndSyncStreams();
    }

    final filtered = _rawKlineController.stream
        .where((e) => e.stream == streamName)
        .map((e) => e.candle);

    final openThrottled = filtered
        .where((c) => !c.isClosed)
        .throttleTime(
          const Duration(milliseconds: QuotaLimits.wsUiThrottleMs),
          leading: true,
          trailing: true,
        );

    final closedUnthrottled = filtered.where((c) => c.isClosed);

    return Rx.merge([openThrottled, closedUnthrottled]);
  }

  /// Raw unthrottled miniTicker stream (consumed & scan-throttled by LivePriceHub).
  Stream<TickerTick> get miniTickerStream => _miniTickerController.stream;

  void setMiniTickerSymbols(Set<String> symbolCodes) {
    final next = symbolCodes.map((s) => '${s.toLowerCase()}@miniTicker').toSet();
    if (_setEquals(_miniTickerStreams, next)) return;
    _miniTickerStreams = next;
    _ensureConnectedAndSyncStreams();
  }

  void clearKlineSubscription() {
    if (_activeKlineStream == null) return;
    _activeKlineStream = null;
    _ensureConnectedAndSyncStreams();
  }

  void disconnect() {
    _manuallyDisconnected = true;
    _reconnectTimer?.cancel();
    _controlBatchTimer?.cancel();
    _stableTimer?.cancel();
    _cleanupSocket();
  }

  void reconnect() {
    if (_disposed) return;
    _manuallyDisconnected = false;
    if (_desiredStreams.isNotEmpty) {
      _connect();
    }
  }

  void _ensureConnectedAndSyncStreams() {
    if (_disposed || _manuallyDisconnected) return;
    if (_desiredStreams.isEmpty) {
      _cleanupSocket();
      return;
    }
    if (_channel == null) {
      _connect();
    } else {
      _scheduleControlSync();
    }
  }

  void _connect() {
    if (_disposed || _manuallyDisconnected || _desiredStreams.isEmpty) return;
    _cleanupSocket();

    final uri = Uri.parse(wsHosts[_hostIndex]);
    try {
      _channel = _channelFactory(uri);
      _subscribedOnSocket.clear();

      // Reset backoff only after connection stays stable for 60s.
      _stableTimer?.cancel();
      _stableTimer = Timer(
        const Duration(seconds: QuotaLimits.wsStableResetSec),
        () => _reconnectAttempt = 0,
      );

      _rawSub = _channel!.stream.listen(
        _onFrame,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      _sendStreamDiff();
    } catch (_) {
      _scheduleReconnect();
    }
  }

  /// Batch control frames at max ~4 msgs/sec (250ms window < Binance 5/sec cap).
  void _scheduleControlSync() {
    _controlBatchTimer?.cancel();
    _controlBatchTimer = Timer(const Duration(milliseconds: 250), _sendStreamDiff);
  }

  void _sendStreamDiff() {
    final channel = _channel;
    if (channel == null || _disposed || _manuallyDisconnected) return;

    final desired = _desiredStreams;
    final toSub = desired.difference(_subscribedOnSocket).toList();
    final toUnsub = _subscribedOnSocket.difference(desired).toList();

    if (toUnsub.isNotEmpty) {
      channel.sink.add(jsonEncode({
        'method': 'UNSUBSCRIBE',
        'params': toUnsub,
        'id': _nextMsgId++,
      }));
      _subscribedOnSocket.removeAll(toUnsub);
    }

    if (toSub.isNotEmpty) {
      channel.sink.add(jsonEncode({
        'method': 'SUBSCRIBE',
        'params': toSub,
        'id': _nextMsgId++,
      }));
      _subscribedOnSocket.addAll(toSub);
    }
  }

  void _onFrame(dynamic raw) {
    try {
      final text = raw is String ? raw : utf8.decode(raw as List<int>);
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return;

      // Ignore SUBSCRIBE/UNSUBSCRIBE ack responses {"result": null, "id": 1}
      if (decoded.containsKey('result') && !decoded.containsKey('data')) return;

      final streamHeader = decoded['stream']?.toString().toLowerCase();
      final payload = decoded['data'] is Map<String, dynamic>
          ? decoded['data'] as Map<String, dynamic>
          : decoded;

      final eventType = payload['e']?.toString();
      if (eventType == 'kline') {
        final k = payload['k'] as Map<String, dynamic>?;
        if (k == null) return;
        final sym = (k['s'] ?? payload['s'] ?? '').toString().toLowerCase();
        final interval = k['i']?.toString() ?? '';
        final streamName = streamHeader ??
            (sym.isNotEmpty && interval.isNotEmpty ? '$sym@kline_$interval' : '');
        if (streamName.isEmpty) return;

        _rawKlineController.add((
          stream: streamName,
          candle: Candle(
            timeSec: (k['t'] as num).toInt() ~/ 1000,
            open: double.parse(k['o'].toString()),
            high: double.parse(k['h'].toString()),
            low: double.parse(k['l'].toString()),
            close: double.parse(k['c'].toString()),
            volume: double.parse(k['v'].toString()),
            isClosed: k['x'] as bool? ?? false,
          ),
        ));
      } else if (eventType == '24hrMiniTicker') {
        final symbol = payload['s']?.toString().toUpperCase();
        if (symbol == null || symbol.isEmpty) return;
        final close = double.parse(payload['c'].toString());
        final open = double.parse(payload['o'].toString());
        final high = double.parse(payload['h'].toString());
        final low = double.parse(payload['l'].toString());
        final eventMs = (payload['E'] as num?)?.toInt() ??
            _clock().toUtc().millisecondsSinceEpoch;
        final changePct = open > 0 ? ((close - open) / open) * 100.0 : 0.0;

        _miniTickerController.add(
          TickerTick(
            symbol: symbol,
            price: close,
            changePercent24h: changePct,
            high24h: high,
            low24h: low,
            timestampSec: eventMs ~/ 1000,
          ),
        );
      }
    } catch (_) {
      // Ignore malformed frame safely
    }
  }

  void _scheduleReconnect() {
    if (_disposed || _manuallyDisconnected || _desiredStreams.isEmpty) return;
    _cleanupSocket();
    _reconnectAttempt++;
    if (_reconnectAttempt % 2 == 0) {
      _hostIndex = (_hostIndex + 1) % wsHosts.length;
    }
    final expMs = QuotaLimits.wsReconnectMinMs *
        pow(2, min(_reconnectAttempt - 1, 5)).toInt();
    final delayMs =
        min(QuotaLimits.wsReconnectMaxMs, expMs) + _random.nextInt(500);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), _connect);
  }

  void _cleanupSocket() {
    _stableTimer?.cancel();
    _stableTimer = null;
    _rawSub?.cancel();
    _rawSub = null;
    _subscribedOnSocket.clear();
    _channel?.sink.close();
    _channel = null;
  }

  bool _setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _controlBatchTimer?.cancel();
    _cleanupSocket();
    await _rawKlineController.close();
    await _miniTickerController.close();
  }
}
