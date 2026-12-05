import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:avela/domain.dart';

void main() {
  test(
    'synthetic histories maintain ordered ranges and exclusion invariance',
    () {
      final random = Random(9917);
      for (var run = 0; run < 250; run++) {
        final history = List.generate(
          1 + random.nextInt(20),
          (i) => Cycle(
            DateTime.utc(2020, 1, 1).add(Duration(days: i * 70)),
            18 + random.nextInt(45),
          ),
        );
        final start = DateTime.utc(2026, 9, 30);
        final f = predict(history, start);
        final withExcluded = predict([
          ...history,
          Cycle(DateTime.utc(2026, 1, 1), 999, excluded: true),
        ], start);
        expect(withExcluded?.earliest, f?.earliest);
        expect(withExcluded?.latest, f?.latest);
        if (f != null) {
          expect(f.earliest.isAfter(start), isTrue);
          expect(f.latest.isBefore(f.earliest), isFalse);
          expect(f.count, lessThanOrEqualTo(12));
          expect(
            f.latest.difference(f.earliest).inDays,
            greaterThanOrEqualTo(6),
          );
        }
      }
    },
  );
}
