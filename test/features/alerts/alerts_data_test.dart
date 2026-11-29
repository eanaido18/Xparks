import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/alerts/data/alert_monitor_engine.dart';
import 'package:xparks/features/alerts/data/datasources/alert_local_data_source.dart';
import 'package:xparks/features/alerts/data/datasources/alert_remote_data_source.dart';
import 'package:xparks/features/alerts/data/dto/alert_dto.dart';
import 'package:xparks/features/alerts/data/repositories/alert_repositories.dart';
import 'package:xparks/features/alerts/domain/entities/price_alert.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/market_data/domain/entities/ticker_tick.dart';

PriceAlert draft(
  String symbol,
  AlertCondition c,
  double target, {
  String id = '',
  DateTime? createdAt,
}) =>
    PriceAlert(
      id: id,
      symbol: symbol,
      assetClass: AssetClass.crypto,
      condition: c,
      targetPrice: target,
      createdAt: createdAt ?? DateTime.utc(2026),
    );

TickerTick tick(String s, double p) =>
    TickerTick(symbol: s, price: p, changePercent24h: 0, high24h: p, low24h: p, timestampSec: 0);

class FakeAlertRemote implements AlertRemoteDataSource {
  final rows = <PriceAlert>[];
  final triggeredOnce = <String>{};
  Object? nextError;
  int seq = 0;

  void _maybeThrow() {
    final e = nextError;
    if (e != null) {
      nextError = null;
      throw e;
    }
  }

  @override
  Future<List<PriceAlert>> fetchAll() async {
    _maybeThrow();
    return List.of(rows);
  }

  @override
  Future<PriceAlert> insert(PriceAlert alert) async {
    _maybeThrow();
    final created = draft(alert.symbol, alert.condition, alert.targetPrice, id: 'srv-${++seq}');
    rows.insert(0, created);
    return created;
  }

  @override
  Future<bool> markTriggered(String alertId) async {
    _maybeThrow();
    return triggeredOnce.add(alertId);
  }

  @override
  Future<void> delete(String alertId) async {
    _maybeThrow();
    rows.removeWhere((a) => a.id == alertId);
  }
}

void main() {
  group('AlertDto', () {
    test('condition maps to snake_case and back', () {
      for (final c in AlertCondition.values) {
        expect(AlertDto.conditionFromDb(AlertDto.conditionToDb(c)), c);
      }
      expect(AlertDto.conditionToDb(AlertCondition.crossingUp), 'crossing_up');
      expect(AlertDto.conditionToDb(AlertCondition.crossingDown), 'crossing_down');
      expect(() => AlertDto.conditionFromDb('crossingUp'), throwsFormatException);
    });

    test('row with NUMERIC as string parses', () {
      final a = AlertDto.fromRow({
        'id': 'a1',
        'symbol': 'BTCUSDT',
        'asset_class': 'crypto',
        'condition': 'crossing_down',
        'target_price': '95000.50000000',
        'note': null,
        'is_active': false,
        'triggered_at': '2026-11-29T01:00:00Z',
        'created_at': '2026-11-28T01:00:00Z',
      });
      expect(a.condition, AlertCondition.crossingDown);
      expect(a.targetPrice, 95000.5);
      expect(a.isActive, isFalse);
      expect(a.triggeredAt, DateTime.utc(2026, 11, 29, 1));
    });
  });

  group('AlertMonitorEngine', () {
    test('crossings need a previous price; gte/lte fire on the first tick', () {
      final e = AlertMonitorEngine();
      final up = draft('BTCUSDT', AlertCondition.crossingUp, 100, id: 'up');
      final gte = draft('ETHUSDT', AlertCondition.gte, 10, id: 'gte');

      expect(e.evaluate([up, gte], {'BTCUSDT': tick('BTCUSDT', 105), 'ETHUSDT': tick('ETHUSDT', 11)}).map((a) => a.id), ['gte']);
      expect(e.evaluate([up], {'BTCUSDT': tick('BTCUSDT', 99)}), isEmpty);
      expect(e.evaluate([up], {'BTCUSDT': tick('BTCUSDT', 100)}).single.id, 'up');
    });

    test('fires once per alert, forget() re-arms it', () {
      final e = AlertMonitorEngine();
      final lte = draft('BTCUSDT', AlertCondition.lte, 100, id: 'lte');
      expect(e.evaluate([lte], {'BTCUSDT': tick('BTCUSDT', 90)}), hasLength(1));
      expect(e.evaluate([lte], {'BTCUSDT': tick('BTCUSDT', 80)}), isEmpty);
      e.forget('lte');
      expect(e.evaluate([lte], {'BTCUSDT': tick('BTCUSDT', 80)}), hasLength(1));
    });

    test('no price for the symbol -> nothing fires; inactive alerts ignored', () {
      final e = AlertMonitorEngine();
      final gte = draft('BTCUSDT', AlertCondition.gte, 1, id: 'g');
      expect(e.evaluate([gte], {'ETHUSDT': tick('ETHUSDT', 5)}), isEmpty);
      expect(e.evaluate([AlertDto.triggered(gte, DateTime.utc(2026))], {'BTCUSDT': tick('BTCUSDT', 5)}), isEmpty);
    });
  });

  group('repositories', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('xparks_alerts');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Windows lock
      }
    });

    test('guest: create / 20-active limit / idempotent trigger / delete persist', () async {
      final local = AlertLocalDataSource(await Hive.openBox<String>(HiveBoxes.guestAlerts));
      final repo = GuestAlertRepository(local);

      final first = await repo.createAlert(draft('BTCUSDT', AlertCondition.gte, 100));
      for (var i = 1; i < 20; i++) {
        await repo.createAlert(draft('S$i', AlertCondition.gte, 1));
      }
      await expectLater(
        repo.createAlert(draft('X', AlertCondition.gte, 1)),
        throwsA(isA<QuotaExceededFailure>().having((f) => f.limit, 'limit', 20)),
      );

      expect(await repo.markTriggered(first.id), isTrue);
      expect(await repo.markTriggered(first.id), isFalse, reason: 'idempotent');
      await repo.createAlert(draft('X', AlertCondition.gte, 1)); // slot freed

      await repo.deleteAlert(first.id);
      final reloaded = GuestAlertRepository(local);
      expect((await reloaded.getAlerts()).any((a) => a.id == first.id), isFalse);
      expect(await reloaded.getAlerts(activeOnly: true), hasLength(20));
    });

    test('guest: target price must be positive', () async {
      final repo = GuestAlertRepository(AlertLocalDataSource(await Hive.openBox<String>(HiveBoxes.guestAlerts)));
      await expectLater(repo.createAlert(draft('BTCUSDT', AlertCondition.gte, 0)), throwsA(isA<ValidationFailure>()));
    });

    test('cloud: insert, server quota mapping, mark_alert_triggered once, offline cache', () async {
      final remote = FakeAlertRemote();
      final cache = AlertLocalDataSource(await Hive.openBox<String>(HiveBoxes.userAlerts));
      final repo = CloudAlertRepository(remote: remote, cache: cache);

      final a = await repo.createAlert(draft('BTCUSDT', AlertCondition.crossingUp, 100));
      expect(a.id, 'srv-1');
      expect(cache.read().single.id, 'srv-1');

      remote.nextError = const PostgrestException(message: 'QUOTA_ALERTS: max 20', code: 'P0001');
      await expectLater(
        repo.createAlert(draft('ETHUSDT', AlertCondition.gte, 1)),
        throwsA(isA<QuotaExceededFailure>()),
      );

      expect(await repo.markTriggered('srv-1'), isTrue);
      expect(await repo.markTriggered('srv-1'), isFalse);
      expect(cache.read().single.isActive, isFalse);

      remote.nextError = Exception('offline');
      expect((await repo.getAlerts()).single.id, 'srv-1');
    });
  });
}
