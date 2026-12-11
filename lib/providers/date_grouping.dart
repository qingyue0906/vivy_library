/// 日期分组策略。
///
/// 相册类应用的常见做法：条目多的一天独立成组，连续稀疏的日期合并为
/// 一个日期范围。这样既不会让每个只有一条记录的日期都占一行标题，
/// 也不会把繁忙日期和稀疏日期混在一起。
library;

/// 一天至少有这么多条目时，单独成组。
const int kDateGroupStandaloneMinItems = 2;

/// 合并后的日期范围最多跨越的自然日数量。
const int kDateGroupMaxRangeDays = 7;

/// 一个日期分组：可能是一天，也可能是一个连续的日期范围。
class DateGroup<T> {
  final DateTime start;
  final DateTime end;
  final List<T> entries;

  const DateGroup({
    required this.start,
    required this.end,
    required this.entries,
  });
}

/// 按自然日聚合 [items]。
///
/// - [descending] 为 true 时返回新→旧顺序，组内条目也会反转；
/// - [mergeSparseDays] 为 false 时保留“每天一个组”的旧行为；
/// - 合并模式：>= [standaloneMinItems] 的日期独立成组，连续稀疏日期
///   合并为范围，孤立稀疏日期优先并入相邻组。
List<DateGroup<T>> groupByDate<T>(
  List<T> items, {
  required DateTime Function(T) dateOf,
  bool descending = false,
  bool mergeSparseDays = true,
  int standaloneMinItems = kDateGroupStandaloneMinItems,
  int maxRangeDays = kDateGroupMaxRangeDays,
}) {
  if (items.isEmpty) return const [];
  assert(standaloneMinItems >= 2);
  assert(maxRangeDays >= 2);

  // 先按时间升序排好并缓存日期：CategoryNode.modifiedTime 之类带磁盘
  // 访问的实现不适合在比较器里反复调用。
  final decorated = <_Dated<T>>[
    for (var i = 0; i < items.length; i++)
      _Dated<T>(items[i], dateOf(items[i]), i),
  ];
  decorated.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.index.compareTo(b.index);
  });

  final buckets = <_DayBucket<T>>[];
  for (final d in decorated) {
    final day = DateTime(d.date.year, d.date.month, d.date.day);
    if (buckets.isEmpty || !_sameDay(buckets.last.day, day)) {
      buckets.add(_DayBucket<T>(day, [d.item]));
    } else {
      buckets.last.entries.add(d.item);
    }
  }

  final clusters = mergeSparseDays
      ? _mergeBuckets(buckets, standaloneMinItems, maxRangeDays)
      : [
          for (final bucket in buckets)
            _DateCluster<T>(bucket.day, bucket.day, bucket.entries),
        ];

  if (!descending) {
    return [
      for (final cluster in clusters)
        DateGroup<T>(
          start: cluster.start,
          end: cluster.end,
          entries: cluster.entries,
        ),
    ];
  }
  return [
    for (final cluster in clusters.reversed)
      DateGroup<T>(
        start: cluster.start,
        end: cluster.end,
        entries: cluster.entries.reversed.toList(),
      ),
  ];
}

List<_DateCluster<T>> _mergeBuckets<T>(
  List<_DayBucket<T>> buckets,
  int standaloneMinItems,
  int maxRangeDays,
) {
  final clusters = <_DateCluster<T>>[];
  var i = 0;
  while (i < buckets.length) {
    final bucket = buckets[i];
    if (bucket.entries.length >= standaloneMinItems) {
      clusters.add(_DateCluster<T>(bucket.day, bucket.day, bucket.entries));
      i++;
      continue;
    }

    // 收集一段连续的稀疏日期。
    final run = <_DayBucket<T>>[bucket];
    var next = i + 1;
    while (next < buckets.length &&
        buckets[next].entries.length < standaloneMinItems &&
        _isNextDay(run.last.day, buckets[next].day)) {
      run.add(buckets[next]);
      next++;
    }

    if (run.length > 1) {
      clusters.addAll(_splitSparseRun(run, maxRangeDays));
      i = next;
      continue;
    }

    // 单日稀疏：优先并入前一组，其次并入后一组（都必须相邻）。
    final day = run.single.day;
    if (clusters.isNotEmpty &&
        _isNextDay(clusters.last.end, day) &&
        _calendarDaysBetween(clusters.last.start, day) + 1 <= maxRangeDays) {
      final previous = clusters.removeLast();
      clusters.add(
        _DateCluster<T>(previous.start, day, [
          ...previous.entries,
          ...run.single.entries,
        ]),
      );
      i = next;
      continue;
    }

    if (next < buckets.length &&
        _isNextDay(day, buckets[next].day) &&
        _calendarDaysBetween(day, buckets[next].day) + 1 <= maxRangeDays) {
      final nextBucket = buckets[next];
      clusters.add(
        _DateCluster<T>(day, nextBucket.day, [
          ...run.single.entries,
          ...nextBucket.entries,
        ]),
      );
      i = next + 1;
      continue;
    }

    clusters.add(_DateCluster<T>(day, day, run.single.entries));
    i = next;
  }
  return clusters;
}

/// 把一段连续稀疏日期按最大跨度切块。
///
/// 如果直接按 [maxRangeDays] 切，8 天会切成 7+1，最后留下一个只有单条
/// 记录的组；这里在余数为 1 时少取一天，变成 6+2。
List<_DateCluster<T>> _splitSparseRun<T>(
  List<_DayBucket<T>> run,
  int maxRangeDays,
) {
  final result = <_DateCluster<T>>[];
  var start = 0;
  while (start < run.length) {
    final remaining = run.length - start;
    var take = remaining < maxRangeDays ? remaining : maxRangeDays;
    if (remaining > maxRangeDays && remaining - maxRangeDays == 1) {
      take = maxRangeDays - 1;
    }
    final chunk = run.sublist(start, start + take);
    result.add(
      _DateCluster<T>(chunk.first.day, chunk.last.day, [
        for (final bucket in chunk) ...bucket.entries,
      ]),
    );
    start += take;
  }
  return result;
}

class _Dated<T> {
  final T item;
  final DateTime date;
  final int index;

  const _Dated(this.item, this.date, this.index);
}

class _DayBucket<T> {
  final DateTime day;
  final List<T> entries;

  const _DayBucket(this.day, this.entries);
}

class _DateCluster<T> {
  final DateTime start;
  final DateTime end;
  final List<T> entries;

  const _DateCluster(this.start, this.end, this.entries);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool _isNextDay(DateTime a, DateTime b) =>
    DateTime(a.year, a.month, a.day + 1) == b;

int _calendarDaysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
