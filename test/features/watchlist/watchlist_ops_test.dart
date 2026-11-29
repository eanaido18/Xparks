import 'package:flutter_test/flutter_test.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/watchlist/data/watchlist_ops.dart';
import 'package:xparks/features/watchlist/domain/entities/watchlist_item.dart';

import 'watchlist_test_helpers.dart';

void main() {
  group('WatchlistOps', () {
    test('append adds at the end and ignores duplicates', () {
      final items = itemsOf(['BTCUSDT']);
      final next = WatchlistOps.append(items, sym('ETHUSDT'));
      expect(codesOf(next), ['BTCUSDT', 'ETHUSDT']);
      expect(next.last.sortOrder, 1);
      expect(identical(WatchlistOps.append(next, sym('BTCUSDT')), next), isTrue);
    });

    test('append throws QuotaExceededFailure(30) when full', () {
      final full = itemsOf([for (var i = 0; i < 30; i++) 'S$i']);
      expect(
        () => WatchlistOps.append(full, sym('NEW')),
        throwsA(isA<QuotaExceededFailure>().having((f) => f.limit, 'limit', 30)),
      );
    });

    test('remove re-indexes sort orders', () {
      final next = WatchlistOps.remove(itemsOf(['A', 'B', 'C']), 'B');
      expect(codesOf(next), ['A', 'C']);
      expect(next.map((i) => i.sortOrder), [0, 1]);
    });

    test('reorder ignores unknown codes and keeps missing items at the end', () {
      final next = WatchlistOps.reorder(itemsOf(['A', 'B', 'C', 'D']), ['C', 'X', 'A', 'C']);
      expect(codesOf(next), ['C', 'A', 'B', 'D']);
      expect(next.map((i) => i.sortOrder), [0, 1, 2, 3]);
    });

    test('changedOrder returns only rows whose position moved', () {
      final before = itemsOf(['A', 'B', 'C', 'D']);
      final after = WatchlistOps.reorder(before, ['B', 'A', 'C', 'D']);
      expect(codesOf(WatchlistOps.changedOrder(before, after)), ['B', 'A']);
    });

    test('normalize is stable for equal sort orders', () {
      final items = [
        WatchlistItem(symbol: sym('A'), sortOrder: 5),
        WatchlistItem(symbol: sym('B'), sortOrder: 5),
        WatchlistItem(symbol: sym('C'), sortOrder: 1),
      ];
      expect(codesOf(WatchlistOps.normalize(items)), ['C', 'A', 'B']);
    });
  });
}
