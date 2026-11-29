import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:xparks/features/market_data/data/datasources/binance_ws_service.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

class _FakeWebSocketSink implements WebSocketSink {
  final List<String> sentFrames = [];
  bool closed = false;
  final _done = Completer<void>();

  @override
  void add(dynamic data) {
    sentFrames.add(data.toString());
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await stream.forEach(add);
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

class _FakeWebSocketChannel extends Fake implements WebSocketChannel {
  _FakeWebSocketChannel(this.uri);

  final Uri uri;
  final incoming = StreamController<dynamic>.broadcast();
  final _sink = _FakeWebSocketSink();

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  List<String> get sentFrames => _sink.sentFrames;

  @override
  int? get closeCode => _sink.closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future.value();
}

void main() {
  test('uses single socket with SUBSCRIBE/UNSUBSCRIBE frames and never drops closed klines', () async {
    final createdChannels = <_FakeWebSocketChannel>[];
    final ws = BinanceWsService(
      channelFactory: (uri) {
        final ch = _FakeWebSocketChannel(uri);
        createdChannels.add(ch);
        return ch;
      },
      random: Random(0),
    );
    addTearDown(ws.dispose);

    final received = <Candle>[];
    final sub = ws
        .watchKline(symbol: 'BTCUSDT', timeframe: Timeframe.h1)
        .listen(received.add);
    addTearDown(sub.cancel);

    expect(createdChannels.length, 1);
    expect(createdChannels.first.uri.toString(), BinanceWsService.wsHosts.first);
    expect(createdChannels.first.sentFrames.length, 1);
    expect(createdChannels.first.sentFrames.first, contains('"method":"SUBSCRIBE"'));
    expect(createdChannels.first.sentFrames.first, contains('btcusdt@kline_1h'));

    // Adding miniTickers reuses the exact same socket via SUBSCRIBE control frame
    ws.setMiniTickerSymbols({'ETHUSDT', 'SOLUSDT'});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(createdChannels.length, 1);
    expect(
      createdChannels.first.sentFrames.last,
      allOf(contains('"method":"SUBSCRIBE"'), contains('ethusdt@miniTicker')),
    );

    // Emit open tick then immediately (5ms) emit a closed kline as binary UTF-8 frame
    final ch = createdChannels.first;
    ch.incoming.add(jsonEncode({
      'stream': 'btcusdt@kline_1h',
      'data': {
        'e': 'kline',
        'k': {'t': 1700000000000, 'o': '100', 'h': '102', 'l': '99', 'c': '101', 'v': '10', 'x': false},
      },
    }));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    ch.incoming.add(utf8.encode(jsonEncode({
      'stream': 'btcusdt@kline_1h',
      'data': {
        'e': 'kline',
        'k': {'t': 1700000000000, 'o': '100', 'h': '105', 'l': '99', 'c': '104', 'v': '20', 'x': true},
      },
    })));

    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(received.length, 2);
    expect(received.first.isClosed, isFalse);
    expect(received.last.isClosed, isTrue);
    expect(received.last.close, 104);
  });

  test('rotates to fallback WS host on reconnect after 2 failures', () async {
    final createdHosts = <String>[];
    final createdChannels = <_FakeWebSocketChannel>[];
    final ws = BinanceWsService(
      channelFactory: (uri) {
        createdHosts.add(uri.toString());
        final ch = _FakeWebSocketChannel(uri);
        createdChannels.add(ch);
        return ch;
      },
      random: Random(0),
    );
    addTearDown(ws.dispose);

    ws.setMiniTickerSymbols({'BTCUSDT'});
    expect(createdHosts.last, BinanceWsService.wsHosts[0]);

    // Failure #1 -> attempt 1 (stays on host 0, waits ~1s)
    createdChannels.last.incoming.addError(Exception('drop 1'));
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    expect(createdHosts.length, 2);
    expect(createdHosts.last, BinanceWsService.wsHosts[0]);

    // Failure #2 -> attempt 2 (rotates to host 1!)
    createdChannels.last.incoming.addError(Exception('drop 2'));
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    expect(createdHosts.length, 3);
    expect(createdHosts.last, BinanceWsService.wsHosts[1]);
  });

  test('Gate 1 R2 regression: watchKline filters frames by symbol and interval', () async {
    final createdChannels = <_FakeWebSocketChannel>[];
    final ws = BinanceWsService(
      channelFactory: (uri) {
        final ch = _FakeWebSocketChannel(uri);
        createdChannels.add(ch);
        return ch;
      },
      random: Random(0),
    );
    addTearDown(ws.dispose);

    final ethCandles = <Candle>[];
    final sub = ws
        .watchKline(symbol: 'ETHUSDT', timeframe: Timeframe.h1)
        .listen(ethCandles.add);
    addTearDown(sub.cancel);

    final ch = createdChannels.first;
    // Late BTC frame arrives before unsubscribe completes
    ch.incoming.add(jsonEncode({
      'stream': 'btcusdt@kline_1h',
      'data': {
        'e': 'kline',
        'k': {'s': 'BTCUSDT', 'i': '1h', 't': 1700000000000, 'o': '95000', 'h': '95500', 'l': '94800', 'c': '95400', 'v': '5', 'x': true},
      },
    }));
    ch.incoming.add(jsonEncode({
      'stream': 'ethusdt@kline_1h',
      'data': {
        'e': 'kline',
        'k': {'s': 'ETHUSDT', 'i': '1h', 't': 1700000000000, 'o': '3500', 'h': '3550', 'l': '3480', 'c': '3520', 'v': '50', 'x': true},
      },
    }));

    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(ethCandles.length, 1);
    expect(ethCandles.first.close, 3520);
  });
}
