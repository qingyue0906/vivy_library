import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_query.dart';
import 'package:vivy_library/providers/library_types.dart';
import 'package:vivy_library/services/settings_service.dart';
import 'package:vivy_library/services/translations.dart';

const _rootPath = r'C:\lib';
const _folderPath = r'C:\lib\category';

ItemInfo _info({
  String title = '',
  String description = '',
  String type = '',
  String contentRating = '',
  int rating = 0,
  List<String> tags = const [],
  List<String> classes = const [],
  String? creator,
  bool star = false,
  String? uuid,
}) {
  return ItemInfo(
    title: title,
    description: description,
    type: type,
    contentRating: contentRating,
    rating: rating,
    tags: tags,
    classes: classes,
    creator: creator,
    star: star,
    uuid: uuid,
  );
}

LibraryItem _item({
  required String name,
  required ItemInfo info,
  String categoryPath = _folderPath,
  int size = 10,
  DateTime? modified,
}) {
  return LibraryItem(
    category: 'category',
    categoryPath: categoryPath,
    folderName: name,
    path: '$categoryPath\\$name',
    info: info,
    sizeInBytes: size,
    modifiedTime: modified ?? DateTime(2026, 1, 1),
  );
}

LibraryQuery _query({
  CategoryNode? categoryRoot,
  required List<LibraryItem> allItems,
  String? selectedCategoryPath,
  Set<String> expandedPaths = const {},
  String selectedClass = kAllClass,
  ClassSource classSource = ClassSource.class_,
  String searchQuery = '',
  SearchScope? searchScope,
  ItemFilter? filter,
  SortField sortField = SortField.name,
  SortOrder sortOrder = SortOrder.ascending,
  bool groupingEnabled = false,
  bool mergeDateGroups = true,
  bool Function(LibraryItem item)? hasSource,
}) {
  return LibraryQuery(
    categoryRoot:
        categoryRoot ?? const CategoryNode(path: _rootPath, name: 'root'),
    allItems: allItems,
    selectedCategoryPath: selectedCategoryPath,
    expandedPaths: expandedPaths,
    selectedClass: selectedClass,
    classSource: classSource,
    searchQuery: searchQuery,
    searchScope: searchScope ?? SearchScope.defaults(),
    filter: filter ?? ItemFilter.all(),
    sortField: sortField,
    sortOrder: sortOrder,
    groupingEnabled: groupingEnabled,
    mergeDateGroups: mergeDateGroups,
    hasSource: hasSource ?? (_) => false,
  );
}

void main() {
  group('effectiveInfo 三级继承', () {
    test('无自身 info 时继承父文件夹，再回退硬编码默认', () {
      final parentInfo = _info(
        type: 'video',
        contentRating: 'R-18',
        rating: 8,
        classes: ['Collection'],
        tags: ['tag-a'],
      );
      final parent = CategoryNode(
        path: _folderPath,
        name: 'category',
        info: parentInfo,
        items: [
          _item(
            name: 'child',
            info: _info(title: 'child'),
          ),
        ],
      );
      final root = CategoryNode(
        path: _rootPath,
        name: 'root',
        subDirs: [parent],
      );
      final child = parent.items.first;
      final query = _query(categoryRoot: root, allItems: [child]);

      final effective = query.effectiveInfo(child);
      expect(effective.type, 'video');
      expect(effective.contentRating, 'R-18');
      expect(effective.rating, 8);
      expect(effective.classes, ['Collection']);
      expect(effective.tags, ['tag-a']);
    });

    test('有自身 info 时不继承父文件夹，仅空字段回退硬编码默认', () {
      final parentInfo = _info(
        type: 'video',
        rating: 8,
        classes: ['ParentClass'],
      );
      final parent = CategoryNode(
        path: _folderPath,
        name: 'category',
        info: parentInfo,
      );
      final root = CategoryNode(
        path: _rootPath,
        name: 'root',
        subDirs: [parent],
      );
      final own = _item(
        name: 'own',
        info: _info(type: 'music', rating: 3, classes: ['OwnClass']),
      );
      final query = _query(categoryRoot: root, allItems: [own]);

      final effective = query.effectiveInfo(own);
      expect(effective.type, 'music');
      expect(effective.rating, 3);
      expect(effective.classes, ['OwnClass']);
      // 空的分级与标签回退硬编码默认，而不是父文件夹。
      expect(effective.contentRating, ItemInfo.hardcodedDefaults.contentRating);
      expect(effective.tags, ItemInfo.hardcodedDefaults.tags);
    });

    test('无自身 info 且无父文件夹时使用硬编码默认', () {
      final item = _item(name: 'orphan', info: _info());
      final query = _query(allItems: [item]);

      final effective = query.effectiveInfo(item);
      expect(effective.type, ItemInfo.hardcodedDefaults.type);
      expect(effective.contentRating, ItemInfo.hardcodedDefaults.contentRating);
      expect(effective.rating, ItemInfo.hardcodedDefaults.rating);
    });
  });

  group('搜索匹配', () {
    test('默认范围命中标题、描述、创作者、分类、标签', () {
      final items = [
        _item(
          name: 'a',
          info: _info(title: 'Alpha'),
        ),
        _item(
          name: 'b',
          info: _info(description: 'alpha in description'),
        ),
        _item(
          name: 'c',
          info: _info(creator: 'Alpha Creator'),
        ),
        _item(
          name: 'd',
          info: _info(classes: ['AlphaClass']),
        ),
        _item(
          name: 'e',
          info: _info(tags: ['alpha-tag']),
        ),
        _item(
          name: 'f',
          info: _info(type: 'alpha'),
        ),
      ];
      final query = _query(allItems: items, searchQuery: 'alpha');

      final titles = query.filteredAndSortedItems
          .map((e) => e.folderName)
          .toList();
      expect(titles, unorderedEquals(['a', 'b', 'c', 'd', 'e']));
    });

    test('搜索范围关闭时字段不参与宽松匹配', () {
      final item = _item(
        name: 'a',
        info: _info(type: 'video'),
      );
      final query = _query(
        allItems: [item],
        searchQuery: 'video',
        searchScope: const SearchScope(enabled: {'title'}),
      );
      expect(query.filteredAndSortedItems, isEmpty);
    });

    test('精确限定字段不受搜索范围开关影响', () {
      final items = [
        _item(
          name: 'a',
          info: _info(type: 'video'),
        ),
        _item(
          name: 'b',
          info: _info(type: 'music'),
        ),
      ];
      final query = _query(
        allItems: items,
        searchQuery: 'type:video',
        searchScope: const SearchScope(enabled: {'title'}),
      );
      expect(query.filteredAndSortedItems.map((e) => e.folderName), ['a']);
    });

    test('source: 限定使用 hasSource 回调', () {
      final items = [
        _item(
          name: 'with',
          info: _info(title: 'with'),
        ),
        _item(
          name: 'without',
          info: _info(title: 'without'),
        ),
      ];
      final query = _query(
        allItems: items,
        searchQuery: 'source:true',
        hasSource: (item) => item.folderName == 'with',
      );
      expect(query.filteredAndSortedItems.map((e) => e.folderName), ['with']);
    });
  });

  group('排序、分组与筛选', () {
    test('按名称/大小/日期升降序排序', () {
      final items = [
        _item(
          name: 'b',
          info: _info(title: 'B'),
          size: 20,
          modified: DateTime(2026, 1, 2),
        ),
        _item(
          name: 'a',
          info: _info(title: 'A'),
          size: 30,
          modified: DateTime(2026, 1, 3),
        ),
        _item(
          name: 'c',
          info: _info(title: 'C'),
          size: 10,
          modified: DateTime(2026, 1, 1),
        ),
      ];

      List<String> names(SortField field, SortOrder order) => _query(
        allItems: items,
        sortField: field,
        sortOrder: order,
      ).filteredAndSortedItems.map((e) => e.folderName).toList();

      expect(names(SortField.name, SortOrder.ascending), ['a', 'b', 'c']);
      expect(names(SortField.name, SortOrder.descending), ['c', 'b', 'a']);
      expect(names(SortField.size, SortOrder.ascending), ['c', 'b', 'a']);
      expect(names(SortField.date, SortOrder.descending), ['a', 'b', 'c']);
    });

    test('按首字符分组', () {
      final items = [
        _item(
          name: 'a',
          info: _info(title: 'Alpha'),
        ),
        _item(
          name: 'b',
          info: _info(title: 'Beta'),
        ),
        _item(
          name: 'c',
          info: _info(title: '123'),
        ),
        _item(
          name: 'd',
          info: _info(title: '#tag'),
        ),
      ];
      final query = _query(allItems: items, groupingEnabled: true);
      final groups = query.groupedItems;
      expect(groups.map((g) => g.groupLabel), ['#', '0-9', 'A', 'B']);
      expect(groups.map((g) => g.entries.length), [1, 1, 1, 1]);
    });

    test('日期分组默认合并稀疏日期', () {
      final items = [
        _item(
          name: 'a1',
          info: _info(title: 'A1'),
          modified: DateTime(2026, 8, 10),
        ),
        _item(
          name: 'a2',
          info: _info(title: 'A2'),
          modified: DateTime(2026, 8, 10),
        ),
        _item(
          name: 'b',
          info: _info(title: 'B'),
          modified: DateTime(2026, 8, 15),
        ),
        _item(
          name: 'c',
          info: _info(title: 'C'),
          modified: DateTime(2026, 8, 16),
        ),
        _item(
          name: 'd1',
          info: _info(title: 'D1'),
          modified: DateTime(2026, 8, 17),
        ),
        _item(
          name: 'd2',
          info: _info(title: 'D2'),
          modified: DateTime(2026, 8, 17),
        ),
      ];
      final query = _query(
        allItems: items,
        sortField: SortField.date,
        sortOrder: SortOrder.ascending,
        groupingEnabled: true,
      );
      final groups = query.groupedItems;

      expect(groups.map((g) => g.groupLabel), [
        '2026年8月10日',
        '2026年8月15日至16日',
        '2026年8月17日',
      ]);
      expect(groups[1].entries.map((e) => e.folderName), ['b', 'c']);
    });

    test('关闭日期合并后保留每天一个组', () {
      final items = [
        _item(
          name: 'b',
          info: _info(title: 'B'),
          modified: DateTime(2026, 8, 15),
        ),
        _item(
          name: 'c',
          info: _info(title: 'C'),
          modified: DateTime(2026, 8, 16),
        ),
      ];
      final query = _query(
        allItems: items,
        sortField: SortField.date,
        sortOrder: SortOrder.ascending,
        groupingEnabled: true,
        mergeDateGroups: false,
      );
      final groups = query.groupedItems;

      expect(groups.map((g) => g.groupLabel), ['2026年8月15日', '2026年8月16日']);
    });

    test('日期范围标签支持跨月与跨年', () {
      final crossMonth = _query(
        allItems: [
          _item(
            name: 'a',
            info: _info(title: 'A'),
            modified: DateTime(2026, 8, 31),
          ),
          _item(
            name: 'b',
            info: _info(title: 'B'),
            modified: DateTime(2026, 9, 1),
          ),
        ],
        sortField: SortField.date,
        sortOrder: SortOrder.ascending,
        groupingEnabled: true,
      );
      expect(crossMonth.groupedItems.single.groupLabel, '2026年8月31日至9月1日');

      final crossYear = _query(
        allItems: [
          _item(
            name: 'a',
            info: _info(title: 'A'),
            modified: DateTime(2025, 12, 31),
          ),
          _item(
            name: 'b',
            info: _info(title: 'B'),
            modified: DateTime(2026, 1, 1),
          ),
        ],
        sortField: SortField.date,
        sortOrder: SortOrder.ascending,
        groupingEnabled: true,
      );
      expect(crossYear.groupedItems.single.groupLabel, '2025年12月31日至2026年1月1日');
    });

    test('日期降序时组和组内条目反转', () {
      final items = [
        _item(
          name: 'a1',
          info: _info(title: 'A1'),
          modified: DateTime(2026, 8, 10),
        ),
        _item(
          name: 'a2',
          info: _info(title: 'A2'),
          modified: DateTime(2026, 8, 10),
        ),
        _item(
          name: 'b',
          info: _info(title: 'B'),
          modified: DateTime(2026, 8, 15),
        ),
        _item(
          name: 'c',
          info: _info(title: 'C'),
          modified: DateTime(2026, 8, 16),
        ),
      ];
      final query = _query(
        allItems: items,
        sortField: SortField.date,
        sortOrder: SortOrder.descending,
        groupingEnabled: true,
      );
      final groups = query.groupedItems;

      expect(groups.map((g) => g.groupLabel), ['2026年8月15日至16日', '2026年8月10日']);
      expect(groups.first.entries.map((e) => e.folderName), ['c', 'b']);
    });

    test('英文日期范围保留完整两端', () {
      Strings.setLocale(AppLocale.en);
      addTearDown(() => Strings.setLocale(AppLocale.zhHans));

      final query = _query(
        allItems: [
          _item(
            name: 'a',
            info: _info(title: 'A'),
            modified: DateTime(2026, 8, 15),
          ),
          _item(
            name: 'b',
            info: _info(title: 'B'),
            modified: DateTime(2026, 8, 16),
          ),
        ],
        sortField: SortField.date,
        sortOrder: SortOrder.ascending,
        groupingEnabled: true,
      );
      expect(query.groupedItems.single.groupLabel, '2026-8-15 – 2026-8-16');
    });

    test('类型/分级/来源/标星筛选', () {
      final items = [
        _item(
          name: 'video-stared',
          info: _info(type: 'video', contentRating: 'G', star: true),
        ),
        _item(
          name: 'video-source',
          info: _info(type: 'video', contentRating: 'G'),
        ),
        _item(
          name: 'music',
          info: _info(type: 'music', contentRating: 'G'),
        ),
      ];
      final filter = ItemFilter.all().copyWith(
        types: {'video'},
        ratings: {'G'},
        sources: {ItemFilter.srcHas},
        stars: {ItemFilter.starOn},
      );
      final query = _query(
        allItems: items,
        filter: filter,
        hasSource: (item) => item.folderName == 'video-source',
      );
      // 两个条件同时满足才保留：有来源 + 已标星。
      expect(query.filteredAndSortedItems, isEmpty);

      final filter2 = ItemFilter.all().copyWith(
        types: {'video'},
        sources: {ItemFilter.srcHas},
        stars: {ItemFilter.starOn, ItemFilter.starOff},
      );
      final query2 = _query(
        allItems: items,
        filter: filter2,
        hasSource: (item) => item.folderName == 'video-source',
      );
      expect(query2.filteredAndSortedItems.map((e) => e.folderName), [
        'video-source',
      ]);
    });
  });

  group('class 导航与文件夹分类', () {
    test('按类型统计 class 导航选项', () {
      final items = [
        _item(
          name: 'v1',
          info: _info(type: 'video'),
        ),
        _item(
          name: 'v2',
          info: _info(type: 'video'),
        ),
        _item(
          name: 'm1',
          info: _info(type: 'music'),
        ),
        _item(name: 'u1', info: _info()),
      ];
      final query = _query(allItems: items, classSource: ClassSource.type);
      final options = Map.fromEntries(query.classNavOptions);
      expect(options[kAllClass], 4);
      expect(options[kUnclassified], 1);
      expect(options['video'], 2);
      expect(options['music'], 1);
    });

    test('文件夹分类键相对当前选中文件夹计算', () {
      final query = _query(
        allItems: const [],
        selectedCategoryPath: _folderPath,
      );
      expect(query.folderClassKey(_folderPath), '');
      expect(query.folderClassKey('$_folderPath\\sub'), 'sub');
      expect(query.folderClassKey(r'C:\lib\other'), 'C:/lib/other');
    });
  });
}
