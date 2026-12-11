import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/providers/date_grouping.dart';

class _E {
  final String name;
  final DateTime date;

  const _E(this.name, this.date);
}

List<List<String>> _names(List<DateGroup<_E>> groups) => [
  for (final group in groups) [for (final entry in group.entries) entry.name],
];

void main() {
  group('groupByDate', () {
    test('关闭合并时每天一个组', () {
      final items = [
        for (var day = 1; day <= 8; day++) _E('d$day', DateTime(2026, 8, day)),
      ];
      final groups = groupByDate(
        items,
        dateOf: (e) => e.date,
        mergeSparseDays: false,
      );
      expect(groups.length, 8);
      expect(groups.every((g) => g.start == g.end), isTrue);
      expect(groups.map((g) => g.entries.single.name), [
        for (var day = 1; day <= 8; day++) 'd$day',
      ]);
    });

    test('繁忙日独立，连续稀疏日合并为范围', () {
      final items = [
        _E('a1', DateTime(2026, 8, 10)),
        _E('a2', DateTime(2026, 8, 10)),
        _E('b', DateTime(2026, 8, 15)),
        _E('c', DateTime(2026, 8, 16)),
        _E('d1', DateTime(2026, 8, 17)),
        _E('d2', DateTime(2026, 8, 17)),
      ];
      final groups = groupByDate(items, dateOf: (e) => e.date);

      expect(_names(groups), [
        ['a1', 'a2'],
        ['b', 'c'],
        ['d1', 'd2'],
      ]);
      expect(groups[1].start, DateTime(2026, 8, 15));
      expect(groups[1].end, DateTime(2026, 8, 16));
    });

    test('孤立稀疏日优先并入前一组', () {
      final items = [
        _E('a1', DateTime(2026, 8, 10)),
        _E('a2', DateTime(2026, 8, 10)),
        _E('b', DateTime(2026, 8, 11)),
        _E('c1', DateTime(2026, 8, 12)),
        _E('c2', DateTime(2026, 8, 12)),
      ];
      final groups = groupByDate(items, dateOf: (e) => e.date);

      expect(groups.length, 2);
      expect(groups.first.start, DateTime(2026, 8, 10));
      expect(groups.first.end, DateTime(2026, 8, 11));
      expect(_names(groups), [
        ['a1', 'a2', 'b'],
        ['c1', 'c2'],
      ]);
    });

    test('日期有空档时不跨空档合并', () {
      final items = [
        _E('a', DateTime(2026, 8, 10)),
        _E('b', DateTime(2026, 8, 12)),
      ];
      final groups = groupByDate(items, dateOf: (e) => e.date);

      expect(groups.length, 2);
      expect(groups[0].start, DateTime(2026, 8, 10));
      expect(groups[1].start, DateTime(2026, 8, 12));
    });

    test('超过最大跨度时拆分且不留下单条尾巴', () {
      final items = [
        for (var day = 1; day <= 8; day++) _E('d$day', DateTime(2026, 8, day)),
      ];
      final groups = groupByDate(items, dateOf: (e) => e.date);

      expect(groups.length, 2);
      expect(groups[0].start, DateTime(2026, 8, 1));
      expect(groups[0].end, DateTime(2026, 8, 6));
      expect(groups[1].start, DateTime(2026, 8, 7));
      expect(groups[1].end, DateTime(2026, 8, 8));
    });

    test('降序时组和组内条目反转，起止日期保持早到晚', () {
      final items = [
        _E('a1', DateTime(2026, 8, 10)),
        _E('a2', DateTime(2026, 8, 10)),
        _E('b', DateTime(2026, 8, 15)),
        _E('c', DateTime(2026, 8, 16)),
        _E('d1', DateTime(2026, 8, 17)),
        _E('d2', DateTime(2026, 8, 17)),
      ];
      final groups = groupByDate(
        items,
        dateOf: (e) => e.date,
        descending: true,
      );

      expect(_names(groups), [
        ['d2', 'd1'],
        ['c', 'b'],
        ['a2', 'a1'],
      ]);
      expect(groups[1].start, DateTime(2026, 8, 15));
      expect(groups[1].end, DateTime(2026, 8, 16));
    });
  });
}
