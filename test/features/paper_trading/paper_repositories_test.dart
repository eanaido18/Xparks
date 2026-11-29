import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_local_data_source.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_remote_data_source.dart';
import 'package:xparks/features/paper_trading/data/dto/paper_dto.dart';
import 'package:xparks/features/paper_trading/data/repositories/cloud_paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/data/repositories/guest_paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';

import 'paper_engine_test.dart' show aapl, btc;

class FakePaperRemote implements PaperRemoteDataSource {
  Object? nextError;
  VirtualPortfolio? portfolio = VirtualPortfolio(cashBalance: 9000, updatedAt: DateTime.utc(2026));
  List<PaperPosition> positions = const [
    PaperPosition(symbol: 'AAPL', assetClass: AssetClass.stock, quantity: 4, avgEntryPrice: 250),
  ];
  final List<Map<String, Object>> executed = [];
  int resets = 0;

  void _maybeThrow() {
    final e = nextError;
    if (e != null) {
      nextError = null;
      throw e;
    }
  }

  @override
  Future<VirtualPortfolio?> fetchPortfolio() async {
    _maybeThrow();
    return portfolio;
  }

  @override
  Future<List<PaperPosition>> fetchPositions() async {
    _maybeThrow();
    return positions;
  }

  @override
  Future<List<PaperOrder>> fetchOrders({required int limit}) async {
    _maybeThrow();
    return const [];
  }

  @override
  Future<PaperOrder> executeOrder({
    required String symbol,
    required String assetClass,
    required String side,
    required double quantity,
    required double price,
  }) async {
    _maybeThrow();
    executed.add({'symbol': symbol, 'asset_class': assetClass, 'side': side, 'q': quantity, 'p': price});
    return PaperDto.orderFromRow({
      'id': 'srv-1',
      'symbol': symbol,
      'asset_class': assetClass,
      'side': side,
      'quantity': '$quantity',
      'execution_price': price,
      'notional_value': quantity * price,
      'created_at': '2026-11-29T00:00:00Z',
    });
  }

  @override
  Future<void> resetPortfolio() async {
    _maybeThrow();
    resets++;
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('xparks_paper');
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

  group('GuestPaperTradingRepository (Hive guest_portfolio)', () {
    late PaperLocalDataSource local;

    setUp(() async {
      local = PaperLocalDataSource(await Hive.openBox<String>(HiveBoxes.guestPortfolio));
    });

    test(r'starts at $10,000 and persists trades across instances', () async {
      final repo = GuestPaperTradingRepository(local);
      expect((await repo.getPortfolio()).cashBalance, 10000);

      await repo.executeMarketOrder(symbol: btc, side: OrderSide.buy, quantity: 0.01, executionPrice: 90000);
      await repo.executeMarketOrder(symbol: aapl, side: OrderSide.buy, quantity: 2, executionPrice: 200);

      final reloaded = GuestPaperTradingRepository(local);
      expect((await reloaded.getPortfolio()).cashBalance, closeTo(10000 - 900 - 400, 1e-9));
      expect((await reloaded.getPositions()).map((p) => p.symbol), ['BTCUSDT', 'AAPL']);
      final orders = await reloaded.getOrderHistory(limit: 1);
      expect(orders.single.symbol, 'AAPL', reason: 'newest first, limited');
    });

    test('failed order leaves the stored account unchanged', () async {
      final repo = GuestPaperTradingRepository(local);
      await expectLater(
        repo.executeMarketOrder(symbol: btc, side: OrderSide.sell, quantity: 1, executionPrice: 1),
        throwsA(isA<InsufficientPositionFailure>()),
      );
      expect(local.hasAccount, isFalse);
    });

    test(r'reset returns to $10,000', () async {
      final repo = GuestPaperTradingRepository(local);
      await repo.executeMarketOrder(symbol: aapl, side: OrderSide.buy, quantity: 1, executionPrice: 100);
      await repo.resetVirtualAccount();
      expect((await repo.getPortfolio()).cashBalance, 10000);
      expect(await repo.getPositions(), isEmpty);
    });
  });

  group('CloudPaperTradingRepository', () {
    late FakePaperRemote remote;
    late PaperLocalDataSource cache;
    late CloudPaperTradingRepository repo;

    setUp(() async {
      remote = FakePaperRemote();
      cache = PaperLocalDataSource(await Hive.openBox<String>(HiveBoxes.userPortfolio));
      repo = CloudPaperTradingRepository(remote: remote, cache: cache);
    });

    test('reads from Supabase and caches them', () async {
      expect((await repo.getPortfolio()).cashBalance, 9000);
      expect((await repo.getPositions()).single.symbol, 'AAPL');
      expect(cache.read()!.positions.single.quantity, 4);
    });

    test('offline reads fall back to the cache', () async {
      await repo.getPortfolio();
      remote.nextError = Exception('SocketException: offline');
      expect((await repo.getPortfolio()).cashBalance, 9000);
    });

    test('orders go through execute_paper_order with 8-dp quantity', () async {
      final order = await repo.executeMarketOrder(
        symbol: btc,
        side: OrderSide.buy,
        quantity: 0.123456789,
        executionPrice: 90000,
      );
      expect(remote.executed.single, {'symbol': 'BTCUSDT', 'asset_class': 'crypto', 'side': 'buy', 'q': 0.12345679, 'p': 90000.0});
      expect(order.id, 'srv-1');
      expect(order.quantity, 0.12345679, reason: 'NUMERIC as string is parsed');
    });

    test('server P0001 errors map to typed failures', () async {
      remote.nextError = const PostgrestException(message: 'INSUFFICIENT_FUNDS: Available 1 < required 2', code: 'P0001');
      await expectLater(
        repo.executeMarketOrder(symbol: btc, side: OrderSide.buy, quantity: 1, executionPrice: 2),
        throwsA(isA<InsufficientFundsFailure>()),
      );
      remote.nextError = const PostgrestException(message: 'INSUFFICIENT_POSITION: Not enough', code: 'P0001');
      await expectLater(
        repo.executeMarketOrder(symbol: btc, side: OrderSide.sell, quantity: 1, executionPrice: 2),
        throwsA(isA<InsufficientPositionFailure>()),
      );
    });

    test('no live price -> rejected locally without an RPC', () async {
      await expectLater(
        repo.executeMarketOrder(symbol: btc, side: OrderSide.buy, quantity: 1, executionPrice: double.nan),
        throwsA(isA<ValidationFailure>()),
      );
      expect(remote.executed, isEmpty);
    });

    test('reset calls reset_virtual_portfolio and clears the cache', () async {
      await repo.getPortfolio();
      await repo.resetVirtualAccount();
      expect(remote.resets, 1);
      expect(cache.read(), isNull);
    });
  });
}
