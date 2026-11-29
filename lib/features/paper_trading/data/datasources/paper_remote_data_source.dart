import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xparks/features/paper_trading/data/dto/paper_dto.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';

/// Supabase boundary. Reads go through SELECT-only RLS; every mutation goes
/// through the hardened RPCs. Errors are raised raw for the repository to map.
abstract interface class PaperRemoteDataSource {
  Future<VirtualPortfolio?> fetchPortfolio();
  Future<List<PaperPosition>> fetchPositions();
  Future<List<PaperOrder>> fetchOrders({required int limit});
  Future<PaperOrder> executeOrder({
    required String symbol,
    required String assetClass,
    required String side,
    required double quantity,
    required double price,
  });
  Future<void> resetPortfolio();
}

class SupabasePaperRemoteDataSource implements PaperRemoteDataSource {
  SupabasePaperRemoteDataSource(this._client);

  final SupabaseClient _client;

  @override
  Future<VirtualPortfolio?> fetchPortfolio() async {
    final row = await _client
        .from('virtual_portfolios')
        .select('cash_balance, initial_balance, updated_at')
        .maybeSingle();
    return row == null ? null : PaperDto.portfolioFromRow(row);
  }

  @override
  Future<List<PaperPosition>> fetchPositions() async {
    final rows = await _client
        .from('paper_positions')
        .select('symbol, asset_class, quantity, avg_entry_price')
        .order('symbol', ascending: true);
    return rows.map(PaperDto.positionFromRow).toList();
  }

  @override
  Future<List<PaperOrder>> fetchOrders({required int limit}) async {
    final rows = await _client
        .from('paper_orders')
        .select('id, symbol, asset_class, side, quantity, execution_price, notional_value, created_at')
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(PaperDto.orderFromRow).toList();
  }

  @override
  Future<PaperOrder> executeOrder({
    required String symbol,
    required String assetClass,
    required String side,
    required double quantity,
    required double price,
  }) async {
    final result = await _client.rpc<dynamic>('execute_paper_order', params: {
      'p_symbol': symbol,
      'p_asset_class': assetClass,
      'p_side': side,
      'p_quantity': quantity,
      'p_price': price,
    });
    final row = result is List ? result.first : result;
    return PaperDto.orderFromRow(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<void> resetPortfolio() async {
    await _client.rpc<dynamic>('reset_virtual_portfolio');
  }
}
