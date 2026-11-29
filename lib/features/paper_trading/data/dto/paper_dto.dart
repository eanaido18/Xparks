import 'package:xparks/features/market_data/domain/entities/asset_class.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_order.dart';
import 'package:xparks/features/paper_trading/domain/entities/paper_position.dart';
import 'package:xparks/features/paper_trading/domain/entities/virtual_portfolio.dart';

/// Maps paper-trading entities to Supabase rows (snake_case, NUMERIC may
/// arrive as JSON number or string) and to compact Hive JSON.
abstract final class PaperDto {
  static double toDouble(Object? v) =>
      v is num ? v.toDouble() : double.parse(v.toString());

  static DateTime toDate(Object? v) =>
      DateTime.tryParse(v?.toString() ?? '')?.toUtc() ?? DateTime.now().toUtc();

  // ---- Supabase rows ------------------------------------------------------

  static VirtualPortfolio portfolioFromRow(Map<String, dynamic> row) => VirtualPortfolio(
        cashBalance: toDouble(row['cash_balance']),
        initialBalance: toDouble(row['initial_balance'] ?? 10000),
        updatedAt: toDate(row['updated_at']),
      );

  static PaperPosition positionFromRow(Map<String, dynamic> row) => PaperPosition(
        symbol: row['symbol'].toString(),
        assetClass: AssetClass.values.byName(row['asset_class'].toString()),
        quantity: toDouble(row['quantity']),
        avgEntryPrice: toDouble(row['avg_entry_price']),
      );

  static PaperOrder orderFromRow(Map<String, dynamic> row) => PaperOrder(
        id: row['id'].toString(),
        symbol: row['symbol'].toString(),
        assetClass: AssetClass.values.byName(row['asset_class'].toString()),
        side: OrderSide.values.byName(row['side'].toString()),
        quantity: toDouble(row['quantity']),
        executionPrice: toDouble(row['execution_price']),
        notionalValue: toDouble(row['notional_value']),
        createdAt: toDate(row['created_at']),
      );

  // ---- Hive (compact) -----------------------------------------------------

  static Map<String, dynamic> portfolioToLocal(VirtualPortfolio p) => {
        'cash': p.cashBalance,
        'initial': p.initialBalance,
        'at': p.updatedAt.toUtc().toIso8601String(),
      };

  static VirtualPortfolio portfolioFromLocal(Map<String, dynamic> m) => VirtualPortfolio(
        cashBalance: toDouble(m['cash']),
        initialBalance: toDouble(m['initial'] ?? 10000),
        updatedAt: toDate(m['at']),
      );

  static Map<String, dynamic> positionToLocal(PaperPosition p) => {
        's': p.symbol,
        'a': p.assetClass.name,
        'q': p.quantity,
        'avg': p.avgEntryPrice,
      };

  static PaperPosition positionFromLocal(Map<String, dynamic> m) => PaperPosition(
        symbol: m['s'].toString(),
        assetClass: AssetClass.values.byName(m['a'].toString()),
        quantity: toDouble(m['q']),
        avgEntryPrice: toDouble(m['avg']),
      );

  static Map<String, dynamic> orderToLocal(PaperOrder o) => {
        'id': o.id,
        's': o.symbol,
        'a': o.assetClass.name,
        'side': o.side.name,
        'q': o.quantity,
        'px': o.executionPrice,
        'n': o.notionalValue,
        'at': o.createdAt.toUtc().toIso8601String(),
      };

  static PaperOrder orderFromLocal(Map<String, dynamic> m) => PaperOrder(
        id: m['id'].toString(),
        symbol: m['s'].toString(),
        assetClass: AssetClass.values.byName(m['a'].toString()),
        side: OrderSide.values.byName(m['side'].toString()),
        quantity: toDouble(m['q']),
        executionPrice: toDouble(m['px']),
        notionalValue: toDouble(m['n']),
        createdAt: toDate(m['at']),
      );
}
