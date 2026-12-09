import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/category_node.dart';
import '../models/library_item.dart';
import '../models/item_info.dart';
import '../models/direct_file.dart';
import '../models/subproject_entry.dart';
import '../models/search_query.dart';
import '../models/snapshot_meta.dart';
import '../services/library_scanner.dart';
import '../services/settings_service.dart';
import '../services/subproject_service.dart';
import '../services/snapshot_service.dart';
import '../services/source_service.dart';
import '../services/translations.dart';

class GroupedEntries<T> {
  final String groupLabel;
  final List<T> entries;
  const GroupedEntries(this.groupLabel, this.entries);
}

/// 子项目懒加载状态（按项目路径缓存）。
class SubprojectLoadState {
  final bool loading;
  final bool loaded;
  final List<SubprojectEntry> entries;
  final bool truncated;
  final String? error;

  const SubprojectLoadState({
    this.loading = false,
    this.loaded = false,
    this.entries = const [],
    this.truncated = false,
    this.error,
  });
}

enum SortField { name, size, date }

enum SortOrder { ascending, descending }

class LibraryState extends ChangeNotifier {
  static const kAllClass = '__all__';
  static const kUnclassified = '__unclass__';
  CategoryNode _categoryRoot = CategoryNode(path: '', name: '');
  List<LibraryItem> _allItems = [];
  Map<String, LibraryItem> _itemByUuid = {};
  final Map<String, SubprojectLoadState> _subprojectCache = {};
  // 反向引用索引：被引用目标的 uuid -> 引用它的项目列表（references 反查）。
  Map<String, List<LibraryItem>> _referrersByUuid = {};
  bool _isLoading = true;
  String? _error;

  String _currentRootPath = '';

  String _searchQuery = '';
  SearchScope _searchScope = SearchScope.defaults();
  ClassSource _classSource = ClassSource.class_;
  ItemFilter _filter = ItemFilter.all();
  String? _selectedCategoryPath; // null=全部，否则为文件夹绝对路径
  String _selectedClass = kAllClass;
  SortField _sortField = SortField.name;
  SortOrder _sortOrder = SortOrder.ascending;
  bool _groupingEnabled = false;

  LibraryItem? _selectedItem;
  CategoryNode? _selectedFolder; // 选中的文件夹节点（用于右侧显示文件夹 info）
  DirectFile? _selectedFile;

  // 左侧文件夹树的展开状态（已从 widget 层上移，便于刷新/编辑后保留）。
  final Set<String> _expandedPaths = {};

  bool _initialized = false;

  // ===== 快照模式 =====
  // 进入快照后，浏览/搜索/筛选等只读功能照常工作；所有写操作与
  // 内置打开能力通过 canEdit / isSnapshotMode 门禁禁用（UI 层 toast 提示）。
  bool _snapshotMode = false;
  SnapshotMeta? _activeSnapshot;
  Map<String, List<SnapshotFileEntry>> _snapshotItemFiles = {};

  /// 快照内联的来源信息（tree.json item 节点 'source' 字段），
  /// 键为 item.path；供来源管理页在快照模式下只读展示。
  Map<String, Map<String, dynamic>> _snapshotSourceData = {};

  /// 当前快照的 tree.json 格式版本：>= 2 表示记录了子目录内容（可逐层下钻），
  /// 1（旧快照）只能浏览项目顶层。见 `snapshotSupportsNestedBrowsing`。
  int _snapshotTreeVersion = 1;

  bool _fileBrowserVisible = false;
  bool _showSystemFiles = false;
  double _copyProgress = -1;
  String _copyStatus = '';

  /// 复制进度条显示控制：延迟显示（快速复制不弹条）、完成态短暂停留。
  /// [_copyBarShown] 为进度条是否已真正显示；[_lastCopyValue] 记录
  /// 延迟显示期间的最新进度值；[_copySeq] 防止旧的延迟隐藏回调
  /// 误隐藏新一轮复制的进度条。
  bool _copyBarShown = false;
  double _lastCopyValue = 0.0;
  int _copySeq = 0;
  Timer? _copyShowTimer;
  static const Duration _copyShowDelay = Duration(milliseconds: 200);
  static const Duration _copyCompleteDelay = Duration(seconds: 1);
  bool _disposed = false;

  /// 是否有带自身 DropTarget 的模态对话框（如创建项目对话框）正处于打开状态。
  /// 打开时，底层的网格区/底部文件面板不应再显示拖放高亮或接收拖放。
  bool get modalDropActive => _modalDropActive;
  void setModalDropActive(bool value) {
    if (_modalDropActive == value) return;
    _modalDropActive = value;
    notifyListeners();
  }

  /// 是否有带自身 DropTarget 的模态对话框（如创建项目对话框）正处于打开状态。
  /// 打开时，底层的网格区/底部文件面板不应再显示拖放高亮或接收拖放，避免叠加误亮/误复制。
  bool _modalDropActive = false;

  final Set<String> _selectedPaths = {};
  String? _selectionAnchorPath;

  // 文件夹多选状态（与项目多选分开，二者互斥）
  final Set<String> _selectedFolderPaths = {};
  String? _folderSelectionAnchorPath;

  // 底部文件面板多选状态（与项目/文件夹多选互斥）
  final Set<String> _selectedBrowserPaths = {};
  String? _browserSelectionAnchorPath;

  // R-18 网格预览图的解锁状态：纯内存，不落盘；刷新/切库等由 scan/rescan 清空。
  final Set<String> _revealedR18Paths = {};
  int _r18RevealVersion = 0;

  int get r18RevealVersion => _r18RevealVersion;

  bool isR18Revealed(String path) => _revealedR18Paths.contains(path);

  void revealR18(String path) {
    if (_revealedR18Paths.add(path)) {
      _r18RevealVersion++;
      notifyListeners();
    }
  }

  /// 清空已解锁的 R-18 预览图。不主动通知，调用方通常已在刷新流程中。
  void clearR18Reveals() {
    if (_revealedR18Paths.isEmpty) return;
    _revealedR18Paths.clear();
    _r18RevealVersion++;
  }

  // ===== Fingerprint-based cache for computed lists =====
  // Avoids re-running where/sort/groupBy on every frame during drag.
  int _dataVersion = 0;
  void _bumpDataVersion() => _dataVersion++;

  String get _dataFingerprint {
    return '$_dataVersion|'
        '${identityHashCode(_allItems)}|'
        '${identityHashCode(_categoryRoot)}|'
        '${_selectedCategoryPath ?? ''}|'
        '${_expandedPaths.hashCode}|'
        '$_selectedClass|'
        '$_classSource|'
        '$_searchQuery|'
        '${identityHashCode(_searchScope)}|'
        '${_filter.types.hashCode}|${_filter.ratings.hashCode}|'
        '${_filter.sources.hashCode}|${_filter.stars.hashCode}|'
        '$_sortField|$_sortOrder|'
        '$_groupingEnabled';
  }

  List<LibraryItem>? _cachedFilteredItems;
  String? _cachedFilteredItemsKey;
  List<CategoryNode>? _cachedFilteredSubDirs;
  String? _cachedFilteredSubDirsKey;
  List<DirectFile>? _cachedFilteredFiles;
  String? _cachedFilteredFilesKey;
  List<GroupedEntries<CategoryNode>>? _cachedGroupedSubDirs;
  String? _cachedGroupedSubDirsKey;
  List<GroupedEntries<LibraryItem>>? _cachedGroupedItems;
  String? _cachedGroupedItemsKey;
  List<GroupedEntries<DirectFile>>? _cachedGroupedFiles;
  String? _cachedGroupedFilesKey;

  /// 「有来源项目」集合（纯内存缓存，**不落盘**）。
  ///
  /// 键只看数据版本 + 项目列表，见 [_sourcePaths]：绝不能挂到
  /// [_dataFingerprint] 上（那个含搜索词，敲一个字符就会让缓存失效重扫）。
  Set<String>? _sourcePathsCache;
  String? _sourcePathsCacheKey;

  bool get isLoading => _isLoading;
  String? get error => _error;
  String get currentRootPath => _currentRootPath;

  /// 是否处于快照预览模式（只读）。
  bool get isSnapshotMode => _snapshotMode;
  SnapshotMeta? get activeSnapshot => _activeSnapshot;

  /// 快照中记录的文件清单（key=目录绝对路径）。
  ///
  /// 含每个项目的根目录；若快照格式版本 >= 2，还含项目内各层子目录，
  /// 供文件面板按"当前目录"查表、逐层下钻浏览（只读虚拟列表）。
  Map<String, List<SnapshotFileEntry>> get snapshotItemFiles =>
      _snapshotItemFiles;

  /// 快照内联的来源信息（键为 item.path，值为 source.json 全文 + 附件清单）。
  Map<String, Map<String, dynamic>> get snapshotSourceData =>
      _snapshotSourceData;

  /// 当前快照是否记录了子目录内容（格式版本 >= 2）。
  /// 旧快照只能浏览项目顶层，进入文件夹时应给出"请重新创建快照"的提示。
  bool get snapshotSupportsNestedBrowsing =>
      _snapshotMode &&
      _snapshotTreeVersion >= SnapshotService.treeVersionWithNested;

  /// 快照模式禁止一切编辑/写操作。
  bool get canEdit => !_snapshotMode;
  String get searchQuery => _searchQuery;
  SearchScope get searchScope => _searchScope;
  ClassSource get classSource => _classSource;
  ItemFilter get itemFilter => _filter;
  bool get groupingEnabled => _groupingEnabled;
  double get copyProgress => _copyProgress;
  String get copyStatus => _copyStatus;
  String? get selectedCategoryPath => _selectedCategoryPath;
  String? get selectedCategoryName {
    if (_selectedCategoryPath == null) return null;
    return _categoryRoot.findByPath(_selectedCategoryPath!)?.name;
  }

  String get selectedClass => _selectedClass;
  SortField get sortField => _sortField;
  SortOrder get sortOrder => _sortOrder;
  LibraryItem? get selectedItem => _selectedItem;
  CategoryNode? get selectedFolder => _selectedFolder;
  DirectFile? get selectedFile => _selectedFile;
  Set<String> get expandedPaths => Set.unmodifiable(_expandedPaths);
  Set<String> get selectedPaths => Set.unmodifiable(_selectedPaths);
  Set<String> get selectedFolderPaths => Set.unmodifiable(_selectedFolderPaths);
  Set<String> get selectedBrowserPaths =>
      Set.unmodifiable(_selectedBrowserPaths);

  CategoryNode get categoryRoot => _categoryRoot;

  List<LibraryItem> get selectedItems =>
      _allItems.where((e) => _selectedPaths.contains(e.path)).toList();

  List<CategoryNode> get selectedFolders => _selectedFolderPaths
      .map((p) => _categoryRoot.findByPath(p))
      .whereType<CategoryNode>()
      .toList();

  /// 当前选中文件夹是否在中间区显示"直接子文件夹 + 直接项目"。
  /// - null（全部项目）：不显示子文件夹。
  /// - 根目录：无展开概念，恒显示直接内容。
  /// - 普通文件夹：折叠时不显示子文件夹（中间区递归显示其全部项目），
  ///   展开时显示直接子文件夹 + 直接项目。
  bool get _selectedShowsSubDirs {
    if (_selectedCategoryPath == null) return false;
    if (_selectedCategoryPath == _categoryRoot.path) return true;
    return _expandedPaths.contains(_selectedCategoryPath!);
  }

  /// 当前选中分类下的项目集合（供网格与 class 导航统一取数）。
  /// - null（全部项目）：全库。
  /// - 文件夹展开 / 根目录：仅直接项目。
  /// - 文件夹折叠：该文件夹下所有递归项目。
  List<LibraryItem> get _itemsInSelectedCategory {
    if (_selectedCategoryPath == null) return _allItems;
    if (_selectedShowsSubDirs) {
      return _allItems
          .where((e) => e.categoryPath == _selectedCategoryPath)
          .toList();
    }
    final node = _categoryRoot.findByPath(_selectedCategoryPath!);
    if (node == null) {
      // 节点已不存在（如刚被删/改名），回退到精确匹配。
      return _allItems
          .where((e) => e.categoryPath == _selectedCategoryPath)
          .toList();
    }
    final paths = node.allItems.map((e) => e.path).toSet();
    return _allItems.where((e) => paths.contains(e.path)).toList();
  }

  /// 当前选中文件夹的直接子文件夹。
  /// 仅当展开态下（或选中根目录）才返回；折叠/"全部"时返回空。
  List<CategoryNode> get currentSubDirs {
    if (!_selectedShowsSubDirs) return [];
    final node = _categoryRoot.findByPath(_selectedCategoryPath!);
    final result = node?.subDirs ?? [];
    return result.toList()..sort((a, b) {
      final cmp = a.name.compareTo(b.name);
      return _sortOrder == SortOrder.ascending ? cmp : -cmp;
    });
  }

  /// 当前选中分类下的直接文件（逻辑与 _itemsInSelectedCategory 对等）。
  /// - null（全部项目）：全库。
  /// - 文件夹展开 / 根目录：仅直接文件。
  /// - 文件夹折叠：该文件夹下所有递归文件。
  List<DirectFile> get currentDirectFiles {
    List<DirectFile> result;
    if (_selectedCategoryPath == null) {
      result = _categoryRoot.allFiles;
    } else if (_selectedShowsSubDirs) {
      final node = _categoryRoot.findByPath(_selectedCategoryPath!);
      result = node?.files.toList() ?? [];
    } else {
      final node = _categoryRoot.findByPath(_selectedCategoryPath!);
      result = node?.allFiles ?? [];
    }
    return result..sort((a, b) {
      int cmp;
      switch (_sortField) {
        case SortField.name:
          cmp = a.name.compareTo(b.name);
        case SortField.size:
          cmp = a.sizeInBytes.compareTo(b.sizeInBytes);
        case SortField.date:
          cmp = a.modifiedTime.compareTo(b.modifiedTime);
      }
      return _sortOrder == SortOrder.ascending ? cmp : -cmp;
    });
  }

  List<CategoryNode> get filteredSubDirs {
    final key = _dataFingerprint;
    if (key == _cachedFilteredSubDirsKey && _cachedFilteredSubDirs != null) {
      return _cachedFilteredSubDirs!;
    }
    var result = currentSubDirs;
    if (_classSource != ClassSource.folder) {
      result = result.where((n) => _matchesClassFilter(n.info)).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final parsed = SearchQuery.parse(
        _searchQuery,
        knownFields: SearchScope.qualifiedFields,
      );
      if (!parsed.isEmpty) {
        result = result
            .where((n) => _matchesSearchForInfo(n.info, parsed))
            .toList();
      }
    }
    _cachedFilteredSubDirs = result;
    _cachedFilteredSubDirsKey = key;
    return result;
  }

  List<DirectFile> get filteredDirectFiles {
    final key = _dataFingerprint;
    if (key == _cachedFilteredFilesKey && _cachedFilteredFiles != null) {
      return _cachedFilteredFiles!;
    }
    List<DirectFile> result;
    if (_searchQuery.isNotEmpty) {
      result = const [];
    } else if (_selectedClass == kAllClass || _selectedClass == kUnclassified) {
      result = currentDirectFiles;
    } else {
      result = const [];
    }
    _cachedFilteredFiles = result;
    _cachedFilteredFilesKey = key;
    return result;
  }

  List<GroupedEntries<CategoryNode>> get groupedSubDirs {
    final key = _dataFingerprint;
    if (key == _cachedGroupedSubDirsKey && _cachedGroupedSubDirs != null) {
      return _cachedGroupedSubDirs!;
    }
    final result = !_groupingEnabled
        ? [GroupedEntries('', filteredSubDirs)]
        : _groupBy(
            filteredSubDirs,
            (n) => _groupKey(n.name, n.modifiedTime, n.sizeInBytes),
          );
    _cachedGroupedSubDirs = result;
    _cachedGroupedSubDirsKey = key;
    return result;
  }

  List<GroupedEntries<LibraryItem>> get groupedItems {
    final key = _dataFingerprint;
    if (key == _cachedGroupedItemsKey && _cachedGroupedItems != null) {
      return _cachedGroupedItems!;
    }
    final result = !_groupingEnabled
        ? [GroupedEntries('', filteredAndSortedItems)]
        : _groupBy(
            filteredAndSortedItems,
            (i) => _groupKey(i.info.title, i.modifiedTime, i.sizeInBytes),
          );
    _cachedGroupedItems = result;
    _cachedGroupedItemsKey = key;
    return result;
  }

  List<GroupedEntries<DirectFile>> get groupedFiles {
    final key = _dataFingerprint;
    if (key == _cachedGroupedFilesKey && _cachedGroupedFiles != null) {
      return _cachedGroupedFiles!;
    }
    final result = !_groupingEnabled
        ? [GroupedEntries('', filteredDirectFiles)]
        : _groupBy(
            filteredDirectFiles,
            (f) => _groupKey(f.name, f.modifiedTime, f.sizeInBytes),
          );
    _cachedGroupedFiles = result;
    _cachedGroupedFilesKey = key;
    return result;
  }

  List<GroupedEntries<T>> _groupBy<T>(List<T> items, String Function(T) keyFn) {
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

  String _groupKey(String name, DateTime dt, int size) {
    switch (_sortField) {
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
        return '${dt.year}${Strings.t('year')}${dt.month}${Strings.t('month')}${dt.day}${Strings.t('day')}';
    }
  }

  /// 顶部 class 导航的选项列表，统计当前左侧分类下的项目和文件夹。
  List<MapEntry<String, int>> get classNavOptions {
    final inCategory = _itemsInSelectedCategory;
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
      switch (_classSource) {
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

    if (_classSource == ClassSource.folder) {
      for (final item in inCategory) {
        final key = _folderClassKey(item.categoryPath);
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
    if (_classSource != ClassSource.rating) {
      entries.add(MapEntry(kUnclassified, uncategorizedCount));
    }
    for (final k in sortedKeys) {
      entries.add(MapEntry(k, counts[k]!));
    }
    return entries;
  }

  List<String> get uniqueTypes {
    return _itemsInSelectedCategory
        .map((e) => effectiveInfo(e).type)
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  List<String> get uniqueContentRatings {
    return _itemsInSelectedCategory
        .map((e) => e.info.contentRating)
        .where((r) => r.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  List<String> get uniqueCreators {
    return _itemsInSelectedCategory
        .map((e) => e.info.creator)
        .where((c) => c != null && c.isNotEmpty)
        .cast<String>()
        .toSet()
        .toList()
      ..sort();
  }

  List<String> get uniqueClasses {
    return _itemsInSelectedCategory
        .expand((e) => e.info.classes)
        .toSet()
        .toList()
      ..sort();
  }

  List<String> get uniqueTags {
    return _itemsInSelectedCategory.expand((e) => e.info.tags).toSet().toList()
      ..sort();
  }

  List<LibraryItem> get filteredAndSortedItems {
    final key = _dataFingerprint;
    if (key == _cachedFilteredItemsKey && _cachedFilteredItems != null) {
      return _cachedFilteredItems!;
    }
    var result = _itemsInSelectedCategory;

    // 1.5 顶部 class 导航筛选（用有效 info 以命中继承值）
    result = _classSource == ClassSource.folder
        ? result.where((e) => _matchesFolderClass(e.categoryPath)).toList()
        : result.where((e) => _matchesClassFilter(effectiveInfo(e))).toList();

    // 2 鎼滅储杩囨护
    if (_searchQuery.isNotEmpty) {
      final parsed = SearchQuery.parse(
        _searchQuery,
        knownFields: SearchScope.qualifiedFields,
      );
      if (!parsed.isEmpty) {
        result = result.where((item) => _matchesSearch(item, parsed)).toList();
      }
    }
    // 2.5 内容筛选（分级 / 类型 / 来源 / 标星 四个白名单维度）
    // 来源维度处于「全选」时短路，避免为一次筛选去扫整个库的 .source/
    //（itemHasSource 首次调用会构建内存集合，见 [_sourcePaths]）。
    final sourceAll = _filter.sources.containsAll(ItemFilter.presetSources);
    result = result.where((e) {
      final info = effectiveInfo(e);
      return _filter.matchesType(info.type) &&
          _filter.matchesRating(info.contentRating) &&
          (sourceAll || _filter.matchesSource(itemHasSource(e))) &&
          _filter.matchesStar(info.star);
    }).toList();
    result.sort((a, b) {
      int cmp;
      switch (_sortField) {
        case SortField.name:
          cmp = a.info.title.compareTo(b.info.title);
        case SortField.size:
          cmp = a.sizeInBytes.compareTo(b.sizeInBytes);
        case SortField.date:
          cmp = a.modifiedTime.compareTo(b.modifiedTime);
      }
      return _sortOrder == SortOrder.ascending ? cmp : -cmp;
    });
    _cachedFilteredItems = result;
    _cachedFilteredItemsKey = key;
    return result;
  }

  bool _matchesClassFilter(ItemInfo? info) {
    if (_selectedClass == kAllClass) return true;
    switch (_classSource) {
      case ClassSource.creator:
        if (_selectedClass == kUnclassified) {
          return info?.creator == null || (info?.creator ?? '').isEmpty;
        }
        return info?.creator == _selectedClass;
      case ClassSource.type:
        if (_selectedClass == kUnclassified) return (info?.type ?? '').isEmpty;
        return info?.type == _selectedClass;
      case ClassSource.contentrating:
        if (_selectedClass == kUnclassified) {
          return (info?.contentRating ?? '').isEmpty;
        }
        return info?.contentRating == _selectedClass;
      case ClassSource.rating:
        return info?.rating.toString() == _selectedClass;
      case ClassSource.class_:
        if (_selectedClass == kUnclassified) {
          return (info?.classes ?? []).isEmpty;
        }
        return info?.classes.contains(_selectedClass) ?? false;
      case ClassSource.tags:
        if (_selectedClass == kUnclassified) return (info?.tags ?? []).isEmpty;
        return info?.tags.contains(_selectedClass) ?? false;
      case ClassSource.folder:
        return _selectedClass == kAllClass;
    }
  }

  /// 文件夹分类基准：当前树选中路径；"全部项目"时以资源库根为基准。
  String _folderClassBase() {
    final selected = _selectedCategoryPath;
    return selected ?? _categoryRoot.path;
  }

  /// 项目所在文件夹相对当前分类基准的键（空串 = 直接位于基准目录）。
  /// 统一转 `/` 分隔并去除尾分隔符；不匹配基准时回退完整路径。
  String _folderClassKey(String categoryPath) {
    final base = _folderClassBase().replaceAll('\\', '/');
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

  bool _matchesFolderClass(String categoryPath) {
    if (_selectedClass == kAllClass) return true;
    final key = _folderClassKey(categoryPath);
    if (_selectedClass == kUnclassified) return key.isEmpty;
    return key == _selectedClass;
  }

  /// 项目是否有来源：磁盘上存在 `.source/` 目录。
  ///
  /// 判定口径与文件面板里的「来源信息」磁贴（`FileBrowserPanel._showSourceTile`）
  /// 完全一致；快照模式则看快照是否内联了该项目的来源数据。
  /// 供内容筛选、`source:` 搜索与网格的来源徽章共用。
  bool itemHasSource(LibraryItem item) {
    if (_snapshotMode) return _snapshotSourceData.containsKey(item.path);
    return _sourcePaths().contains(item.path);
  }

  /// 惰性构建「有来源项目」路径集合，按数据版本缓存（内存，不落盘）。
  ///
  /// 代价是每条项目一次 `existsSync`；只在真的用到（筛选维度被收窄、
  /// 查询里出现 `source:`、来源徽章开启）时才会构建，之后按版本命中缓存。
  Set<String> _sourcePaths() {
    final key = '$_dataVersion|${identityHashCode(_allItems)}';
    final cached = _sourcePathsCache;
    if (cached != null && key == _sourcePathsCacheKey) return cached;
    final out = <String>{};
    for (final it in _allItems) {
      if (SourceService.hasSourceDir(it.path)) out.add(it.path);
    }
    _sourcePathsCache = out;
    _sourcePathsCacheKey = key;
    return out;
  }

  /// 丢弃「有来源项目」缓存。来源管理页返回后由 UI 调用 —— 刚创建的
  /// `.source/` 不必等下一次整库重扫就能参与筛选与徽章显示。
  void invalidateSourceCache() {
    _sourcePathsCache = null;
    _sourcePathsCacheKey = null;
  }

  /// 版本历史写入后通知界面刷新（文件面板的“版本”磁贴需要重新判定）。
  void notifyVersionHistoryChanged() {
    notifyListeners();
  }

  bool _matchesSearch(LibraryItem item, SearchQuery parsed) {
    // hasSource 依赖项目路径（ItemInfo 里没有），只能在这一层算；
    // 只有查询里真的出现 source: 时才去碰缓存。
    final hasSource = parsed.qualified.containsKey('source')
        ? itemHasSource(item)
        : false;
    return _matchesSearchForInfo(
      effectiveInfo(item),
      parsed,
      hasSource: hasSource,
    );
  }

  /// [hasSource] 只在查询含 `source:` 时有意义；子目录（文件夹）恒为 false
  /// —— 文件夹不是项目，没有"自己的来源"。
  bool _matchesSearchForInfo(
    ItemInfo? info,
    SearchQuery parsed, {
    bool hasSource = false,
  }) {
    if (info == null) {
      return parsed.freeTokens.isEmpty && parsed.qualified.isEmpty;
    }
    final i = info;

    // 绮惧噯闄愬畾 (涓嶄緷璧栨悳绱㈣寖鍥村紑鍏?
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
          if (!i.classes.any((c) => c.toLowerCase().contains(lv))) return false;
        case 'tags':
          if (!i.tags.any((t) => t.toLowerCase().contains(lv))) return false;
        case 'star':
          {
            final b = _parseBool(value);
            if (b == null || i.star != b) return false;
          }
        case 'source':
          {
            final b = _parseBool(value);
            if (b == null || hasSource != b) return false;
          }
      }
    }

    // 瀹芥澗 token (闇€鍛戒腑鑷冲皯涓€涓紑鍚殑鑼冨洿瀛楁)
    for (final token in parsed.freeTokens) {
      bool tokenMatched = false;
      final lt = token.toLowerCase();
      if (_searchScope.isEnabled('uuid') &&
          (i.uuid ?? '').toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('define') &&
          i.define.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('title') &&
          i.title.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('description') &&
          i.description.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('creator') &&
          (i.creator ?? '').toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('type') &&
          i.type.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('contentrating') &&
          i.contentRating.toLowerCase().contains(lt)) {
        tokenMatched = true;
      }
      if (!tokenMatched && _searchScope.isEnabled('rating')) {
        final r = int.tryParse(token);
        if (r != null && i.rating == r) tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('class') &&
          i.classes.any((c) => c.toLowerCase().contains(lt))) {
        tokenMatched = true;
      }
      if (!tokenMatched &&
          _searchScope.isEnabled('tags') &&
          i.tags.any((t) => t.toLowerCase().contains(lt))) {
        tokenMatched = true;
      }
      if (!tokenMatched && _searchScope.isEnabled('star')) {
        final b = _parseBool(token);
        if (b != null && i.star == b) tokenMatched = true;
      }
      if (!tokenMatched) return false;
    }

    return true;
  }

  static bool? _parseBool(String value) {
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
  static bool _hasOwnInfo(LibraryItem item) {
    final i = item.info;
    return i.type.isNotEmpty ||
        i.contentRating.isNotEmpty ||
        i.rating > 0 ||
        i.classes.isNotEmpty ||
        i.tags.isNotEmpty;
  }

  /// 获取父文件夹的 ItemInfo。
  ItemInfo? parentInfoOf(String categoryPath) {
    return _categoryRoot.findByPath(categoryPath)?.info;
  }

  /// 获取 item 的有效 info：三链回退（自身 → 父文件夹 → 硬编码保底）。
  /// - 有自身 info.json → 不继承父文件夹，仅空字段走硬编码保底。
  /// - 无自身 info.json → 从父文件夹继承 5 个字段，再走硬编码保底。
  ItemInfo effectiveInfo(LibraryItem item) {
    if (_hasOwnInfo(item)) {
      return item.info.inheritedFrom(ItemInfo.hardcodedDefaults);
    }
    final parentInfo = parentInfoOf(item.categoryPath);
    return item.info
        .inheritedFrom(parentInfo ?? ItemInfo.hardcodedDefaults)
        .inheritedFrom(ItemInfo.hardcodedDefaults);
  }

  bool get fileBrowserVisible => _fileBrowserVisible;
  bool get showSystemFiles => _showSystemFiles;

  void showFileBrowser() {
    _fileBrowserVisible = true;
    notifyListeners();
  }

  void hideFileBrowser() {
    _fileBrowserVisible = false;
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    notifyListeners();
  }

  void toggleSystemFiles() {
    _showSystemFiles = !_showSystemFiles;
    SettingsService.saveShowSystemFiles(_showSystemFiles);
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setSearchScope(SearchScope scope) {
    _searchScope = scope;
    notifyListeners();
  }

  void setClassSource(ClassSource source) {
    _classSource = source;
    _selectedClass = kAllClass;
    SettingsService.saveClassSource(source);
    notifyListeners();
  }

  void setGroupingEnabled(bool v) {
    _groupingEnabled = v;
    SettingsService.saveGroupingEnabled(v);
    notifyListeners();
  }

  /// 更新内容筛选（分级 + 类型白名单），即时持久化。
  void setItemFilter(ItemFilter filter) {
    _filter = filter;
    _bumpDataVersion();
    SettingsService.saveItemFilter(filter);
    notifyListeners();
  }

  /// 选中左侧文件夹（null=全部）。
  void setSelectedCategory(String? path) {
    _selectedCategoryPath = path;
    _selectedClass = kAllClass;
    _selectedItem = null;
    _selectedFolder = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _fileBrowserVisible = false;
    if (path != null) {
      _selectedFolder = _categoryRoot.findByPath(path);
    }
    notifyListeners();
  }

  /// 在左侧目录树中定位并选中 [folderPath]，同时自动展开所有祖先节点，
  /// 并清空项目和文件夹的选中状态。
  void locateInTree(String folderPath) {
    final ancestors = _categoryRoot.ancestorPaths(folderPath);
    _expandedPaths.addAll(ancestors);
    _selectedCategoryPath = folderPath;
    _selectedClass = kAllClass;
    _selectedItem = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _selectedFolder = _categoryRoot.findByPath(folderPath);
    _fileBrowserVisible = false;
    notifyListeners();
  }

  /// 切换左侧文件夹节点的展开/收起状态。
  void toggleExpand(String path) {
    if (_expandedPaths.contains(path)) {
      _expandedPaths.remove(path);
    } else {
      _expandedPaths.add(path);
    }
    _bumpDataVersion();
    notifyListeners();
  }

  void setSelectedClass(String className) {
    _selectedClass = className;
    _selectedItem = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _fileBrowserVisible = false;
    notifyListeners();
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final (field, order) = await SettingsService.loadSortPreferences();
    _sortField = field;
    _sortOrder = order;
    _searchScope = await SettingsService.loadSearchScope();
    _classSource = await SettingsService.loadClassSource();
    _groupingEnabled = await SettingsService.loadGroupingEnabled();
    _showSystemFiles = await SettingsService.loadShowSystemFiles();
    _filter = await SettingsService.loadItemFilter();
    notifyListeners();
  }

  void setSortField(SortField field) {
    _sortField = field;
    SettingsService.saveSortPreferences(_sortField, _sortOrder);
    notifyListeners();
  }

  void toggleSortOrder() {
    _sortOrder = _sortOrder == SortOrder.ascending
        ? SortOrder.descending
        : SortOrder.ascending;
    SettingsService.saveSortPreferences(_sortField, _sortOrder);
    notifyListeners();
  }

  void setSelectedItem(LibraryItem item) {
    if (_selectedItem?.path != item.path) {
      _selectedBrowserPaths.clear();
      _browserSelectionAnchorPath = null;
    }
    _selectedItem = item;
    _selectedFolder = null;
    _selectedFile = null;
    _selectedPaths
      ..clear()
      ..add(item.path);
    _selectionAnchorPath = item.path;
    _selectedFolderPaths.clear();
    _fileBrowserVisible = true;
    notifyListeners();
  }

  /// 选中一个文件夹节点（用于单击文件夹卡片：显示文件夹 info，不进底部）。
  void setSelectedFolder(CategoryNode node) {
    _selectedFolder = node;
    _selectedItem = null;
    _selectedFile = null;
    _selectedPaths.clear();
    _selectedFolderPaths
      ..clear()
      ..add(node.path);
    _folderSelectionAnchorPath = node.path;
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _fileBrowserVisible = false;
    notifyListeners();
  }

  void setSelectedFile(DirectFile file) {
    _selectedFile = file;
    _selectedItem = null;
    _selectedFolder = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _fileBrowserVisible = false;
    notifyListeners();
  }

  /// 清除所有卡片选中状态（点击网格空白处调用），对齐 Windows 资源管理器行为。
  ///
  /// 右侧面板回退到显示当前所在文件夹的 info（与点击左侧文件夹树一致）：
  /// [_selectedFolder] 重新指向当前 [_selectedCategoryPath] 对应的节点；
  /// 若当前为"全部"视图（[_selectedCategoryPath] == null）则为 null，显示空状态。
  void clearSelection() {
    _selectedItem = null;
    _selectedFile = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectionAnchorPath = null;
    _folderSelectionAnchorPath = null;
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _fileBrowserVisible = false;
    _selectedFolder = _selectedCategoryPath == null
        ? null
        : _categoryRoot.findByPath(_selectedCategoryPath!);
    notifyListeners();
  }

  bool isFolderSelected(String path) => _selectedFolderPaths.contains(path);

  void toggleFolderSelection(CategoryNode node) {
    if (_selectedFolderPaths.contains(node.path)) {
      _selectedFolderPaths.remove(node.path);
      if (_selectedFolder?.path == node.path) _selectedFolder = null;
    } else {
      _selectedFolderPaths.add(node.path);
      _selectedFolder = node;
      _folderSelectionAnchorPath = node.path;
    }
    _selectedItem = null;
    _selectedPaths.clear();
    _fileBrowserVisible = false;
    notifyListeners();
  }

  void selectFolderRange(CategoryNode node, List<CategoryNode> currentList) {
    if (_folderSelectionAnchorPath == null) {
      setSelectedFolder(node);
      return;
    }
    final anchorIndex = currentList.indexWhere(
      (e) => e.path == _folderSelectionAnchorPath,
    );
    final targetIndex = currentList.indexWhere((e) => e.path == node.path);
    if (anchorIndex == -1 || targetIndex == -1) {
      setSelectedFolder(node);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;

    _selectedFolderPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1).map((e) => e.path));
    _selectedFolder = node;
    _selectedItem = null;
    _selectedPaths.clear();
    _fileBrowserVisible = false;
    notifyListeners();
  }

  void selectAllFolders(List<CategoryNode> currentList) {
    _selectedFolderPaths
      ..clear()
      ..addAll(currentList.map((e) => e.path));
    _selectedFolder = currentList.isNotEmpty ? currentList.last : null;
    _selectedItem = null;
    _selectedPaths.clear();
    _fileBrowserVisible = false;
    notifyListeners();
  }

  void selectFolderForContextMenu(CategoryNode node) {
    if (!_selectedFolderPaths.contains(node.path)) {
      _selectedFolderPaths
        ..clear()
        ..add(node.path);
      _selectedFolder = node;
      _selectedItem = null;
      _selectedPaths.clear();
      notifyListeners();
    }
  }

  // ====== 底部文件面板多选 ======

  bool isBrowserSelected(String path) => _selectedBrowserPaths.contains(path);

  void setSelectedBrowserFile(String path) {
    _selectedBrowserPaths
      ..clear()
      ..add(path);
    _browserSelectionAnchorPath = path;
    notifyListeners();
  }

  void toggleBrowserSelection(String path) {
    if (_selectedBrowserPaths.contains(path)) {
      _selectedBrowserPaths.remove(path);
    } else {
      _selectedBrowserPaths.add(path);
      _browserSelectionAnchorPath = path;
    }
    notifyListeners();
  }

  void selectBrowserRange(String path, List<String> currentList) {
    if (_browserSelectionAnchorPath == null) {
      setSelectedBrowserFile(path);
      return;
    }
    final anchorIndex = currentList.indexOf(_browserSelectionAnchorPath!);
    final targetIndex = currentList.indexOf(path);
    if (anchorIndex == -1 || targetIndex == -1) {
      setSelectedBrowserFile(path);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;
    _selectedBrowserPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1));
    notifyListeners();
  }

  void selectAllBrowserFiles(List<String> currentList) {
    _selectedBrowserPaths
      ..clear()
      ..addAll(currentList);
    _browserSelectionAnchorPath = currentList.isNotEmpty
        ? currentList.last
        : null;
    notifyListeners();
  }

  void selectBrowserForContextMenu(String path) {
    if (!_selectedBrowserPaths.contains(path)) {
      _selectedBrowserPaths
        ..clear()
        ..add(path);
      _browserSelectionAnchorPath = path;
      notifyListeners();
    }
  }

  void clearBrowserSelection() {
    if (_selectedBrowserPaths.isEmpty && _browserSelectionAnchorPath == null) {
      return;
    }
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    notifyListeners();
  }

  /// 拖入：将一组文件/文件夹复制到 [destDir]，处理同名冲突，完成后刷新面板。
  Future<void> copyFilesToDirectory(
    List<String> srcPaths,
    String destDir,
  ) async {
    if (!canEdit) return;
    if (srcPaths.isEmpty) return;
    // 过滤掉已在目标目录内的源路径（防止拖入自身导致重复复制）
    final destNorm = destDir.replaceAll('\\', '/');
    final filtered = srcPaths.where((src) {
      final s = src.replaceAll('\\', '/');
      if (s == destNorm) return false;
      return !s.startsWith('$destNorm/');
    }).toList();
    if (filtered.isEmpty) return;
    startCopy('Copying ${filtered.length} item(s)...');
    await _copyAll(filtered, destDir);
    showCopyComplete('Copy complete');
  }

  /// 通过 uuid 选中引用目标。找不到返回 false，调用方提示。
  bool selectByUuid(String uuid) {
    final item = _itemByUuid[uuid];
    if (item == null) return false;
    setSelectedItem(item);
    return true;
  }

  /// 通过 uuid 查找主库项目。
  LibraryItem? itemByUuid(String uuid) => _itemByUuid[uuid];

  /// 主库全部项目（引用选择器使用）。
  List<LibraryItem> get allItems => List.unmodifiable(_allItems);

  /// 反向引用：返回所有 info.references 指向 [uuid] 的项目。
  List<LibraryItem> itemsReferencing(String uuid) {
    if (uuid.isEmpty) return const [];
    return _referrersByUuid[uuid] ?? const [];
  }

  /// 确保项目有 uuid；引用选择器选中无 uuid 的项目时按需生成。
  Future<String?> ensureItemUuid(String itemPath) async {
    final index = _allItems.indexWhere((e) => e.path == itemPath);
    if (index == -1) return null;
    final oldItem = _allItems[index];
    final existing = oldItem.info.uuid;
    if (existing != null && existing.isNotEmpty) return existing;

    final uuid = const Uuid().v4();
    final newInfo = oldItem.info.copyWith(uuid: uuid);
    try {
      final jsonFile = File('$itemPath${Platform.pathSeparator}info.json');
      await jsonFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(newInfo.toJson()),
        encoding: utf8,
      );
    } catch (_) {
      return null;
    }

    _allItems[index] = LibraryItem(
      category: oldItem.category,
      categoryPath: oldItem.categoryPath,
      folderName: oldItem.folderName,
      path: oldItem.path,
      info: newInfo,
      previewPath: oldItem.previewPath,
      sizeInBytes: oldItem.sizeInBytes,
      modifiedTime: oldItem.modifiedTime,
      subprojects: oldItem.subprojects,
      subprojectsTruncated: oldItem.subprojectsTruncated,
    );
    if (_selectedItem?.path == itemPath) {
      _selectedItem = _allItems[index];
    }
    _rebuildUuidIndex();
    _bumpDataVersion();
    notifyListeners();
    return uuid;
  }

  /// 已缓存的子项目加载状态；null 表示还没加载。
  SubprojectLoadState? subprojectsOf(String itemPath) =>
      _subprojectCache[itemPath];

  /// 懒加载指定项目的子项目。只会在打开“引用”标签页等需要的时机调用。
  Future<void> ensureSubprojects(String itemPath) async {
    if (_snapshotMode) return;
    final cached = _subprojectCache[itemPath];
    if (cached != null && (cached.loading || cached.loaded)) return;

    _subprojectCache[itemPath] = const SubprojectLoadState(loading: true);
    notifyListeners();

    try {
      final result = await SubprojectService.scan(itemPath);
      _subprojectCache[itemPath] = SubprojectLoadState(
        loaded: true,
        entries: result.entries,
        truncated: result.truncated,
      );
    } catch (e) {
      _subprojectCache[itemPath] = SubprojectLoadState(
        loaded: true,
        error: e.toString(),
      );
    }
    notifyListeners();
  }

  /// 清空子项目懒加载缓存（重新扫描、文件变化后调用）。
  void invalidateSubprojects() {
    if (_subprojectCache.isEmpty) return;
    _subprojectCache.clear();
    notifyListeners();
  }

  /// 打开子项目：即时构建临时 LibraryItem 并选中。
  Future<bool> selectSubproject(SubprojectEntry entry) async {
    if (_snapshotMode) return false;
    final dir = Directory(entry.path);
    if (!await dir.exists()) return false;
    try {
      final item = await LibraryScanner().buildSingleItem(
        category: _baseName(entry.parentPath),
        categoryPath: entry.parentPath,
        folderName: _baseName(entry.path),
        itemPath: entry.path,
      );
      setSelectedItem(item);
      return true;
    } catch (_) {
      return false;
    }
  }

  String _baseName(String p) => p.replaceAll('\\', '/').split('/').last;

  void toggleItemSelection(LibraryItem item) {
    if (_selectedPaths.contains(item.path)) {
      _selectedPaths.remove(item.path);
      if (_selectedItem?.path == item.path) _selectedItem = null;
    } else {
      _selectedPaths.add(item.path);
      _selectedItem = item;
      _selectionAnchorPath = item.path;
    }
    _selectedFolderPaths.clear();
    _selectedFolder = null;
    notifyListeners();
  }

  void selectRange(LibraryItem item, List<LibraryItem> currentList) {
    if (_selectionAnchorPath == null) {
      setSelectedItem(item);
      return;
    }

    final anchorIndex = currentList.indexWhere(
      (e) => e.path == _selectionAnchorPath,
    );
    final targetIndex = currentList.indexWhere((e) => e.path == item.path);
    if (anchorIndex == -1 || targetIndex == -1) {
      setSelectedItem(item);
      return;
    }

    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;

    _selectedPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1).map((e) => e.path));
    _selectedItem = item;
    _selectedFolderPaths.clear();
    _selectedFolder = null;
    notifyListeners();
  }

  void selectAll(List<LibraryItem> currentList) {
    _selectedPaths
      ..clear()
      ..addAll(currentList.map((e) => e.path));
    _selectedItem = currentList.isNotEmpty ? currentList.last : null;
    _selectedFolderPaths.clear();
    _selectedFolder = null;
    notifyListeners();
  }

  void selectItemForContextMenu(LibraryItem item) {
    if (!_selectedPaths.contains(item.path)) {
      _selectedPaths
        ..clear()
        ..add(item.path);
      _selectedItem = item;
      _selectedFolderPaths.clear();
      _selectedFolder = null;
      notifyListeners();
    }
  }

  bool isItemSelected(String path) => _selectedPaths.contains(path);

  /// 保存单项编辑结果：用新的 ItemInfo 替换对应项目的 info，并写回 info.json。
  /// uuid 为空时自动生成。
  Future<bool> saveItemInfo(String itemPath, ItemInfo newInfo) async {
    if (!canEdit) return false;
    final index = _allItems.indexWhere((e) => e.path == itemPath);
    if (index == -1) return false;

    // uuid 为空时自动生成
    ItemInfo finalInfo = newInfo;
    if (newInfo.uuid == null || newInfo.uuid!.isEmpty) {
      finalInfo = newInfo.copyWith(uuid: const Uuid().v4());
    }

    final jsonFile = File('$itemPath${Platform.pathSeparator}info.json');
    await jsonFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(finalInfo.toJson()),
    );

    final oldItem = _allItems[index];
    final defineChanged = oldItem.info.define != finalInfo.define;

    _allItems[index] = LibraryItem(
      category: oldItem.category,
      categoryPath: oldItem.categoryPath,
      folderName: oldItem.folderName,
      path: oldItem.path,
      info: finalInfo,
      previewPath: oldItem.previewPath,
      sizeInBytes: oldItem.sizeInBytes,
      modifiedTime: oldItem.modifiedTime,
      subprojects: oldItem.subprojects,
      subprojectsTruncated: oldItem.subprojectsTruncated,
    );
    _rebuildUuidIndex();
    _bumpDataVersion();

    if (_selectedItem?.path == itemPath) {
      _selectedItem = _allItems[index];
    }

    notifyListeners();

    // define changed (item/dir/hide switch) -- rescan to update tree
    return defineChanged;
  }

  /// 延迟显示复制进度条：几十毫秒内完成的快速复制不弹进度条
  /// （文件直接出现在网格/面板里即为反馈），只有复制持续超过
  /// [_copyShowDelay] 才真正显示。
  void startCopy(String message) {
    _copySeq++;
    _copyStatus = message;
    _copyBarShown = false;
    _lastCopyValue = 0.0;
    _copyProgress = -1;
    final seq = _copySeq;
    _copyShowTimer?.cancel();
    _copyShowTimer = Timer(_copyShowDelay, () {
      if (_disposed || seq != _copySeq) return;
      _copyBarShown = true;
      _copyProgress = _lastCopyValue;
      notifyListeners();
    });
    notifyListeners();
  }

  void updateCopyProgress(double value, String message) {
    _copyStatus = message;
    _lastCopyValue = value;
    // 进度条尚未显示（延迟期内）时保持隐藏，由定时器统一置为可见
    if (_copyBarShown) {
      _copyProgress = value;
      notifyListeners();
    }
  }

  void showCopyComplete(String message) {
    _copyShowTimer?.cancel();
    if (_disposed) return;
    final seq = _copySeq;
    _copyProgress = 1.0;
    _copyStatus = message;
    notifyListeners();
    Future.delayed(_copyCompleteDelay, () {
      if (_disposed || seq != _copySeq) return;
      _copyProgress = -1;
      _copyStatus = '';
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _copyShowTimer?.cancel();
    super.dispose();
  }

  Future<void> _copySingle(
    String src,
    String dest, {
    void Function()? onFileDone,
  }) async {
    final entity = FileSystemEntity.typeSync(src);
    if (entity == FileSystemEntityType.directory) {
      await _copyDirectory(
        Directory(src),
        Directory(dest),
        onFileDone: onFileDone,
      );
    } else {
      // 目标父目录可能不存在（如拖入已被删除的项目文件夹），先创建再复制。
      await File(dest).parent.create(recursive: true);
      await File(src).copy(dest);
      onFileDone?.call();
    }
  }

  Future<void> _copyDirectory(
    Directory src,
    Directory dest, {
    void Function()? onFileDone,
  }) async {
    await dest.create(recursive: true);
    await for (final entity in src.list()) {
      if (entity is File) {
        final relative = entity.path.substring(src.path.length + 1);
        await entity.copy("${dest.path}${Platform.pathSeparator}$relative");
        onFileDone?.call();
      } else if (entity is Directory) {
        final relative = entity.path.substring(src.path.length + 1);
        await _copyDirectory(
          entity,
          Directory("${dest.path}${Platform.pathSeparator}$relative"),
          onFileDone: onFileDone,
        );
      }
    }
  }

  /// 统计路径下的文件总数（目录递归统计；单文件计 1）。
  Future<int> _countFiles(String path) async {
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.directory) {
      return 1;
    }
    var count = 0;
    try {
      await for (final entity in Directory(path).list()) {
        if (entity is File) {
          count++;
        } else if (entity is Directory) {
          count += await _countFiles(entity.path);
        }
      }
    } catch (_) {}
    return count;
  }

  /// 复制全部导入项到 [destDir]：先统计总文件数，按文件粒度汇报进度
  /// （文件夹内逐文件推进，进度 = 已完成文件 / 总文件数）。
  Future<void> _copyAll(List<String> srcPaths, String destDir) async {
    var total = 0;
    for (final src in srcPaths) {
      total += await _countFiles(src);
    }
    if (total <= 0) total = 1;
    var done = 0;
    for (final src in srcPaths) {
      final srcName = src.replaceAll('\\', '/').split('/').last;
      final dest = _uniqueName(destDir, srcName);
      try {
        await _copySingle(
          src,
          dest,
          onFileDone: () {
            done++;
            updateCopyProgress(done / total, 'Copying $srcName ($done/$total)');
          },
        );
      } catch (e) {
        debugPrint('copy error for $src: $e');
      }
    }
  }

  String _uniqueName(String destDir, String name) {
    final dest = "$destDir${Platform.pathSeparator}$name";
    if (!Directory(dest).existsSync() && !File(dest).existsSync()) return dest;
    final dotIndex = name.lastIndexOf('.');
    final base = dotIndex > 0 ? name.substring(0, dotIndex) : name;
    final ext = dotIndex > 0 ? name.substring(dotIndex) : '';
    int counter = 1;
    while (true) {
      final alt = "$destDir${Platform.pathSeparator}${base}_$counter$ext";
      if (!Directory(alt).existsSync() && !File(alt).existsSync()) return alt;
      counter++;
    }
  }

  Future<String?> createItem({
    required String parentPath,
    required String folderName,
    required ItemInfo info,
    Uint8List? croppedImage,
    List<String> importedPaths = const [],
  }) async {
    if (!canEdit) return null;
    final safeName = folderName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    String itemPath = '$parentPath${Platform.pathSeparator}$safeName';
    if (Directory(itemPath).existsSync()) {
      int counter = 1;
      do {
        itemPath = '$parentPath${Platform.pathSeparator}${safeName}_$counter';
        counter++;
      } while (Directory(itemPath).existsSync());
    }
    try {
      await Directory(itemPath).create(recursive: true);
      ItemInfo finalInfo = info;
      if (info.uuid == null || info.uuid!.isEmpty) {
        finalInfo = info.copyWith(uuid: const Uuid().v4());
      }
      if (croppedImage != null) {
        final previewFile = File(
          '$itemPath${Platform.pathSeparator}preview.png',
        );
        await previewFile.writeAsBytes(croppedImage);
        finalInfo = finalInfo.copyWith(preview: 'preview.png');
      }
      final jsonFile = File('$itemPath${Platform.pathSeparator}info.json');
      await jsonFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(finalInfo.toJson()),
      );
      if (importedPaths.isNotEmpty) {
        startCopy("Copying ${importedPaths.length} item(s)...");
        await _copyAll(importedPaths, itemPath);
        showCopyComplete("Copy complete");
      }
      await rescan();
      return itemPath;
    } catch (e) {
      debugPrint('createItem error: $e');
      return null;
    }
  }

  /// 保存文件夹（CategoryNode）的 info.json。返回 define 是否变化（需重扫）。
  Future<bool> saveFolderInfo(String folderPath, ItemInfo newInfo) async {
    if (!canEdit) return false;
    // uuid 为空时自动生成
    ItemInfo finalInfo = newInfo;
    if (newInfo.uuid == null || newInfo.uuid!.isEmpty) {
      finalInfo = newInfo.copyWith(uuid: const Uuid().v4());
    }

    final jsonFile = File('$folderPath${Platform.pathSeparator}info.json');
    await jsonFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(finalInfo.toJson()),
    );

    // 更新树中的节点 info
    final node = _categoryRoot.findByPath(folderPath);
    final defineChanged = node?.info?.define != finalInfo.define;
    if (node != null) {
      _categoryRoot = _updateFolderInfoInTree(
        _categoryRoot,
        folderPath,
        finalInfo,
      );
    }
    if (_selectedFolder?.path == folderPath) {
      _selectedFolder = _categoryRoot.findByPath(folderPath);
    }
    _bumpDataVersion();
    notifyListeners();
    return defineChanged;
  }

  /// 递归更新树中某节点 info（不可变树需重建根）。
  CategoryNode _updateFolderInfoInTree(
    CategoryNode node,
    String targetPath,
    ItemInfo newInfo,
  ) {
    if (node.path == targetPath) {
      return node.copyWith(info: newInfo);
    }
    final newSubDirs = node.subDirs
        .map((sub) => _updateFolderInfoInTree(sub, targetPath, newInfo))
        .toList();
    return node.copyWith(subDirs: newSubDirs);
  }

  /// 鎵归噺缂栬緫:瀵规墍鏈夐€変腑椤瑰簲鐢ㄥ悓涓€鎵瑰瓧娈靛彉鏇淬€?
  /// 列表字段（tags/classes/references）支持 overwrite/append/remove 模式。
  /// 返回是否有 define 变化（需要重扫）。
  Future<bool> batchEditItems({
    required List<String> itemPaths,
    String? description,
    String? creator,
    String? type,
    String? contentRating,
    int? rating,
    List<String>? tags,
    List<String>? classes,
    List<String>? references,
    String? define,
    String? preview,
    bool? star,
    String classMode = 'overwrite',
    String tagsMode = 'overwrite',
    String referenceMode = 'overwrite',
  }) async {
    if (!canEdit) return false;
    bool anyDefineChanged = false;

    for (final path in itemPaths) {
      final index = _allItems.indexWhere((e) => e.path == path);
      if (index == -1) continue;
      final oldItem = _allItems[index];
      // 与单编辑一致：先取当前有效 info（父级继承 + 硬编码保底）作为底稿，
      // 再应用批量修改，避免把未勾选的继承值改回默认哨兵值。
      final base = effectiveInfo(oldItem);

      if (base.define != (define ?? base.define)) {
        anyDefineChanged = true;
      }

      ItemInfo newInfo = base.copyWith(
        description: description,
        creator: creator,
        type: type,
        contentRating: contentRating,
        rating: rating,
        tags: _mergeList(base.tags, tags, tagsMode),
        classes: _mergeList(base.classes, classes, classMode),
        references: _mergeReferences(
          base.references,
          references,
          referenceMode,
        ),
        define: define,
        preview: preview,
        star: star,
      );

      // uuid 为空时自动生成
      if (newInfo.uuid == null || newInfo.uuid!.isEmpty) {
        newInfo = newInfo.copyWith(uuid: const Uuid().v4());
      }

      final jsonFile = File('$path${Platform.pathSeparator}info.json');
      await jsonFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(newInfo.toJson()),
      );

      _allItems[index] = LibraryItem(
        category: oldItem.category,
        categoryPath: oldItem.categoryPath,
        folderName: oldItem.folderName,
        path: oldItem.path,
        info: newInfo,
        previewPath: oldItem.previewPath,
        sizeInBytes: oldItem.sizeInBytes,
        modifiedTime: oldItem.modifiedTime,
        subprojects: oldItem.subprojects,
        subprojectsTruncated: oldItem.subprojectsTruncated,
      );

      if (_selectedItem?.path == path) {
        _selectedItem = _allItems[index];
      }
    }
    _rebuildUuidIndex();
    _bumpDataVersion();
    notifyListeners();
    return anyDefineChanged;
  }

  /// 批量编辑文件夹：与 batchEditItems 字段对齐，用于多选文件夹卡片后的批量编辑。
  Future<bool> batchEditFolders({
    required List<String> folderPaths,
    String? description,
    String? creator,
    String? type,
    String? contentRating,
    int? rating,
    List<String>? tags,
    List<String>? classes,
    List<String>? references,
    String? define,
    String? preview,
    bool? star,
    String classMode = 'overwrite',
    String tagsMode = 'overwrite',
    String referenceMode = 'overwrite',
  }) async {
    if (!canEdit) return false;
    bool anyDefineChanged = false;

    for (final path in folderPaths) {
      final node = _categoryRoot.findByPath(path);
      final base = node?.info ?? ItemInfo.defaults(_baseName(path));

      if (base.define != (define ?? base.define)) {
        anyDefineChanged = true;
      }

      ItemInfo newInfo = base.copyWith(
        description: description,
        creator: creator,
        type: type,
        contentRating: contentRating,
        rating: rating,
        tags: _mergeList(base.tags, tags, tagsMode),
        classes: _mergeList(base.classes, classes, classMode),
        references: _mergeReferences(
          base.references,
          references,
          referenceMode,
        ),
        define: define,
        preview: preview,
        star: star,
      );

      // uuid 为空时自动生成
      if (newInfo.uuid == null || newInfo.uuid!.isEmpty) {
        newInfo = newInfo.copyWith(uuid: const Uuid().v4());
      }

      final jsonFile = File('$path${Platform.pathSeparator}info.json');
      await jsonFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(newInfo.toJson()),
      );

      _categoryRoot = _updateFolderInfoInTree(_categoryRoot, path, newInfo);

      if (_selectedFolder?.path == path) {
        _selectedFolder = _categoryRoot.findByPath(path);
      }
    }
    _bumpDataVersion();
    notifyListeners();
    return anyDefineChanged;
  }

  List<String> _mergeList(
    List<String> oldList,
    List<String>? newList,
    String mode,
  ) {
    if (newList == null) return oldList;
    switch (mode) {
      case 'overwrite':
        return newList;
      case 'append':
        return newList.isEmpty ? oldList : {...oldList, ...newList}.toList();
      case 'remove':
        return newList.isEmpty
            ? oldList
            : oldList.where((e) => !newList.contains(e)).toList();
      default:
        return oldList;
    }
  }

  List<String> _mergeReferences(
    List<String> oldList,
    List<String>? newList,
    String mode,
  ) {
    if (newList == null) return oldList;

    List<String> normalized(Iterable<String> values) {
      final result = <String>[];
      final seen = <String>{};
      for (final raw in values) {
        final value = raw.trim();
        if (value.isEmpty || !seen.add(value)) continue;
        result.add(value);
      }
      return result;
    }

    switch (mode) {
      case 'overwrite':
        return normalized(newList);
      case 'append':
        return normalized([...oldList, ...newList]);
      case 'remove':
        final removeKeys = newList.map((e) => e.trim()).toSet();
        return oldList.where((e) => !removeKeys.contains(e)).toList();
      default:
        return oldList;
    }
  }

  void _rebuildUuidIndex() {
    _itemByUuid = {
      for (final item in _allItems)
        if (item.info.uuid != null && item.info.uuid!.isNotEmpty)
          item.info.uuid!: item,
    };
    // 同步构建反向引用索引：遍历每个项目的 references，把该项目登记为
    // 目标 uuid 的“引用者”。子项目不参与主库反向索引。
    final referrers = <String, List<LibraryItem>>{};
    for (final item in _allItems) {
      final seen = <String>{};
      for (final uuid in item.info.references) {
        if (uuid.isEmpty || !seen.add(uuid)) continue;
        referrers.putIfAbsent(uuid, () => []).add(item);
      }
    }
    _referrersByUuid = referrers;
  }

  /// 重命名项目文件夹内的某个文件或子文件夹，重命名后刷新文件面板
  Future<String?> renameFile(String oldPath, String newName) async {
    if (!canEdit) return Strings.t('snapshotNotSupported');
    try {
      final sep = oldPath.contains('\\') ? '\\' : '/';
      final dirParts = oldPath.split(sep);
      final parentDir = dirParts.take(dirParts.length - 1).join(sep);
      final newPath = '$parentDir$sep$newName';
      final type = await FileSystemEntity.type(oldPath);
      if (type == FileSystemEntityType.directory) {
        await Directory(oldPath).rename(newPath);
      } else {
        await File(oldPath).rename(newPath);
      }
      // 更新缓存中的文件条目（直接文件）
      if (type != FileSystemEntityType.directory) {
        final node = _categoryRoot.findByPath(parentDir);
        if (node != null) {
          final idx = node.files.indexWhere((f) => f.path == oldPath);
          if (idx != -1) {
            final old = node.files[idx];
            node.files[idx] = DirectFile(
              path: newPath,
              name: newName,
              sizeInBytes: old.sizeInBytes,
              modifiedTime: old.modifiedTime,
            );
          }
        }
      }
      _bumpDataVersion();
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  /// 创建当前资源库的快照（序列化内存树 + 采集文件清单 + 处理预览图），
  /// 复用复制进度条机制展示进度（先阶段提示，再"处理预览图 x/y"）。
  /// 文件清单是否递归记录子目录，由设置项决定（见 loadSnapshotNestedFiles）。
  /// 返回创建的 SnapshotMeta；失败返回 null。
  Future<SnapshotMeta?> createSnapshot({
    required String name,
    required String note,
  }) async {
    if (_currentRootPath.isEmpty || _snapshotMode) return null;
    final rootPath = _currentRootPath;
    final nestedFiles = await SettingsService.loadSnapshotNestedFiles();
    startCopy(Strings.t('snapshotCreating'));
    try {
      final meta = await SnapshotService.create(
        sourcePath: rootPath,
        root: _categoryRoot,
        name: name,
        note: note,
        nestedFiles: nestedFiles,
        enumeratingMessage: nestedFiles ? Strings.t('snapshotEnumerating') : '',
        onProgress: (done, total, title) {
          // total <= 0 表示阶段提示（耗时最长的文件采集阶段），无逐项进度
          if (total <= 0) {
            updateCopyProgress(
              1.0,
              title.isEmpty ? Strings.t('snapshotCreating') : title,
            );
            return;
          }
          updateCopyProgress(
            done / total,
            done >= total
                ? Strings.t('snapshotCreating')
                : Strings.tn('snapshotPreviewProgress', {
                    'done': '$done',
                    'total': '$total',
                    'title': title,
                  }),
          );
        },
      );
      showCopyComplete(
        meta == null
            ? Strings.t('snapshotCreateFailed')
            : Strings.t('snapshotCreated'),
      );
      return meta;
    } catch (e) {
      showCopyComplete(Strings.t('snapshotCreateFailed'));
      return null;
    }
  }

  /// 进入快照预览模式：还原树到内存（_currentRootPath 保留为源库路径，
  /// 供左键切库/右键菜单按当前库列快照/返回时重扫源库）。
  Future<bool> loadSnapshot(SnapshotMeta meta) async {
    final tree = await SnapshotService.load(meta);
    if (tree == null) return false;
    clearR18Reveals();
    _subprojectCache.clear();
    _snapshotMode = true;
    _activeSnapshot = meta;
    _snapshotItemFiles = tree.itemFiles;
    _snapshotSourceData = tree.sourceData;
    _snapshotTreeVersion = tree.version;
    _currentRootPath = meta.sourcePath;
    _categoryRoot = tree.root;
    _allItems = _categoryRoot.allItems;
    _rebuildUuidIndex();
    _bumpDataVersion();
    _isLoading = false;
    _error = null;
    _selectedCategoryPath = null;
    _selectedClass = kAllClass;
    _selectedItem = null;
    _selectedFolder = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _expandedPaths.clear();
    _fileBrowserVisible = false;
    notifyListeners();
    return true;
  }

  /// 退出快照模式，返回源资源库。源路径已不存在时进入"未选择资源库"状态，
  /// 并返回 false（调用方可提示用户）。
  Future<bool> exitSnapshot() async {
    if (!_snapshotMode) return true;
    _snapshotMode = false;
    _activeSnapshot = null;
    _snapshotItemFiles = {};
    _snapshotSourceData = {};
    _snapshotTreeVersion = 1;
    _snapshotCreatingCleanup();
    final source = _currentRootPath;
    if (source.isNotEmpty && Directory(source).existsSync()) {
      await scan(source);
      return true;
    }
    _currentRootPath = '';
    markNoLibrarySelected();
    return false;
  }

  /// 退出快照时的清理钩子（当前无额外状态需要清理，保留供后续扩展）。
  void _snapshotCreatingCleanup() {}

  Future<void> scan(String rootDir) async {
    clearR18Reveals();
    _subprojectCache.clear();
    _currentRootPath = rootDir;
    // 切库/重扫天然退出快照模式
    _snapshotMode = false;
    _activeSnapshot = null;
    _snapshotItemFiles = {};
    _snapshotSourceData = {};
    _snapshotTreeVersion = 1;
    _isLoading = true;
    _error = null;
    _selectedCategoryPath = null;
    _selectedClass = kAllClass;
    _selectedItem = null;
    _selectedFolder = null;
    _selectedPaths.clear();
    _selectedFolderPaths.clear();
    _selectedBrowserPaths.clear();
    _browserSelectionAnchorPath = null;
    _expandedPaths.clear();
    _fileBrowserVisible = false;
    notifyListeners();

    try {
      _categoryRoot = await LibraryScanner().scanAll(rootDir);
      _allItems = _categoryRoot.allItems;
      _rebuildUuidIndex();
      _bumpDataVersion();
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 重扫当前资源库，保留当前选中的分类路径和搜索（不跳回开头）。
  /// 用于 define 变化后刷新树结构。
  Future<void> rescan() async {
    if (_currentRootPath.isEmpty) return;
    clearR18Reveals();
    _subprojectCache.clear();
    final keepCategoryPath = _selectedCategoryPath;
    final keepSearch = _searchQuery;
    _isLoading = true;
    notifyListeners();

    try {
      _categoryRoot = await LibraryScanner().scanAll(_currentRootPath);
      _allItems = _categoryRoot.allItems;
      _rebuildUuidIndex();
      _bumpDataVersion();
      // 保留展开态，仅清理已不存在的路径（文件夹可能被删/改名）。
      _expandedPaths.removeWhere((p) => _categoryRoot.findByPath(p) == null);
      // 恢复分类路径（若新树里不存在则置 null）
      if (keepCategoryPath != null &&
          _categoryRoot.findByPath(keepCategoryPath) == null) {
        _selectedCategoryPath = null;
      } else {
        _selectedCategoryPath = keepCategoryPath;
      }
      _selectedFolder = _selectedCategoryPath == null
          ? null
          : _categoryRoot.findByPath(_selectedCategoryPath!);
      _selectedItem = null;
      _selectedPaths.clear();
      _selectedFolderPaths.clear();
      _selectedBrowserPaths.clear();
      _browserSelectionAnchorPath = null;
      _fileBrowserVisible = false;
      _searchQuery = keepSearch;
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void markNoLibrarySelected() {
    clearR18Reveals();
    _isLoading = false;
    notifyListeners();
  }
}
