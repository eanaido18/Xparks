import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:xparks/core/bootstrap/app_bootstrap.dart';
import 'package:xparks/core/storage/hive_boxes.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';
import 'package:xparks/features/market_data/domain/entities/market_symbol.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_local_data_source.dart';
import 'package:xparks/features/paper_trading/data/datasources/paper_remote_data_source.dart';
import 'package:xparks/features/paper_trading/data/paper_engine.dart';
import 'package:xparks/features/paper_trading/data/repositories/cloud_paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/data/repositories/guest_paper_trading_repository.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/repositories/paper_trading_repository.dart';

const String kPaperTradingPriceConsumerId = 'paper_trading';
const int kPaperOrderHistoryLimit = 50;

/// Guest -> Hive `guest_portfolio` ([PaperEngine]); signed in -> RPCs + cache.
final paperTradingRepositoryProvider = Provider<PaperTradingRepository>((ref) {
  if (ref.watch(isGuestProvider) || !AppBootstrap.isSupabaseReady) {
    return GuestPaperTradingRepository(
      PaperLocalDataSource(Hive.box<String>(HiveBoxes.guestPortfolio)),
    );
  }
  return CloudPaperTradingRepository(
    remote: SupabasePaperRemoteDataSource(Supabase.instance.client),
    cache: PaperLocalDataSource(Hive.box<String>(HiveBoxes.userPortfolio)),
  );
});

final paperTradingControllerProvider =
    AsyncNotifierProvider<PaperTradingController, PaperAccount>(
  PaperTradingController.new,
);

/// Loads portfolio + positions + history together and reloads after every
/// order/reset (the server is the authority for cloud accounts). Mutations
/// rethrow mapped [Failure]s for the UI to display.
class PaperTradingController extends AsyncNotifier<PaperAccount> {
  @override
  Future<PaperAccount> build() => _load(ref.watch(paperTradingRepositoryProvider));

  static Future<PaperAccount> _load(PaperTradingRepository repo) async {
    final portfolio = repo.getPortfolio();
    final positions = repo.getPositions();
    final orders = repo.getOrderHistory(limit: kPaperOrderHistoryLimit);
    return PaperAccount(
      portfolio: await portfolio,
      positions: await positions,
      orders: await orders,
    );
  }

  Future<PaperOrder> placeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double price,
  }) async {
    final repo = ref.read(paperTradingRepositoryProvider);
    final order = await repo.executeMarketOrder(
      symbol: symbol,
      side: side,
      quantity: quantity,
      executionPrice: price,
    );
    await _reload(repo);
    return order;
  }

  Future<void> resetAccount() async {
    final repo = ref.read(paperTradingRepositoryProvider);
    await repo.resetVirtualAccount();
    await _reload(repo);
  }

  Future<void> _reload(PaperTradingRepository repo) async {
    try {
      final next = await _load(repo);
      if (ref.mounted) state = AsyncData(next);
    } on Object {
      // The order itself succeeded; keep showing the last snapshot rather
      // than failing the action. The next load refreshes it.
    }
  }
}
