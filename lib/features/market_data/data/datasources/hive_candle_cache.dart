import 'dart:convert';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xparks/core/constants/quota_limits.dart';
import 'package:xparks/features/market_data/domain/entities/candle.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/market_data/domain/entities/timeframe.dart';

/// Client L0 Hive CE cache for OHLCV candles with TTL & LRU eviction (max 50 keys).
class HiveCandleCache {
  HiveCandleCache(
    this._box, {
    DateTime Function()? clock,
    int maxEntries = QuotaLimits.hiveCandleCacheMaxEntries,
  })  : _clock = clock ?? DateTime.now,
        _maxEntries = maxEntries;

  final Box<String> _box;
  final DateTime Function() _clock;
  final int _maxEntries;

  static String buildKey(MarketSymbol symbol, Timeframe timeframe) =>
      '${symbol.symbol}:${timeframe.label}';

  static int ttlSecondsFor(Timeframe timeframe) =>
      (timeframe == Timeframe.d1 || timeframe == Timeframe.w1)
          ? QuotaLimits.candleCacheTtlDailySec
          : QuotaLimits.candleCacheTtlIntradaySec;

  /// Returns cached candles if present and within TTL, or null if missing/expired.
  List<Candle>? getFresh(MarketSymbol symbol, Timeframe timeframe) {
    final key = buildKey(symbol, timeframe);
    final raw = _box.get(key);
    if (raw == null) return null;

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final cachedAtSec = (map['cachedAtSec'] as num).toInt();
      final nowSec = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
      if (nowSec - cachedAtSec > ttlSecondsFor(timeframe)) {
        return null;
      }
      final candles = _decodeCandles(map['candles'] as List<dynamic>);
      // Refresh LRU access timestamp
      map['lastAccessedMs'] = _clock().toUtc().millisecondsSinceEpoch;
      _box.put(key, jsonEncode(map));
      return candles;
    } catch (_) {
      return null;
    }
  }

  /// Returns cached candles even if expired (used as offline fallback).
  List<Candle>? getStale(MarketSymbol symbol, Timeframe timeframe) {
    final key = buildKey(symbol, timeframe);
    final raw = _box.get(key);
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _decodeCandles(map['candles'] as List<dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> put(
    MarketSymbol symbol,
    Timeframe timeframe,
    List<Candle> candles,
  ) async {
    final key = buildKey(symbol, timeframe);
    final now = _clock().toUtc();
    final payload = jsonEncode({
      'cachedAtSec': now.millisecondsSinceEpoch ~/ 1000,
      'lastAccessedMs': now.millisecondsSinceEpoch,
      'candles': [
        for (final c in candles)
          [c.timeSec, c.open, c.high, c.low, c.close, c.volume, c.isClosed],
      ],
    });
    await _box.put(key, payload);
    await _evictIfNeeded();
  }

  Future<void> _evictIfNeeded() async {
    while (_box.length > _maxEntries) {
      String? lruKey;
      int oldestAccess = 1 << 62;
      for (final k in _box.keys) {
        final raw = _box.get(k);
        if (raw == null) continue;
        try {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          final accessed = (map['lastAccessedMs'] as num?)?.toInt() ?? 0;
          if (accessed < oldestAccess) {
            oldestAccess = accessed;
            lruKey = k.toString();
          }
        } catch (_) {
          lruKey = k.toString();
          break;
        }
      }
      if (lruKey == null) break;
      await _box.delete(lruKey);
    }
  }

  List<Candle> _decodeCandles(List<dynamic> list) {
    return [
      for (final row in list)
        if (row is List && row.length >= 6)
          Candle(
            timeSec: (row[0] as num).toInt(),
            open: (row[1] as num).toDouble(),
            high: (row[2] as num).toDouble(),
            low: (row[3] as num).toDouble(),
            close: (row[4] as num).toDouble(),
            volume: (row[5] as num).toDouble(),
            isClosed: row.length > 6 ? (row[6] as bool? ?? true) : true,
          ),
    ];
  }
}
