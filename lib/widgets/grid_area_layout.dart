part of 'grid_area.dart';

/// 分组扁平化后的单元：要么是一张普通卡片（[isHeader]=false），要么是一个
/// 占满整行的分组标题（[isHeader]=true）。单个 SliverGrid 按此顺序排版，
/// 既保留清晰的分组视觉，又让 SliverGrid 数量恒为 ≤3（不再一个分组一个）。
class _FlatEntry<T> {
  final T? entry;
  final String? headerLabel;
  final bool isHeader;

  _FlatEntry.card(this.entry) : isHeader = false, headerLabel = null;
  _FlatEntry.header(this.headerLabel) : isHeader = true, entry = null;
}

/// 单 section 内统一用一个 SliverGrid 排版：每个分组的首个单元是占满整行的
/// 分组标题（[headerIndices]），其余为普通卡片格。这样分组视觉清晰，同时
/// SliverGrid 数量恒为 ≤3（不再是一个分组一个），消除拖动重排卡顿。
class _SectionGridDelegate extends SliverGridDelegate {
  final int crossAxisCount;
  final double mainAxisExtent;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final double headerExtent;
  final Set<int> headerIndices;
  final int childCount;
  final List<double>? perChildExtents;

  const _SectionGridDelegate({
    required this.crossAxisCount,
    required this.mainAxisExtent,
    required this.crossAxisSpacing,
    required this.mainAxisSpacing,
    required this.headerExtent,
    required this.headerIndices,
    required this.childCount,
    this.perChildExtents,
  });

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    return _SectionGridLayout(
      crossAxisCount: crossAxisCount,
      mainAxisExtent: mainAxisExtent,
      crossAxisSpacing: crossAxisSpacing,
      mainAxisSpacing: mainAxisSpacing,
      headerExtent: headerExtent,
      headerIndices: headerIndices,
      childCount: childCount,
      crossAxisExtent: constraints.crossAxisExtent,
      perChildExtents: perChildExtents,
    );
  }

  @override
  bool shouldRelayout(covariant _SectionGridDelegate old) {
    return old.crossAxisCount != crossAxisCount ||
        old.mainAxisExtent != mainAxisExtent ||
        old.crossAxisSpacing != crossAxisSpacing ||
        old.mainAxisSpacing != mainAxisSpacing ||
        old.headerExtent != headerExtent ||
        old.headerIndices != headerIndices ||
        old.childCount != childCount ||
        !_sameDoubleList(old.perChildExtents, perChildExtents);
  }
}

bool _sameDoubleList(List<double>? a, List<double>? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i] - b[i]).abs() > 0.01) return false;
  }
  return true;
}

/// 支持「整行标题 + 普通卡片格」混合布局的 SliverGridLayout。
/// 标题单元占满整行（crossAxisExtent=整宽），卡片按 crossAxisCount 排列。
/// 预计算每张单元的绝对 scrollOffset / crossOffset，查询走二分，滚动高效。
class _SectionGridLayout extends SliverGridLayout {
  _SectionGridLayout({
    required this.crossAxisCount,
    required this.mainAxisExtent,
    required this.crossAxisSpacing,
    required this.mainAxisSpacing,
    required this.headerExtent,
    required this.headerIndices,
    required this.childCount,
    required this.crossAxisExtent,
    this.perChildExtents,
  }) {
    _compute();
  }

  final int crossAxisCount;
  final double mainAxisExtent;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final double headerExtent;
  final Set<int> headerIndices;
  final int childCount;
  final double crossAxisExtent;
  final List<double>? perChildExtents;

  late final double _tileWidth;
  late final List<double> _starts;
  late final List<double> _extents;
  late final List<double> _crossOffsets;
  late final double _maxScroll;
  late final List<List<int>> _colItems;

  void _compute() {
    _tileWidth =
        (crossAxisExtent - crossAxisSpacing * (crossAxisCount - 1)) /
        crossAxisCount;
    _starts = List<double>.filled(childCount, 0);
    _extents = List<double>.filled(childCount, 0);
    _crossOffsets = List<double>.filled(childCount, 0);
    _colItems = List.generate(crossAxisCount, (_) => <int>[]);
    final colHeights = List<double>.filled(crossAxisCount, 0);
    final colStride = _tileWidth + crossAxisSpacing;

    for (var i = 0; i < childCount; i++) {
      if (headerIndices.contains(i)) {
        // 分组标题占满整行：先让所有列对齐到当前最高列，再放置标题，
        // 之后所有列从该高度继续，保证标题下方的卡片不与上方残留错位。
        final bottom = colHeights.reduce((a, b) => a > b ? a : b);
        _starts[i] = bottom;
        _extents[i] = headerExtent;
        _crossOffsets[i] = 0;
        final reset = bottom + headerExtent + mainAxisSpacing;
        for (var c = 0; c < crossAxisCount; c++) {
          colHeights[c] = reset;
        }
      } else {
        // 最短列贪心（Pinterest / SliverMasonryGrid 同款）：每张卡片放入
        // 当前最矮的一列并更新其高度；等高卡片时退化为普通按行网格。
        var col = 0;
        for (var c = 1; c < crossAxisCount; c++) {
          if (colHeights[c] < colHeights[col]) col = c;
        }
        final extent = perChildExtents != null
            ? perChildExtents![i]
            : mainAxisExtent;
        _starts[i] = colHeights[col];
        _extents[i] = extent;
        _crossOffsets[i] = col * colStride;
        colHeights[col] += extent + mainAxisSpacing;
        _colItems[col].add(i);
      }
    }
    final maxH = childCount > 0
        ? colHeights.reduce((a, b) => a > b ? a : b)
        : 0.0;
    // 去掉尾部多余的一格 mainAxisSpacing（最后一行卡片后无需额外间距）。
    _maxScroll = maxH - (childCount > 0 ? mainAxisSpacing : 0);
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final isHeader = headerIndices.contains(index);
    return SliverGridGeometry(
      scrollOffset: _starts[index],
      crossAxisOffset: _crossOffsets[index],
      mainAxisExtent: _extents[index],
      crossAxisExtent: isHeader ? crossAxisExtent : _tileWidth,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) => _maxScroll;

  /// 第 [index] 个单元在 item 段内的起始偏移（供滚动补偿计算视口上方高度差）。
  double startAtIndex(int index) => _starts[index];

  /// 单列内二分：首个 end > [scrollOffset] 的全局索引；整列都已滚过时返回该列
  /// 最后一个（对全局最小可见索引无贡献）。
  int _colFirstVisible(List<int> colItems, double scrollOffset) {
    if (colItems.isEmpty) return childCount;
    var lo = 0, hi = colItems.length - 1, ans = colItems.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      final gi = colItems[mid];
      if (_starts[gi] + _extents[gi] > scrollOffset) {
        ans = mid;
        hi = mid - 1;
      } else {
        lo = mid + 1;
      }
    }
    return colItems[ans];
  }

  /// 单列内二分：末个 start ≤ [scrollOffset] 的全局索引；整列都未进入视口时
  /// 返回该列第一个（对全局最大可见索引无贡献）。
  int _colLastVisible(List<int> colItems, double scrollOffset) {
    if (colItems.isEmpty) return -1;
    var lo = 0, hi = colItems.length - 1, ans = 0;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      final gi = colItems[mid];
      if (_starts[gi] <= scrollOffset) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return colItems[ans];
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (childCount == 0) return 0;
    var min = childCount;
    for (var col = 0; col < crossAxisCount; col++) {
      final gi = _colFirstVisible(_colItems[col], scrollOffset);
      if (gi < min) min = gi;
    }
    // 整行标题占满整行、不在任何列里，但其底边越过视口顶时即为最顶部可见单元。
    // 若不纳入，位于列表最顶端的标题（如第一组）在 scrollOffset==0 时会被排除在外。
    for (final h in headerIndices) {
      if (h < min && _starts[h] + _extents[h] > scrollOffset) min = h;
    }
    return min < childCount ? min : childCount - 1;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    // 注意：SliverGrid 传入的是 scrollOffset + remainingPaintExtent，即视口底边。
    if (childCount == 0) return 0;
    var max = -1;
    for (var col = 0; col < crossAxisCount; col++) {
      final gi = _colLastVisible(_colItems[col], scrollOffset);
      if (gi > max) max = gi;
    }
    // 整行标题若其顶边未越过视口底，也应纳入构建范围，否则标题正好位于视口最
    // 顶端（上方无旧卡片残留）时会消失。
    for (final h in headerIndices) {
      if (h > max && _starts[h] <= scrollOffset) max = h;
    }
    return max >= 0 ? max : 0;
  }
}

/// item 段布局所需的参数快照：由最近一次 build 捕获，供 Ticker 在脱离 build
/// 上下文时按当前 displayAspect 预测新布局、计算视口上方高度差。
class _ItemLayoutParams {
  final int crossAxisCount;
  final double spacing;
  final double headerExtent;
  final Set<int> headerIndices;
  final int childCount;
  final double cardWidth;
  final double captionExtra;
  final List<String?> previewPaths;

  _ItemLayoutParams({
    required this.crossAxisCount,
    required this.spacing,
    required this.headerExtent,
    required this.headerIndices,
    required this.childCount,
    required this.cardWidth,
    required this.captionExtra,
    required this.previewPaths,
  });
}
