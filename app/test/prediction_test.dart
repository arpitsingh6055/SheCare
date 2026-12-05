import 'package:flutter_test/flutter_test.dart';
import 'package:avela/domain.dart';

void main() {
  List<Cycle> history(List<int> lengths) => [
    for (var i = 0; i < lengths.length; i++)
      Cycle(DateTime.utc(2025, 1, 1).add(Duration(days: i * 35)), lengths[i]),
  ];
  test('regular cycles give range, not exact day', () {
    final f = predict(
      history([28, 28, 28, 28, 28, 28]),
      DateTime.utc(2026, 1, 1),
    )!;
    expect(f.earliest, DateTime.utc(2026, 1, 26));
    expect(f.latest, DateTime.utc(2026, 2, 1));
    expect(f.confidence, 'Higher');
  });
  test('irregular history widens range and reduces confidence', () {
    final f = predict(
      history([21, 40, 25, 44, 23, 38]),
      DateTime.utc(2026, 1, 1),
    )!;
    expect(f.latest.difference(f.earliest).inDays, greaterThan(14));
    expect(f.confidence, 'Low');
  });
  test('sparse and excluded-only histories', () {
    expect(predict([], DateTime.utc(2026)), isNull);
    expect(
      predict([
        Cycle(DateTime.utc(2025), 90, excluded: true),
      ], DateTime.utc(2026)),
      isNull,
    );
    final f = predict(history([30]), DateTime.utc(2026))!;
    expect(f.confidence, 'Low');
    expect(f.latest.difference(f.earliest).inDays, 14);
  });
  test('leap days and time components use civil dates', () {
    expect(
      cyclesFrom([
        DailyLog(date: '2024-02-01', periodStart: true),
        DailyLog(date: '2024-03-01', periodStart: true),
      ]).single.length,
      29,
    );
    expect(dateKey(DateTime(2026, 10, 15, 23, 59)), '2026-10-15');
  });
  test('newer cycles receive more weight; stale predictions stay stale', () {
    final f = predict(history([25, 25, 25, 35]), DateTime.utc(2026))!;
    expect(f.mean, greaterThan(27.5));
    expect(f.stale(DateTime.utc(2026, 6)), isTrue);
  });
  test('exclusion and context segmentation are explicit', () {
    final logs = [
      DailyLog(date: '2026-01-01', periodStart: true, excluded: true),
      DailyLog(date: '2026-02-01', periodStart: true),
      DailyLog(date: '2026-03-01', periodStart: true),
    ];
    expect(cyclesFrom(logs).first.excluded, isTrue);
    expect(cyclesFrom(logs, contextSince: '2026-02-01').length, 1);
  });
}
