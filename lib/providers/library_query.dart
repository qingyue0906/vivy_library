import '../models/category_node.dart';
import '../models/direct_file.dart';
import '../models/item_info.dart';
import '../models/library_item.dart';
import '../models/search_query.dart';
import '../services/settings_service.dart';
import '../services/translations.dart';
import 'date_grouping.dart';
import 'library_types.dart';

class GroupedEntries<T> {
  final String groupLabel;
  final List<T> entries;
  const GroupedEntries(this.groupLabel, this.entries);
}

/// 只读的库查询快照：过滤、搜索、排序、分组与三级继承。
///
/// [LibraryState] 在数据/筛选条件变化时创建一个新的 [LibraryQuery]，
/// 由本对象缓存本次查询的派生列表。这样查询逻辑不再和状态管理、选中状态、
/// 文件操作混在同一个类里，也便于单独写单元测试。
class LibraryQuery {
  final CategoryNode categoryRoot;
  final List<LibraryItem> allItems;
  final String? selectedCategoryPath;
  final Set<String> expandedPaths;
  final String selectedClass;
  final ClassSource classSource;
  final String searchQuery;
  final SearchScope searchScope;
  final ItemFilter filter;
  final SortField sortField;
  final SortOrder sortOrder;
  final bool groupingEnabled;

  /// 按日期分组时，是否把稀疏日期合并为日期范围。
  ///
  /// false 时保留“每天一个组”的旧行为。
  final bool mergeDateGroups;

  /// 项目是否有来源（磁盘 `.source/` 或快照内联数据），由 LibraryState 提供。
  final bool Function(LibraryItem item) hasSource;

  LibraryQuery({
    required this.categoryRoot,
    required this.allItems,
    required this.selectedCategoryPath,
    required this.expandedPaths,
    required this.selectedClass,
    required this.classSource,
    required this.searchQuery,
    required this.searchScope,
    required this.filter,
    required this.sortField,
    required this.sortOrder,
    required this.groupingEnabled,
    required this.mergeDateGroups,
    required this.hasSource,
  });

  List<LibraryItem>? _itemsInSelectedCategory;
  List<CategoryNode>? _currentSubDirs;
  List<DirectFile>? _currentDirectFiles;
  List<LibraryItem>? _filteredAndSortedItems;
  List<CategoryNode>? _filteredSubDirs;
  List<DirectFile>? _filteredDirectFiles;
  List<GroupedEntries<CategoryNode>>? _groupedSubDirs;
  List<GroupedEntries<LibraryItem>>? _groupedItems;
  List<GroupedEntries<DirectFile>>? _groupedFiles;
  List<MapEntry<String, int>>? _classNavOptions;
  List<String>? _uniqueTypes;
  List<String>? _uniqueContentRatings;
  List<String>? _uniqueCreators;
  List<String>? _uniqueClasses;
  List<String>? _uniqueTags;
  SearchQuery? _parsedQuery;

  SearchQuery get parsedQuery => _parsedQuery ??= SearchQuery.parse(
    searchQuery,
    knownFields: SearchScope.qualifiedFields,
  );

  /// 当前选中文件夹是否在中间区显示“直接子文件夹 + 直接项目”。
  bool get selectedShowsSubDirs {
    if (selectedCategoryPath == null) return false;
    if (selectedCategoryPath == categoryRoot.path) return true;
    return expandedPaths.contains(selectedCategoryPath!);
  }

  /// 当前选中分类下的项目集合（供网格与 class 导航统一取数）。
  List<LibraryItem> get itemsInSelectedCategory {
    final cached = _itemsInSelectedCategory;
    if (cached != null) return cached;
    if (selectedCategoryPath == null) {
      return _itemsInSelectedCategory = allItems;
    }
    if (selectedShowsSubDirs) {
      return _itemsInSelectedCategory = allItems
          .where((e) => e.categoryPath == selectedCategoryPath)
          .toList();
    }
    final node = categoryRoot.findByPath(selectedCategoryPath!);
    if (node == null) {
      // 节点已不存在（如刚被删/改名），回退到精确匹配。
      return _itemsInSelectedCategory = allItems
          .where((e) => e.categoryPath == selectedCategoryPath)
          .toList();
    }
    final paths = node.allItems.map((e) => e.path).toSet();
    return _itemsInSelectedCategory = allItems
        .where((e) => paths.contains(e.path))
        .toList();
  }

  /// 当前选中文件夹的直接子文件夹。
  /// 仅当展开态下（或选中根目录）才返回；折叠/"全部"时返回空。
  List<CategoryNode> get currentSubDirs {
    final cached = _currentSubDirs;
    if (cached != null) return cached;
    if (!selectedShowsSubDirs) return _currentSubDirs = const [];
    final node = categoryRoot.findByPath(selectedCategoryPath!);
    final result = node?.subDirs ?? const <CategoryNode>[];
    final nodes = result.toList();
    switch (sortField) {
      case SortField.name:
        nodes.sort((a, b) {
          final cmp = a.name.compareTo(b.name);
          return sortOrder == SortOrder.ascending ? cmp : -cmp;
        });
      case SortField.size:
        final sizes = {for (final n in nodes) n.path: n.sizeInBytes};
        nodes.sort((a, b) {
          final cmp = sizes[a.path]!.compareTo(sizes[b.path]!);
          return sortOrder == SortOrder.ascending ? cmp : -cmp;
        });
      case SortField.date:
        final dates = {for (final n in nodes) n.path: n.modifiedTime};
        nodes.sort((a, b) {
          final cmp = dates[a.path]!.compareTo(dates[b.path]!);
          return sortOrder == SortOrder.ascending ? cmp : -cmp;
        });
    }
    return _currentSubDirs = nodes;
  }

  /// 当前选中分类下的直接文件（逻辑与 [itemsInSelectedCategory] 对等）。
  List<DirectFile> get currentDirectFiles {
    final cached = _currentDirectFiles;
    if (cached != null) return cached;
    List<DirectFile> result;
    if (selectedCategoryPath == null) {
      result = categoryRoot.allFiles;
    } else if (selectedShowsSubDirs) {
      final node = categoryRoot.findByPath(selectedCategoryPath!);
      result = node?.files.toList() ?? [];
    } else {
      final node = categoryRoot.findByPath(selectedCategoryPath!);
      result = node?.allFiles ?? [];
    }
    return _currentDirectFiles = result
      ..sort((a, b) {
        int cmp;
        switch (sortField) {
          case SortField.name:
            cmp = a.name.compareTo(b.name);
          case SortField.size:
            cmp = a.sizeInBytes.compareTo(b.sizeInBytes);
          case SortField.date:
            cmp = a.modifiedTime.compareTo(b.modifiedTime);
        }
        return sortOrder == SortOrder.ascending ? cmp : -cmp;
      });
  }

  List<CategoryNode> get filteredSubDirs {
    final cached = _filteredSubDirs;
    if (cached != null) return cached;
    var result = currentSubDirs;
    if (classSource != ClassSource.folder) {
      result = result.where((n) => matchesClassFilter(n.info)).toList();
    }
    if (searchQuery.isNotEmpty) {
      final parsed = parsedQuery;
      if (!parsed.isEmpty) {
        result = result
            .where((n) => matchesSearchForInfo(n.info, parsed))
            .toList();
      }
    }
    return _filteredSubDirs = result;
  }

  List<DirectFile> get filteredDirectFiles {
    final cached = _filteredDirectFiles;
    if (cached != null) return cached;
    List<DirectFile> result;
    if (searchQuery.isNotEmpty) {
      result = const [];
    } else if (selectedClass == kAllClass || selectedClass == kUnclassified) {
      result = currentDirectFiles;
    } else {
      result = const [];
    }
    return _filteredDirectFiles = result;
  }

  List<GroupedEntries<CategoryNode>> get groupedSubDirs {
    final cached = _groupedSubDirs;
    if (cached != null) return cached;
    return _groupedSubDirs = _groupEntries(
      items: filteredSubDirs,
      nameOf: (n) => n.name,
      dateOf: (n) => n.modifiedTime,
      sizeOf: (n) => n.sizeInBytes,
    );
  }

  List<GroupedEntries<LibraryItem>> get groupedItems {
    final cached = _groupedItems;
    if (cached != null) return cached;
    return _groupedItems = _groupEntries(
      items: filteredAndSortedItems,
      nameOf: (i) => i.info.title,
      dateOf: (i) => i.modifiedTime,
      sizeOf: (i) => i.sizeInBytes,
    );
  }

  List<GroupedEntries<DirectFile>> get groupedFiles {
    final cached = _groupedFiles;
    if (cached != null) return cached;
    return _groupedFiles = _groupEntries(
      items: filteredDirectFiles,
      nameOf: (f) => f.name,
      dateOf: (f) => f.modifiedTime,
      sizeOf: (f) => f.sizeInBytes,
    );
  }

  List<GroupedEntries<T>> _groupEntries<T>({
    required List<T> items,
    required String Function(T) nameOf,
    required DateTime Function(T) dateOf,
    required int Function(T) sizeOf,
  }) {
    if (!groupingEnabled) return [GroupedEntries('', items)];
    if (sortField == SortField.date) {
      final groups = groupByDate<T>(
        items,
        dateOf: dateOf,
        descending: sortOrder == SortOrder.descending,
        mergeSparseDays: mergeDateGroups,
      );
      return [
        for (final group in groups)
          GroupedEntries(
            group.start == group.end
                ? _formatDate(group.start)
                : _formatDateRange(group.start, group.end),
            group.entries,
          ),
      ];
    }
    return groupBy<T>(
      items,
      (entry) => groupKey(nameOf(entry), dateOf(entry), sizeOf(entry)),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year}${Strings.t('year')}${d.month}${Strings.t('month')}'
      '${d.day}${Strings.t('day')}';

  /// 日期范围标签。中文/日文省略重复的年月，英文保留完整两端避免歧义。
  String _formatDateRange(DateTime start, DateTime end) {
    final separator = Strings.t('dateRangeSeparator');
    final startText = _formatDate(start);
    if (Strings.currentLocale == AppLocale.en) {
      return '$startText$separator${_formatDate(end)}';
    }
    if (start.year == end.year && start.month == end.month) {
      return '$startText$separator${end.day}${Strings.t('day')}';
    }
    if (start.year == end.year) {
      return '$startText$separator${end.month}${Strings.t('month')}'
          '${end.day}${Strings.t('day')}';
    }
    return '$startText$separator${_formatDate(end)}';
  }

  /// 按连续相同 key 分组（依赖调用方已排序）。
  static List<GroupedEntries<T>> groupBy<T>(
    List<T> items,
    String Function(T) keyFn,
  ) {
    if (items.isEmpty) return [];
    final result = <GroupedEntries<T>>[];
    String? lastKey;
    List<T>? currentGroup;
    for (final item in items) {
      final key = keyFn(item);
      if (key != lastKey) {
        if (currentGroup != null) {
          result.add(GroupedEntries(lastKey!, currentGroup));
        }
        lastKey = key;
        currentGroup = [item];
      } else {
        currentGroup!.add(item);
      }
    }
    if (currentGroup != null) {
      result.add(GroupedEntries(lastKey!, currentGroup));
    }
    return result;
  }

  String groupKey(String name, DateTime dt, int size) {
    switch (sortField) {
      case SortField.name:
        if (name.isEmpty) return '#';
        final first = name[0].toUpperCase();
        if (RegExp(r'[A-Z]').hasMatch(first)) return first;
        if (RegExp(r'[0-9]').hasMatch(first)) return '0-9';
        return '#';
      case SortField.size:
        final mb = size / (1024 * 1024);
        if (mb < 4) return '< 4 MB';
        if (mb < 8) return '4 - 8 MB';
        if (mb < 16) return '8 - 16 MB';
        if (mb < 32) return '16 - 32 MB';
        if (mb < 64) return '32 - 64 MB';
        if (mb < 128) return '64 - 128 MB';
        if (mb < 256) return '128 - 256 MB';
        if (mb < 512) return '256 - 512 MB';
        if (mb < 1024) return '512 MB - 1 GB';
        if (mb < 2048) return '1 - 2 GB';
        if (mb < 4096) return '2 - 4 GB';
        if (mb < 8192) return '4 - 8 GB';
        if (mb < 16384) return '8 - 16 GB';
        if (mb < 32768) return '16 - 32 GB';
        if (mb < 65536) return '32 - 64 GB';
        return '> 64 GB';
      case SortField.date:
        // 日期分组由 groupByDate 处理；这里保留单日兜底键。
        return _formatDate(dt);
    }
  }

  /// 顶部 class 导航的选项列表，统计当前左侧分类下的项目和文件夹。
  List<MapEntry<String, int>> get classNavOptions {
    final cached = _classNavOptions;
    if (cached != null) return cached;

    final inCategory = itemsInSelectedCategory;
    final inFolders = currentSubDirs;

    int totalCount = inCategory.length + inFolders.length;
    int uncategorizedCount = 0;
    final counts = <String, int>{};

    void add(String key) {
      counts[key] = (counts[key] ?? 0) + 1;
    }

    void addUncategorized() {
      uncategorizedCount++;
    }

    void processInfo(ItemInfo? info) {
      switch (classSource) {
        case ClassSource.creator:
          final v = info?.creator;
          if (v == null || v.isEmpty) {
            addUncategorized();
          } else {
            add(v);
          }
        case ClassSource.type:
          final v = info?.type;
          if (v == null || v.isEmpty) {
            addUncategorized();
          } else {
            add(v);
          }
        case ClassSource.contentrating:
          final v = info?.contentRating;
          if (v == null || v.isEmpty) {
            addUncategorized();
          } else {
            add(v);
          }
        case ClassSource.rating:
          add((info?.rating ?? 0).toString());
        case ClassSource.class_:
          final vals = info?.classes ?? [];
          if (vals.isEmpty) {
            addUncategorized();
          } else {
            for (final v in vals) {
              add(v);
            }
          }
        case ClassSource.tags:
          final vals = info?.tags ?? [];
          if (vals.isEmpty) {
            addUncategorized();
          } else {
            for (final v in vals) {
              add(v);
            }
          }
        case ClassSource.folder:
          break;
      }
    }

    if (classSource == ClassSource.folder) {
      for (final item in inCategory) {
        final key = folderClassKey(item.categoryPath);
        if (key.isEmpty) {
          addUncategorized();
        } else {
          add(key);
        }
      }
    } else {
      for (final item in inCategory) {
        processInfo(item.info);
      }
      for (final node in inFolders) {
        processInfo(node.info);
      }
    }

    final sortedKeys = counts.keys.toList()..sort();

    final entries = <MapEntry<String, int>>[MapEntry(kAllClass, totalCount)];
    if (classSource != ClassSource.rating) {
      entries.add(MapEntry(kUnclassified, uncategorizedCount));
    }
    for (final k in sortedKeys) {
      entries.add(MapEntry(k, counts[k]!));
    }
    return _classNavOptions = entries;
  }

  List<String> get uniqueTypes {
    return _uniqueTypes ??=
        itemsInSelectedCategory
            .map((e) => effectiveInfo(e).type)
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
  }

  List<String> get uniqueContentRatings {
    return _uniqueContentRatings ??=
        itemsInSelectedCategory
            .map((e) => e.info.contentRating)
            .where((r) => r.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
  }

  List<String> get uniqueCreators {
    return _uniqueCreators ??=
        itemsInSelectedCategory
            .map((e) => e.info.creator)
            .where((c) => c != null && c.isNotEmpty)
            .cast<String>()
            .toSet()
            .toList()
          ..sort();
  }

  List<String> get uniqueClasses {
    return _uniqueClasses ??=
        itemsInSelectedCategory.expand((e) => e.info.classes).toSet().toList()
          ..sort();
  }

  List<String> get uniqueTags {
    return _uniqueTags ??=
        itemsInSelectedCategory.expand((e) => e.info.tags).toSet().toList()
          ..sort();
  }

  List<LibraryItem> get filteredAndSortedItems {
    final cached = _filteredAndSortedItems;
    if (cached != null) return cached;
    var result = itemsInSelectedCategory;

    // 1.5 顶部 class 导航筛选（用有效 info 以命中继承值）
    result = classSource == ClassSource.folder
        ? result.where((e) => matchesFolderClass(e.categoryPath)).toList()
        : result.where((e) => matchesClassFilter(effectiveInfo(e))).toList();

    // 2 搜索过滤
    if (searchQuery.isNotEmpty) {
      final parsed = parsedQuery;
      if (!parsed.isEmpty) {
        result = result.where((item) => matchesSearch(item, parsed)).toList();
      }
    }
    // 2.5 内容筛选（分级 / 类型 / 来源 / 标星 四个白名单维度）
    // 来源维度处于「全选」时短路，避免为一次筛选去扫整个库的 .source/
    //（hasSource 首次调用会构建内存集合，见 LibraryState._sourcePaths）。
    final sourceAll = filter.sources.containsAll(ItemFilter.presetSources);
    result = result.where((e) {
      final info = effectiveInfo(e);
      return filter.matchesType(info.type) &&
          filter.matchesRating(info.contentRating) &&
          (sourceAll || filter.matchesSource(hasSource(e))) &&
          filter.matchesStar(info.star);
    }).toList();
    result.sort((a, b) {
      int cmp;
      switch (sortField) {
        case SortField.name:
          cmp = a.info.title.compareTo(b.info.title);
        case SortField.size:
          cmp = a.sizeInBytes.compareTo(b.sizeInBytes);
        case SortField.date:
          cmp = a.modifiedTime.compareTo(b.modifiedTime);
      }
      return sortOrder == SortOrder.ascending ? cmp : -cmp;
    });
    return _filteredAndSortedItems = result;
  }

  bool matchesClassFilter(ItemInfo? info) {
    if (selectedClass == kAllClass) return true;
    switch (classSource) {
      case ClassSource.creator:
        if (selectedClass == kUnclassified) {
          return info?.creator == null || (info?.creator ?? '').isEmpty;
        }
        return info?.creator == selectedClass;
      case ClassSource.type:
        if (selectedClass == kUnclassified) return (info?.type ?? '').isEmpty;
        return info?.type == selectedClass;
      case ClassSource.contentrating:
        if (selectedClass == kUnclassified) {
          return (info?.contentRating ?? '').isEmpty;
        }
        return info?.contentRating == selectedClass;
      case ClassSource.rating:
        return info?.rating.toString() == selectedClass;
      case ClassSource.class_:
        if (selectedClass == kUnclassified) {
          return (info?.classes ?? []).isEmpty;
        }
        return info?.classes.contains(selectedClass) ?? false;
      case ClassSource.tags:
        if (selectedClass == kUnclassified) return (info?.tags ?? []).isEmpty;
        return info?.tags.contains(selectedClass) ?? false;
      case ClassSource.folder:
        return selectedClass == kAllClass;
    }
  }

  /// 文件夹分类基准：当前树选中路径；“全部项目”时以资源库根为基准。
  String folderClassBase() {
    return selectedCategoryPath ?? categoryRoot.path;
  }

  /// 项目所在文件夹相对当前分类基准的键（空串 = 直接位于基准目录）。
  /// 统一转 `/` 分隔并去除尾分隔符；不匹配基准时回退完整路径。
  String folderClassKey(String categoryPath) {
    final base = folderClassBase().replaceAll('\\', '/');
    final cat = categoryPath.replaceAll('\\', '/');
    String strip(String s) => s.replaceFirst(RegExp(r'/+$'), '');
    final b = strip(base).toLowerCase();
    final c = strip(cat);
    if (c.toLowerCase() == b) return '';
    if (c.toLowerCase().startsWith('$b/')) {
      return c.substring(b.length + 1);
    }
    return c;
  }

  bool matchesFolderClass(String categoryPath) {
    if (selectedClass == kAllClass) return true;
    final key = folderClassKey(categoryPath);
    if (selectedClass == kUnclassified) return key.isEmpty;
    return key == selectedClass;
  }

  bool matchesSearch(LibraryItem item, SearchQuery parsed) {
    // hasSource 依赖项目路径（ItemInfo 里没有），只能在这一层算；
    // 只有查询里真的出现 source: 时才去碰缓存。
    final itemHasSource = parsed.qualified.containsKey('source')
        ? hasSource(item)
        : false;
    return matchesSearchForInfo(
      effectiveInfo(item),
      parsed,
      hasSource: itemHasSource,
    );
  }

  /// [hasSource] 只在查询含 `source:` 时有意义；子目录（文件夹）恒为 false
  /// —— 文件夹不是项目，没有“自己的来源”。
  bool matchesSearchForInfo(
    ItemInfo? info,
    SearchQuery parsed, {
    bool hasSource = false,
  }) {
    if (info == null) {
      return parsed.freeTokens.isEmpty && parsed.qualified.isEmpty;
    }
    final i = info;

    // 精确限定（不依赖搜索范围开关）
    for (final e in parsed.qualified.entries) {
      final field = e.key;
      final value = e.value;
      final lv = value.toLowerCase();
      switch (field) {
        case 'uuid':
          if ((i.uuid ?? '').toLowerCase() != lv) return false;
        case 'define':
          if (i.define.toLowerCase() != lv) return false;
        case 'title':
          if (!i.title.toLowerCase().contains(lv)) return false;
        case 'description':
          if (!i.description.toLowerCase().contains(lv)) return false;
        case 'creator':
          if (!(i.creator ?? '').toLowerCase().contains(lv)) return false;
        case 'type':
          if (!i.type.toLowerCase().contains(lv)) return false;
        case 'contentrating':
          if (!i.contentRating.toLowerCase().contains(lv)) return false;
        case 'rating':
          {
            final r = int.tryParse(value);
            if (r == null || i.rating != r) return false;
          }
        case 'class':
          if (!i.classes.any((c) => c.toLowerCase().contains(lv))) {
            return false;
          }
        case 'tags':
          if (!i.tags.any((t) => t.toLowerCase().contains(lv))) return false;
        case 'star':
          {
            final b = parseBool(value);
            if (b == null || i.star != b) return false;
          }
        case 'source':
          {
            final b = parseBool(value);
            if (b == null || hasSource != b) return false;
          }
      }
    }

    // 宽松 token（需命中至少一个开启的范围字段）
    for (final token in parsed.freeTokens) {
      bool tokenMatched = false;
      final lt = token.toLowerCase();
      if (searchScope.isEnabled('uuid') &&
          (i.uuid ?? '').toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('define') &&
          i.define.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('title') &&
          i.title.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('description') &&
          i.description.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('creator') &&
          (i.creator ?? '').toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('type') &&
          i.type.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('contentrating') &&
          i.contentRating.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched && searchScope.isEnabled('rating')) {
        final r = int.tryParse(token);
        if (r != null && i.rating == r) tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('class') &&
          i.classes.any((c) => c.toLowerCase().contains(lt))) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          searchScope.isEnabled('tags') &&
          i.tags.any((t) => t.toLowerCase().contains(lt))) {
        tokenMatched = true;
      }
      if (!tokenMatched && searchScope.isEnabled('star')) {
        final b = parseBool(token);
        if (b != null && i.star == b) tokenMatched = true;
      }
      if (!tokenMatched) return false;
    }

    return true;
  }

  static bool? parseBool(String value) {
    switch (value.toLowerCase()) {
      case 'true':
      case 'yes':
      case '1':
        return true;
      case 'false':
      case 'no':
      case '0':
        return false;
      default:
        return null;
    }
  }

  /// 判断 item 是否有自己的 info.json（5 个可继承字段任一非哨兵值）。
  static bool hasOwnInfo(LibraryItem item) {
    final i = item.info;
    return i.type.isNotEmpty ||
        i.contentRating.isNotEmpty ||
        i.rating > 0 ||
        i.classes.isNotEmpty ||
        i.tags.isNotEmpty;
  }

  /// 获取父文件夹的 ItemInfo。
  ItemInfo? parentInfoOf(String categoryPath) {
    return categoryRoot.findByPath(categoryPath)?.info;
  }

  /// 获取 item 的有效 info：三链回退（自身 → 父文件夹 → 硬编码保底）。
  /// - 有自身 info.json → 不继承父文件夹，仅空字段走硬编码保底。
  /// - 无自身 info.json → 从父文件夹继承 5 个字段，再走硬编码保底。
  ItemInfo effectiveInfo(LibraryItem item) {
    if (hasOwnInfo(item)) {
      return item.info.inheritedFrom(ItemInfo.hardcodedDefaults);
    }
    final parentInfo = parentInfoOf(item.categoryPath);
    return item.info
        .inheritedFrom(parentInfo ?? ItemInfo.hardcodedDefaults)
        .inheritedFrom(ItemInfo.hardcodedDefaults);
  }
}
