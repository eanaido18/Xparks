import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/features/paper_trading/domain/services/paper_math.dart';

void main() {
  group('PaperMath', () {
    test('rounds quantity to 8 decimal places', () {
      expect(PaperMath.roundQty(0.123456789), 0.12345679);
    });

    test('detects full close within dust epsilon for fractional crypto', () {
      expect(PaperMath.isFullClose(0.00012345, 0.00012345), isTrue);
      expect(PaperMath.isFullClose(0.00012344, 0.00012345), isTrue);
      expect(PaperMath.isFullClose(0.00010000, 0.00012345), isFalse);
    });

    test('computes weighted average entry price on buy', () {
      final avg = PaperMath.newAvgEntry(1.0, 90000.0, 1.0, 100000.0);
      expect(avg, 95000.0);
    });
  });
}
