import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/providers/library_state.dart';

void main() {
  group('LibraryState 引用与子项目', () {
    late Directory root;
    late String itemA;
    late String itemB;
    late String subPath;
    late LibraryState state;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('vivy_ref_state_');
      addTearDown(() => root.delete(recursive: true));

      Future<File> info(String relative, Map<String, dynamic> json) async {
        final dir = Directory(p.join(root.path, relative));
        await dir.create(recursive: true);
        final file = File(p.join(dir.path, 'info.json'));
        await file.writeAsString(jsonEncode(json));
        return file;
      }

      await info('Cat', {'define': 'dir', 'title': 'Cat'});
      itemA = p.join(root.path, 'Cat', 'A');
      itemB = p.join(root.path, 'Cat', 'B');
      subPath = p.join(itemA, 'Sub');
      await info('Cat/A', {
        'uuid': '11111111-1111-4111-8111-111111111111',
        'define': 'item',
        'title': 'A',
        'references': ['22222222-2222-4222-8222-222222222222'],
      });
      await info('Cat/B', {
        'uuid': '22222222-2222-4222-8222-222222222222',
        'define': 'item',
        'title': 'B',
      });
      await info('Cat/A/Sub', {
        'uuid': '33333333-3333-4333-8333-333333333333',
        'define': 'item',
        'title': 'Sub',
        'type': 'picture',
      });

      state = LibraryState();
      await state.scan(root.path);
    });

    test('反向引用索引来自 references', () {
      final referrers = state.itemsReferencing(
        '22222222-2222-4222-8222-222222222222',
      );
      expect(referrers.map((e) => e.folderName), contains('A'));
      expect(
        state.itemByUuid('11111111-1111-4111-8111-111111111111'),
        isNotNull,
      );
    });

    test('子项目只在实际请求时加载，并可选中', () async {
      expect(state.subprojectsOf(itemA), isNull);

      await state.ensureSubprojects(itemA);
      final loaded = state.subprojectsOf(itemA);
      expect(loaded, isNotNull);
      expect(loaded!.loaded, isTrue);
      expect(loaded.entries.map((e) => e.title), contains('Sub'));
      expect(loaded.entries.first.type, 'picture');

      final ok = await state.selectSubproject(loaded.entries.first);
      expect(ok, isTrue);
      expect(state.selectedItem?.path, subPath);
    });

    test('批量追加引用按 uuid 去重', () async {
      await state.batchEditItems(
        itemPaths: [itemB],
        references: ['11111111-1111-4111-8111-111111111111'],
        referenceMode: 'append',
      );
      final b = state.allItems.firstWhere((e) => e.path == itemB);
      expect(
        b.info.references,
        contains('11111111-1111-4111-8111-111111111111'),
      );
    });
  });
}
