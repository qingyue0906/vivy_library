import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/services/snapshot_service.dart';

void main() {
  test('创建快照时会扫描并序列化子项目', () async {
    final tmp = await Directory.systemTemp.createTemp('vivy_snap_sub_');
    SnapshotService.setRootOverrideForTest(p.join(tmp.path, 'snapshots'));
    addTearDown(() async {
      SnapshotService.setRootOverrideForTest(null);
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final libDir = p.join(tmp.path, 'lib');
    final itemDir = p.join(libDir, 'item');
    final subDir = p.join(itemDir, 'Sub');
    await Directory(subDir).create(recursive: true);
    await File(p.join(subDir, 'info.json')).writeAsString(
      jsonEncode({
        'uuid': '11111111-1111-4111-8111-111111111111',
        'define': 'item',
        'title': '子项目',
        'type': 'picture',
      }),
    );

    final item = LibraryItem(
      category: 'cat',
      categoryPath: libDir,
      folderName: 'item',
      path: itemDir,
      info: ItemInfo.hardcodedDefaults,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );

    final meta = await SnapshotService.create(
      sourcePath: libDir,
      root: CategoryNode(path: libDir, name: 'lib', items: [item]),
      name: 'test',
      note: '',
      nestedFiles: true,
      onProgress: (done, total, message) {},
    );
    expect(meta, isNotNull);

    final tree = await SnapshotService.load(meta!);
    expect(tree, isNotNull);
    final loaded = tree!.root.items.first;
    expect(loaded.subprojects.map((e) => e.title), contains('子项目'));
    expect(loaded.subprojects.first.type, 'picture');
  });
}
