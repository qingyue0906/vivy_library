/// 应用设置相关的数据模型与枚举。
///
/// 从 `services/settings_service.dart` 抽出，供设置服务、筛选面板、
/// 播放器/阅读器等共享；`settings_service.dart` 会重新导出本文件，
/// 因此原有 `import '../services/settings_service.dart'` 的调用方无需改动。
library;

enum ClassSource { creator, type, contentrating, rating, class_, tags, folder }

class SearchScope {
  static const defaultFields = {
    'title',
    'description',
    'creator',
    'class',
    'tags',
  };
  static const allFields = {
    'uuid',
    'define',
    'title',
    'description',
    'creator',
    'type',
    'contentrating',
    'rating',
    'class',
    'tags',
    'star',
  };

  /// 可用于 `field:值` 语法的字段（比自由词范围多一个 `source`）。
  ///
  /// `source:true/false/1/0/yes/no` 用来筛「有没有来源」。它**刻意不放进**
  /// [allFields]（自由词范围）：自由词只能靠 true/false 这类布尔词命中，
  /// 而 `star` 同样吃布尔词，两者会互相串味（搜 true 把两类项目都捞出来）。
  static const qualifiedFields = {...allFields, 'source'};

  final Set<String> enabled;

  const SearchScope({required this.enabled});

  factory SearchScope.defaults() => const SearchScope(enabled: defaultFields);

  bool isEnabled(String field) => enabled.contains(field);

  SearchScope copyWithEnabled(String field, bool value) {
    final updated = Set<String>.from(enabled);
    if (value) {
      updated.add(field);
    } else {
      updated.remove(field);
    }
    return SearchScope(enabled: updated);
  }

  Map<String, dynamic> toMap() => {
    for (final f in allFields) f: enabled.contains(f),
  };

  /// 如实恢复 map 中的启用字段；"全关"也原样返回（回退默认值的逻辑
  /// 在 [SettingsService.loadSearchScope] 中按"是否保存过"判断）。
  factory SearchScope.fromMap(Map<String, dynamic> map) {
    final enabled = <String>{};
    for (final f in allFields) {
      if (map[f] == true) enabled.add(f);
    }
    return SearchScope(enabled: enabled);
  }
}

/// 网格内容筛选（分级 + 类型白名单），类似 wallpaper engine。
///
/// 每个维度是一个「要显示」的勾选集合；**空白名单 = 该维度什么都不显示**，
/// 因此默认值是全部勾选（[ItemFilter.all]），首次启动即显示全部内容。
/// 「其他」用哨兵值 [otherSentinel] 表示，匹配所有不在预设集合中的值
/// （如自定义类型 `ab`、分级 `R-19`，以及未定义类型的继承保底 `default`）。
class ItemFilter {
  /// 现有 12 种带图标徽章的类型（与卡片徽章/详情面板一致）。
  static const presetTypes = {
    'video',
    'anime',
    'novel',
    'book',
    'application',
    'zip',
    'picture',
    'comic',
    'voice',
    'music',
    'edgehtml',
    'markdown',
  };

  /// 常用分级选项。
  static const presetRatings = {'G', 'PG-13', 'R-18'};

  /// 「来源」维度的两个取值：项目里有没有 `.source/` 目录。
  static const srcHas = 'has';
  static const srcNone = 'none';
  static const presetSources = {srcHas, srcNone};

  /// 「标星」维度的两个取值（ItemInfo.star）。
  static const starOn = 'starred';
  static const starOff = 'unstarred';
  static const presetStars = {starOn, starOff};

  /// 「其他」哨兵值。
  static const otherSentinel = 'other';

  final Set<String> types; // 类型白名单，可为空（空 = 类型维度全部隐藏）
  final Set<String> ratings; // 分级白名单，可为空（空 = 分级维度全部隐藏）
  final Set<String> sources; // 来源白名单（has/none），空 = 该维度全部隐藏
  final Set<String> stars; // 标星白名单（starred/unstarred），空 = 全部隐藏

  /// [sources]/[stars] 给了默认值（=全选）是为了让老的构造点（如
  /// `test/filter_test.dart`）不改也能编译。**注意**：新建 ItemFilter 时若只
  /// 传 types/ratings，会把另外两维悄悄重置成全选 —— 面板里改单维必须用
  /// [copyWith]，不要用构造器。
  const ItemFilter({
    required this.types,
    required this.ratings,
    this.sources = presetSources,
    this.stars = presetStars,
  });

  /// 默认全选：四个维度全部勾选（首次启动即显示全部内容）。
  factory ItemFilter.all() => const ItemFilter(
    types: {...presetTypes, otherSentinel},
    ratings: {...presetRatings, otherSentinel},
    sources: presetSources,
    stars: presetStars,
  );

  ItemFilter copyWith({
    Set<String>? types,
    Set<String>? ratings,
    Set<String>? sources,
    Set<String>? stars,
  }) {
    return ItemFilter(
      types: types ?? this.types,
      ratings: ratings ?? this.ratings,
      sources: sources ?? this.sources,
      stars: stars ?? this.stars,
    );
  }

  /// 是否为「默认全选」状态（用于标题栏按钮高亮判断）。
  bool get isAll {
    return types.containsAll({...presetTypes, otherSentinel}) &&
        ratings.containsAll({...presetRatings, otherSentinel}) &&
        sources.containsAll(presetSources) &&
        stars.containsAll(presetStars);
  }

  /// 类型维度匹配：预设类型精确命中；非预设值（含 `default` 等）归「其他」。
  /// 空白名单时任何类型都不显示。
  bool matchesType(String type) {
    if (types.isEmpty) return false;
    final t = type.isEmpty ? otherSentinel : type;
    return presetTypes.contains(t)
        ? types.contains(t)
        : types.contains(otherSentinel);
  }

  /// 分级维度匹配：预设分级精确命中；非预设值（如 `R-19`）归「其他」。
  /// 空白名单时任何分级都不显示。
  bool matchesRating(String rating) {
    if (ratings.isEmpty) return false;
    final r = rating.isEmpty ? otherSentinel : rating;
    return presetRatings.contains(r)
        ? ratings.contains(r)
        : ratings.contains(otherSentinel);
  }

  /// 来源维度匹配：项目有没有 `.source/` 目录（判定口径与文件面板里
  /// 那个「来源信息」磁贴完全一致）。空白名单时该维度什么都不显示。
  bool matchesSource(bool hasSource) {
    if (sources.isEmpty) return false;
    return sources.contains(hasSource ? srcHas : srcNone);
  }

  /// 标星维度匹配（[ItemInfo.star]）。空白名单时该维度什么都不显示。
  bool matchesStar(bool star) {
    if (stars.isEmpty) return false;
    return stars.contains(star ? starOn : starOff);
  }

  /// 类型 + 分级两个维度的交集（保留原签名，供既有测试/调用点使用）。
  /// 完整筛选请配合 [matchesSource] / [matchesStar]。
  bool matches(String type, String rating) =>
      matchesType(type) && matchesRating(rating);

  /// 集合编码为逗号分隔字符串（用于持久化）。
  String encode(Set<String> set) {
    final list = set.toList()..sort();
    return list.join(',');
  }

  /// 从逗号分隔字符串解码集合；null/空串返回空集合（该维度全隐藏）。
  static Set<String> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    return raw.split(',').where((s) => s.isNotEmpty).toSet();
  }
}

class LayoutState {
  final double leftPanelWidth;
  final double rightPanelWidth;
  final double filePanelHeight;

  const LayoutState({
    required this.leftPanelWidth,
    required this.rightPanelWidth,
    required this.filePanelHeight,
  });

  Map<String, double> toMap() => {
    'leftPanelWidth': leftPanelWidth,
    'rightPanelWidth': rightPanelWidth,
    'filePanelHeight': filePanelHeight,
  };

  factory LayoutState.fromMap(Map<String, double?> map) => LayoutState(
    leftPanelWidth: map['leftPanelWidth'] ?? 200,
    rightPanelWidth: map['rightPanelWidth'] ?? 280,
    filePanelHeight: map['filePanelHeight'] ?? 165,
  );
}

class WindowState {
  final double dx;
  final double dy;
  final double width;
  final double height;
  final bool isMaximized;

  const WindowState({
    required this.dx,
    required this.dy,
    required this.width,
    required this.height,
    this.isMaximized = false,
  });

  Map<String, dynamic> toMap() => {
    'dx': dx,
    'dy': dy,
    'width': width,
    'height': height,
    'maximized': isMaximized,
  };

  factory WindowState.fromMap(Map<String, dynamic> map) => WindowState(
    dx: (map['dx'] as num?)?.toDouble() ?? 10,
    dy: (map['dy'] as num?)?.toDouble() ?? 10,
    width: (map['width'] as num?)?.toDouble() ?? 1280,
    height: (map['height'] as num?)?.toDouble() ?? 720,
    isMaximized: map['maximized'] == true,
  );

  WindowState copyWith({
    double? dx,
    double? dy,
    double? width,
    double? height,
    bool? isMaximized,
  }) => WindowState(
    dx: dx ?? this.dx,
    dy: dy ?? this.dy,
    width: width ?? this.width,
    height: height ?? this.height,
    isMaximized: isMaximized ?? this.isMaximized,
  );
}

enum GifDisplayMode { unlimited, hover, static }

/// R-18 网格预览图的解锁方式。
enum R18UnlockMode { always, hover, click }

/// 网格显示模式。
enum GridDisplayMode { loose, compact, list, cover, adaptive }

/// 可切换显示的小图标徽章。新增徽章只需在此枚举加项，并在 [GridBadgeFlags]
/// 与设置面板中补充映射即可扩展（如后续加文件数量/浏览次数）。
/// - [source]：项目有 `.source/`（来源信息），见 LibraryState.itemHasSource。
enum GridBadge { star, type, rating, source }

/// 控制各徽章是否显示的开关集合（默认全开）。
class GridBadgeFlags {
  final Set<GridBadge> enabled;

  /// 各徽章的默认开关状态（全开）。
  static const defaults = {
    GridBadge.star,
    GridBadge.type,
    GridBadge.rating,
    GridBadge.source,
  };

  const GridBadgeFlags({this.enabled = defaults});

  bool isEnabled(GridBadge b) => enabled.contains(b);

  GridBadgeFlags copyWith({Set<GridBadge>? enabled}) =>
      GridBadgeFlags(enabled: enabled ?? this.enabled);

  GridBadgeFlags toggle(GridBadge b, bool value) {
    final next = Set<GridBadge>.from(enabled);
    if (value) {
      next.add(b);
    } else {
      next.remove(b);
    }
    return GridBadgeFlags(enabled: next);
  }

  Map<String, dynamic> toMap() => {
    for (final b in GridBadge.values) b.name: enabled.contains(b),
  };

  /// [map] 为 null 表示从未保存过徽章配置，回退默认全开。
  ///
  /// 老配置里**缺少某个徽章的键**时按「默认开」处理，这样新增徽章不必迁移
  /// 旧配置就能生效；取到显式 `false` 则尊重用户的选择（曾把徽章全部关掉的
  /// 用户会在新徽章出现后看到它一次，再关一次即可，属刻意取舍）。
  factory GridBadgeFlags.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const GridBadgeFlags();
    final enabled = <GridBadge>{};
    for (final b in GridBadge.values) {
      final v = map[b.name];
      if (v == false) continue;
      if (v == true || defaults.contains(b)) enabled.add(b);
    }
    return GridBadgeFlags(enabled: enabled);
  }
}

/// 漫画阅读器页面布局：单页 / 双页 / 垂直滚动(webtoon)。
enum ComicLayoutMode { single, double, vertical }

/// 漫画阅读方向：从左到右 / 从右到左（对单页与双页生效，垂直模式忽略）。
enum ComicReadDirection { ltr, rtl }

/// 漫画适应模式：适应宽度 / 适应高度 / 适应页面 / 原始大小。
enum ComicFitMode { width, height, page, original }

/// 电子书阅读模式：翻页 / 滚动。
enum EbookReadMode { paginated, scroll }

/// 电子书阅读主题：浅色 / 深色 / 护眼( sepia )。
enum EbookTheme { light, dark, sepia }

class GridSettings {
  final double minCardWidth;
  final double maxCardWidth;
  final String aspectRatio; // "1:1", "4:3", "16:9"
  final int itemsPerRow; // 0 = auto
  final int minItemsPerRow; // 自动模式每行最少数量
  final int maxItemsPerRow; // 自动模式每行最多数量
  final double compactLevel; // 0.5~2.0, 1.0 = current baseline
  final GifDisplayMode cardGifMode;
  final GifDisplayMode fileGifMode;
  final GridDisplayMode displayMode;
  final R18UnlockMode r18UnlockMode;
  final GridBadgeFlags badges;
  final bool showBottomFilePanel; // 显示底部文件面板；关闭后嵌入右侧"文件"标签页
  final bool keepDetailTabOnSelection; // 切换选中卡片时保持右侧面板当前标签页
  final bool dragSelectQuickSwitch; // 按住滑动快捷切换选中（树/分类/标签页/卡片）

  double get aspectRatioValue {
    final parts = aspectRatio.split(':');
    if (parts.length == 2) {
      final w = double.tryParse(parts[0]);
      final h = double.tryParse(parts[1]);
      if (w != null && h != null && h > 0) return w / h;
    }
    return 4 / 3;
  }

  const GridSettings({
    this.minCardWidth = 120,
    this.maxCardWidth = 200,
    this.aspectRatio = '4:3',
    this.itemsPerRow = 0,
    this.minItemsPerRow = 1,
    this.maxItemsPerRow = 12,
    this.compactLevel = 1.0,
    this.cardGifMode = GifDisplayMode.hover,
    this.fileGifMode = GifDisplayMode.hover,
    this.displayMode = GridDisplayMode.loose,
    this.r18UnlockMode = R18UnlockMode.always,
    this.badges = const GridBadgeFlags(),
    this.showBottomFilePanel = true,
    this.keepDetailTabOnSelection = false,
    this.dragSelectQuickSwitch = false,
  });

  GridSettings copyWith({
    double? minCardWidth,
    double? maxCardWidth,
    String? aspectRatio,
    int? itemsPerRow,
    int? minItemsPerRow,
    int? maxItemsPerRow,
    double? compactLevel,
    GifDisplayMode? cardGifMode,
    GifDisplayMode? fileGifMode,
    GridDisplayMode? displayMode,
    R18UnlockMode? r18UnlockMode,
    GridBadgeFlags? badges,
    bool? showBottomFilePanel,
    bool? keepDetailTabOnSelection,
    bool? dragSelectQuickSwitch,
  }) {
    return GridSettings(
      minCardWidth: minCardWidth ?? this.minCardWidth,
      maxCardWidth: maxCardWidth ?? this.maxCardWidth,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      itemsPerRow: itemsPerRow ?? this.itemsPerRow,
      minItemsPerRow: minItemsPerRow ?? this.minItemsPerRow,
      maxItemsPerRow: maxItemsPerRow ?? this.maxItemsPerRow,
      compactLevel: compactLevel ?? this.compactLevel,
      cardGifMode: cardGifMode ?? this.cardGifMode,
      fileGifMode: fileGifMode ?? this.fileGifMode,
      displayMode: displayMode ?? this.displayMode,
      r18UnlockMode: r18UnlockMode ?? this.r18UnlockMode,
      badges: badges ?? this.badges,
      showBottomFilePanel: showBottomFilePanel ?? this.showBottomFilePanel,
      keepDetailTabOnSelection:
          keepDetailTabOnSelection ?? this.keepDetailTabOnSelection,
      dragSelectQuickSwitch:
          dragSelectQuickSwitch ?? this.dragSelectQuickSwitch,
    );
  }

  Map<String, dynamic> toMap() => {
    'minCardWidth': minCardWidth,
    'maxCardWidth': maxCardWidth,
    'aspectRatio': aspectRatio,
    'itemsPerRow': itemsPerRow,
    'minItemsPerRow': minItemsPerRow,
    'maxItemsPerRow': maxItemsPerRow,
    'compactLevel': compactLevel,
    'cardGifMode': cardGifMode.name,
    'fileGifMode': fileGifMode.name,
    'displayMode': displayMode.name,
    'r18UnlockMode': r18UnlockMode.name,
    'badges': badges.toMap(),
    'showBottomFilePanel': showBottomFilePanel,
    'keepDetailTabOnSelection': keepDetailTabOnSelection,
    'dragSelectQuickSwitch': dragSelectQuickSwitch,
  };

  factory GridSettings.fromMap(Map<String, dynamic> map) {
    final raw = map['badges'];
    final badges = GridBadgeFlags.fromMap(
      raw is Map ? Map<String, dynamic>.from(raw) : null,
    );
    return GridSettings(
      minCardWidth: (map['minCardWidth'] ?? 120).toDouble(),
      maxCardWidth: (map['maxCardWidth'] ?? 200).toDouble(),
      aspectRatio: map['aspectRatio'] ?? '4:3',
      itemsPerRow: map['itemsPerRow'] ?? 0,
      minItemsPerRow: map['minItemsPerRow'] ?? 1,
      maxItemsPerRow: map['maxItemsPerRow'] ?? 12,
      compactLevel: (map['compactLevel'] ?? 1.0).toDouble(),
      cardGifMode: GifDisplayMode.values.firstWhere(
        (e) => e.name == map['cardGifMode'],
        orElse: () => GifDisplayMode.hover,
      ),
      fileGifMode: GifDisplayMode.values.firstWhere(
        (e) => e.name == map['fileGifMode'],
        orElse: () => GifDisplayMode.hover,
      ),
      displayMode: GridDisplayMode.values.firstWhere(
        (e) => e.name == map['displayMode'],
        orElse: () => GridDisplayMode.loose,
      ),
      r18UnlockMode: R18UnlockMode.values.firstWhere(
        (e) => e.name == map['r18UnlockMode'],
        orElse: () => R18UnlockMode.always,
      ),
      badges: badges,
      showBottomFilePanel: map['showBottomFilePanel'] ?? true,
      keepDetailTabOnSelection: map['keepDetailTabOnSelection'] ?? false,
      dragSelectQuickSwitch:
          map['dragSelectQuickSwitch'] ?? map['dragSelectTree'] ?? false,
    );
  }
}

class BackgroundSettings {
  final String? path;
  final double leftOpacity;
  final double middleOpacity;
  final double rightOpacity;

  const BackgroundSettings({
    this.path,
    this.leftOpacity = 1.0,
    this.middleOpacity = 1.0,
    this.rightOpacity = 1.0,
  });

  BackgroundSettings copyWith({
    String? path,
    bool clearPath = false,
    double? leftOpacity,
    double? middleOpacity,
    double? rightOpacity,
  }) {
    return BackgroundSettings(
      path: clearPath ? null : (path ?? this.path),
      leftOpacity: leftOpacity ?? this.leftOpacity,
      middleOpacity: middleOpacity ?? this.middleOpacity,
      rightOpacity: rightOpacity ?? this.rightOpacity,
    );
  }

  Map<String, dynamic> toMap() => {
    'path': path,
    'leftOpacity': leftOpacity,
    'middleOpacity': middleOpacity,
    'rightOpacity': rightOpacity,
  };

  factory BackgroundSettings.fromMap(Map<String, dynamic> map) =>
      BackgroundSettings(
        path: map['path'] as String?,
        leftOpacity: (map['leftOpacity'] ?? 1.0).toDouble(),
        middleOpacity: (map['middleOpacity'] ?? 1.0).toDouble(),
        rightOpacity: (map['rightOpacity'] ?? 1.0).toDouble(),
      );
}
