import '../../../../core/constants/quota_limits.dart';

/// Pure Dart mirror of `execute_paper_order` RPC math for Guest Mode (Hive).
abstract final class PaperMath {
  static double roundQty(double q) =>
      double.parse(q.toStringAsFixed(QuotaLimits.quantityScale));

  /// Sell >= position - epsilon closes the whole position (prevents dust rows).
  static bool isFullClose(double sellQty, double positionQty) =>
      sellQty >= positionQty - QuotaLimits.quantityEpsilon;

  /// Weighted average on buy; unchanged on partial sell.
  static double newAvgEntry(
    double oldQty,
    double oldAvg,
    double buyQty,
    double buyPrice,
  ) =>
      (oldQty * oldAvg + buyQty * buyPrice) / (oldQty + buyQty);
}
