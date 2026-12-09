import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';

void main() {
  group('批量编辑与父文件夹继承', () {
    late Directory root;
    late String parentPath;
    late String subDirPath;
    late String noInfoItemPath;
    late String ownTypeItemPath;
    late LibraryState state;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('vivy_batch_inherit_');
      addTearDown(() => root.delete(recursive: true));

      parentPath = p.join(root.path, 'Parent');
      await Directory(parentPath).create(recursive: true);
      await File(p.join(parentPath, 'info.json')).writeAsString(
        jsonEncode({
          'define': 'dir',
          'title': 'Parent',
          'description': 'parent',
          'type': 'video',
          'contentrating': 'R-18',
          'rating': 8,
          'class': ['C'],
          'tags': ['P'],
        }),
      );

      subDirPath = p.join(parentPath, 'SubDir');
      await Directory(subDirPath).create(recursive: true);
      await File(p.join(subDirPath, 'info.json')).writeAsString(
        jsonEncode({
          'define': 'dir',
          'title': 'SubDir',
          'type': 'comic',
          'contentrating': 'G',
          'rating': 5,
          'class': ['D'],
          'tags': ['S'],
        }),
      );

      noInfoItemPath = p.join(parentPath, 'NoInfoItem');
      await Directory(noInfoItemPath).create(recursive: true);
      await File(p.join(noInfoItemPath, 'a.txt')).writeAsString('a');

      ownTypeItemPath = p.join(parentPath, 'OwnTypeItem');
      await Directory(ownTypeItemPath).create(recursive: true);
      await File(p.join(ownTypeItemPath, 'info.json')).writeAsString(
        jsonEncode({
          'define': 'item',
          'title': 'OwnTypeItem',
          'type': 'music',
          'contentrating': '',
          'rating': 0,
          'class': <String>[],
          'tags': <String>[],
        }),
      );
      await File(p.join(ownTypeItemPath, 'b.txt')).writeAsString('b');

      state = LibraryState();
      await state.scan(root.path);
    });

    // filteredAndSortedItems 读取的是批量编辑后同步更新的 _allItems；
    // categoryRoot.allItems 仍是扫描时的旧对象，不能用于断言。
    LibraryItem itemByFolder(String name) =>
        state.filteredAndSortedItems.firstWhere((e) => e.folderName == name);

    test('批量只改 type 时，其他继承字段仍保留父级值', () async {
      final before = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(before.type, 'video');
      expect(before.contentRating, 'R-18');
      expect(before.rating, 8);
      expect(before.tags, ['P']);
      expect(before.classes, ['C']);

      await state.batchEditItems(itemPaths: [noInfoItemPath], type: 'music');

      final after = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(after.type, 'music');
      expect(after.contentRating, 'R-18');
      expect(after.rating, 8);
      expect(after.tags, ['P']);
      expect(after.classes, ['C']);
    });

    test('批量追加/删除标签基于继承后的列表', () async {
      await state.batchEditItems(
        itemPaths: [noInfoItemPath],
        tags: ['X'],
        tagsMode: 'append',
      );

      var eff = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(eff.tags, containsAll(['P', 'X']));

      await state.batchEditItems(
        itemPaths: [noInfoItemPath],
        tags: ['P'],
        tagsMode: 'remove',
      );

      eff = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(eff.tags, contains('X'));
      expect(eff.tags, isNot(contains('P')));
    });

    test('批量覆盖为空列表可以清空标签，同时保留其他继承字段', () async {
      await state.batchEditItems(
        itemPaths: [noInfoItemPath],
        tags: <String>[],
        tagsMode: 'overwrite',
      );

      final eff = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(eff.tags, isEmpty);
      expect(eff.type, 'video');
      expect(eff.contentRating, 'R-18');
      expect(eff.rating, 8);
      expect(eff.classes, ['C']);
    });

    test('批量评分会写入并保留其他继承字段', () async {
      await state.batchEditItems(itemPaths: [noInfoItemPath], rating: 3);

      final eff = state.effectiveInfo(itemByFolder('NoInfoItem'));
      expect(eff.rating, 3);
      expect(eff.type, 'video');
      expect(eff.contentRating, 'R-18');
      expect(eff.tags, ['P']);
      expect(eff.classes, ['C']);
    });

    test('已有自己 type 的项目仍按自身 info 批量修改，不套用父级字段', () async {
      final before = state.effectiveInfo(itemByFolder('OwnTypeItem'));
      expect(before.type, 'music');
      expect(before.contentRating, 'G');
      expect(before.rating, 5);
      expect(before.tags, isEmpty);
      expect(before.classes, isEmpty);

      await state.batchEditItems(
        itemPaths: [ownTypeItemPath],
        description: 'changed',
      );

      final after = state.effectiveInfo(itemByFolder('OwnTypeItem'));
      expect(after.type, 'music');
      expect(after.contentRating, 'G');
      expect(after.rating, 5);
      expect(after.tags, isEmpty);
      expect(after.classes, isEmpty);
    });

    test('批量文件夹评分/标签追加会写入文件夹 info.json', () async {
      await state.batchEditFolders(
        folderPaths: [subDirPath],
        rating: 7,
        tags: ['T'],
        tagsMode: 'append',
      );

      final node = state.categoryRoot.findByPath(subDirPath);
      expect(node?.info?.rating, 7);
      expect(node?.info?.tags, containsAll(['S', 'T']));

      final saved =
          jsonDecode(await File(p.join(subDirPath, 'info.json')).readAsString())
              as Map<String, dynamic>;
      expect(saved['rating'], 7);
      expect(saved['tags'], containsAll(['S', 'T']));
    });
  });
}
