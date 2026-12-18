import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/services/snapshot_service.dart';

/// 最终快照存储格式：`trees/<id>.json` + 组共享内容寻址 `previews/`。
void main() {
  final sep = Platform.pathSeparator;

  late Directory tmp;
  late String snapshotRoot;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_snapshot_shared_');
    snapshotRoot = '${tmp.path}${sep}snapshots';
    SnapshotService.setRootOverrideForTest(snapshotRoot);
  });

  tearDown(() {
    SnapshotService.setRootOverrideForTest(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  void mk(String path) => Directory(path).createSync(recursive: true);
  void writeBytes(String path, List<int> bytes) =>
      File(path).writeAsBytesSync(bytes);
  String readText(String path) => File(path).readAsStringSync();

  /// 生成一张纯色 PNG 作为预览源图。
  List<int> pngBytes(int r, int g, int b) {
    final image = img.Image(width: 4, height: 4);
    img.fill(image, color: img.ColorRgb8(r, g, b));
    return img.encodePng(image);
  }

  LibraryItem itemFor(
    String itemDir, {
    required String libDir,
    String? previewPath,
    String folder = 'item',
  }) => LibraryItem(
    category: 'cat',
    categoryPath: libDir,
    folderName: folder,
    path: itemDir,
    info: ItemInfo.hardcodedDefaults,
    previewPath: previewPath,
    sizeInBytes: 0,
    modifiedTime: DateTime.now(),
  );

  Future<dynamic> createSnap({
    required String libDir,
    required List<LibraryItem> items,
    String name = 'test',
  }) {
    return SnapshotService.create(
      sourcePath: libDir,
      root: CategoryNode(path: libDir, name: 'lib', items: items),
      name: name,
      note: '',
      nestedFiles: false,
      onProgress: (done, total, message) {},
    );
  }

  List<File> listFiles(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return d.listSync().whereType<File>().toList();
  }

  test('快照存于 trees/<id>.json，同一组多份快照共享预览且源图变化不影响旧快照', () async {
    final libDir = '${tmp.path}${sep}lib';
    final itemDir = '$libDir${sep}item';
    mk(itemDir);
    final src = '$itemDir${sep}preview.png';
    writeBytes(src, pngBytes(255, 0, 0));

    final item = itemFor(itemDir, libDir: libDir, previewPath: src);
    final meta1 = await createSnap(libDir: libDir, items: [item], name: 's1');
    final meta2 = await createSnap(libDir: libDir, items: [item], name: 's2');
    expect(meta1, isNotNull);
    expect(meta2, isNotNull);
    expect(meta1!.groupId, meta2!.groupId);

    final groupDir = '$snapshotRoot$sep${meta1.groupId}';
    final previewsDir = '$groupDir${sep}previews';
    final treesDir = '$groupDir${sep}trees';
    expect(listFiles(previewsDir), hasLength(1));
    expect(listFiles(treesDir).map((f) => f.path.split(sep).last).toSet(), {
      '${meta1.id}.json',
      '${meta2.id}.json',
    });
    // 不再有每快照一个目录
    expect(Directory('$groupDir$sep${meta1.id}').existsSync(), isFalse);
    expect(Directory('$groupDir$sep${meta2.id}').existsSync(), isFalse);

    final tree1 = await SnapshotService.load(meta1);
    final tree2 = await SnapshotService.load(meta2);
    expect(
      tree1!.root.items.first.previewPath,
      tree2!.root.items.first.previewPath,
    );
    expect(File(tree1.root.items.first.previewPath!).existsSync(), isTrue);

    // 修改源图（保证 size/mtime 指纹变化），再建第三份快照
    writeBytes(src, pngBytes(0, 0, 255));
    File(
      src,
    ).setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    final meta3 = await createSnap(libDir: libDir, items: [item], name: 's3');
    expect(meta3, isNotNull);

    expect(listFiles(previewsDir), hasLength(2));
    final tree3 = await SnapshotService.load(meta3!);
    final oldPreview = tree1.root.items.first.previewPath!;
    final newPreview = tree3!.root.items.first.previewPath!;
    expect(newPreview, isNot(oldPreview));
    expect(File(oldPreview).existsSync(), isTrue, reason: '旧快照仍引用旧产物');
    expect(File(newPreview).existsSync(), isTrue);
    // 旧快照读回后仍是旧路径，未被打包成新内容
    final tree1Again = await SnapshotService.load(meta1);
    expect(tree1Again!.root.items.first.previewPath, oldPreview);
  });

  test('不同源图但处理产物相同只存一份', () async {
    final libDir = '${tmp.path}${sep}lib';
    final itemA = '$libDir${sep}a';
    final itemB = '$libDir${sep}b';
    mk(itemA);
    mk(itemB);
    final srcA = '$itemA${sep}preview.png';
    final srcB = '$itemB${sep}preview.png';
    final png = pngBytes(10, 20, 30);
    writeBytes(srcA, png);
    writeBytes(srcB, png);

    final meta = await createSnap(
      libDir: libDir,
      items: [
        itemFor(itemA, libDir: libDir, previewPath: srcA, folder: 'a'),
        itemFor(itemB, libDir: libDir, previewPath: srcB, folder: 'b'),
      ],
    );
    expect(meta, isNotNull);
    final previewsDir = '$snapshotRoot$sep${meta!.groupId}${sep}previews';
    expect(listFiles(previewsDir), hasLength(1));
    final tree = await SnapshotService.load(meta);
    final paths = tree!.root.items.map((e) => e.previewPath!).toSet();
    expect(paths, hasLength(1));
  });

  test('旧版布局一步迁移到 trees + 共享 previews，并转换缓存', () async {
    final libDir = '${tmp.path}${sep}legacy_lib';
    final itemDir = '$libDir${sep}item';
    mk(itemDir);
    final src = '$itemDir${sep}preview.png';
    writeBytes(src, pngBytes(100, 150, 200));
    final srcStat = File(src).statSync();

    final groupId = SnapshotService.hashFor(libDir);
    final groupDir = '$snapshotRoot$sep$groupId';
    final oldId = '20260101_000000_aa';
    final oldSnapDir = '$groupDir$sep$oldId';
    mk('$oldSnapDir${sep}previews');
    final oldPreviewBytes = pngBytes(1, 2, 3);
    writeBytes(
      '$oldSnapDir${sep}previews${sep}legacy_prev.jpg',
      oldPreviewBytes,
    );

    final created = DateTime.now().toIso8601String();
    writeBytes(
      '$groupDir${sep}index.json',
      utf8.encode(
        jsonEncode({
          'libraryPath': libDir,
          'snapshots': [
            {
              'id': oldId,
              'name': 'old',
              'note': '',
              'sourcePath': libDir,
              'createdAt': created,
              'sizeBytes': 100,
            },
          ],
        }),
      ),
    );
    writeBytes(
      '$oldSnapDir${sep}tree.json',
      utf8.encode(
        jsonEncode({
          'version': 2,
          'sourcePath': libDir,
          'tree': {
            'path': libDir,
            'name': 'lib',
            'info': null,
            'subDirs': <dynamic>[],
            'items': [
              {
                'path': itemDir,
                'category': 'cat',
                'categoryPath': libDir,
                'folderName': 'item',
                'info': ItemInfo.hardcodedDefaults.toJson(),
                'sizeInBytes': 0,
                'modifiedTime': DateTime.now().toIso8601String(),
                'previewRef': 'previews/legacy_prev.jpg',
                'files': <dynamic>[],
              },
            ],
            'files': <dynamic>[],
          },
        }),
      ),
    );
    writeBytes(
      '$groupDir${sep}preview_cache.json',
      utf8.encode(
        jsonEncode({
          'version': 1,
          'snapshotId': oldId,
          'items': {
            src: {
              'size': srcStat.size,
              'mtime': srcStat.modified.millisecondsSinceEpoch,
              'file': 'previews/legacy_prev.jpg',
            },
          },
        }),
      ),
    );

    // 访问该路径触发旧版一步迁移
    final snapshots = await SnapshotService.listFor(libDir);
    expect(snapshots, hasLength(1));
    final meta = snapshots.first;
    expect(meta.groupId, groupId);
    expect(meta.sourcePath, libDir);

    final expectedHash = sha256.convert(oldPreviewBytes).toString();
    final sharedName = '$expectedHash.jpg';
    final sharedDir = '$groupDir${sep}previews';
    final newTreeFile = File('$groupDir${sep}trees$sep$oldId.json');
    expect(newTreeFile.existsSync(), isTrue);
    expect(Directory(oldSnapDir).existsSync(), isFalse);
    expect(listFiles(sharedDir).map((f) => f.path.split(sep).last), [
      sharedName,
    ]);

    final treeRaw =
        jsonDecode(readText(newTreeFile.path)) as Map<String, dynamic>;
    expect(treeRaw.containsKey('previewBase'), isFalse);
    final itemRaw =
        ((treeRaw['tree'] as Map<String, dynamic>)['items'] as List).first
            as Map<String, dynamic>;
    expect(itemRaw['previewRef'], 'previews/$sharedName');

    final indexRaw =
        jsonDecode(readText('$groupDir${sep}index.json'))
            as Map<String, dynamic>;
    expect(indexRaw.containsKey('previewStoreVersion'), isFalse);

    final cacheRaw =
        jsonDecode(readText('$groupDir${sep}preview_cache.json'))
            as Map<String, dynamic>;
    expect(cacheRaw['version'], 2);
    final cacheItem =
        (cacheRaw['items'] as Map<String, dynamic>)[src]
            as Map<String, dynamic>;
    expect(cacheItem['spec'], SnapshotService.currentPreviewSpec);
    expect(cacheItem['file'], sharedName);

    final tree = await SnapshotService.load(meta);
    final previewPath = tree!.root.items.first.previewPath!;
    expect(previewPath, '$sharedDir$sep$sharedName');
    expect(File(previewPath).readAsBytesSync(), oldPreviewBytes);

    // 迁移后再次创建快照：缓存命中，不重新编码、不新增预览文件
    final meta2 = await createSnap(
      libDir: libDir,
      items: [itemFor(itemDir, libDir: libDir, previewPath: src)],
    );
    expect(meta2, isNotNull);
    expect(listFiles(sharedDir), hasLength(1));
    final tree2 = await SnapshotService.load(meta2!);
    expect(tree2!.root.items.first.previewPath, previewPath);
  });

  test('编辑资源库路径：新路径可查、旧路径失效、原路径重建库不冲突', () async {
    final libA = '${tmp.path}${sep}libA';
    final libB = '${tmp.path}${sep}libB';
    final itemA = '$libA${sep}item';
    mk(itemA);
    final src = '$itemA${sep}preview.png';
    writeBytes(src, pngBytes(5, 5, 5));

    final metaA = await createSnap(
      libDir: libA,
      items: [itemFor(itemA, libDir: libA, previewPath: src)],
    );
    expect(metaA, isNotNull);
    final oldGroupId = metaA!.groupId;
    expect(oldGroupId, SnapshotService.hashFor(libA));

    final res = await SnapshotService.setGroupLibraryPath(oldGroupId, libB);
    expect(res.isSuccess, isTrue);
    expect(res.libraryPath, libB);

    expect(await SnapshotService.listFor(libA), isEmpty);
    final onB = await SnapshotService.listFor(libB);
    expect(onB, hasLength(1));
    expect(onB.first.sourcePath, libB);
    expect(onB.first.groupId, oldGroupId);
    // 路径末尾斜杠/大小写差异也能匹配
    expect(
      await SnapshotService.listFor('${libB.toLowerCase()}$sep'),
      hasLength(1),
    );

    // 路径改为 B 后，在原路径 A 新建资源库并创建快照
    mk(libA);
    final itemA2 = '$libA${sep}item2';
    mk(itemA2);
    final src2 = '$itemA2${sep}preview.png';
    writeBytes(src2, pngBytes(9, 9, 9));
    final metaNewA = await createSnap(
      libDir: libA,
      items: [
        itemFor(itemA2, libDir: libA, previewPath: src2, folder: 'item2'),
      ],
    );
    expect(metaNewA, isNotNull);
    expect(metaNewA!.groupId, isNot(oldGroupId), reason: '目录名冲突时必须分配新组 ID');
    expect(
      Directory('$snapshotRoot$sep${metaNewA.groupId}').existsSync(),
      isTrue,
    );
    expect(await SnapshotService.listFor(libA), hasLength(1));
    expect(await SnapshotService.listFor(libB), hasLength(1));

    final groups = await SnapshotService.listGroups();
    expect(groups, hasLength(2));
    expect(groups.map((g) => g.libraryPath).toSet(), {libA, libB});

    // 冲突路径拒绝
    final resConflict = await SnapshotService.setGroupLibraryPath(
      metaNewA.groupId,
      libB,
    );
    expect(resConflict.status, SnapshotPathUpdateStatus.conflict);
    expect(await SnapshotService.listFor(libA), hasLength(1));
  });

  test('删除快照后回收不再被引用的共享预览', () async {
    final libDir = '${tmp.path}${sep}lib';
    final itemA = '$libDir${sep}a';
    final itemB = '$libDir${sep}b';
    mk(itemA);
    mk(itemB);
    final srcA = '$itemA${sep}preview.png';
    final srcB = '$itemB${sep}preview.png';
    writeBytes(srcA, pngBytes(200, 0, 0));
    writeBytes(srcB, pngBytes(0, 200, 0));

    final meta1 = await createSnap(
      libDir: libDir,
      items: [itemFor(itemA, libDir: libDir, previewPath: srcA, folder: 'a')],
    );
    final meta2 = await createSnap(
      libDir: libDir,
      items: [
        itemFor(itemA, libDir: libDir, previewPath: srcA, folder: 'a'),
        itemFor(itemB, libDir: libDir, previewPath: srcB, folder: 'b'),
      ],
    );
    final groupDir = '$snapshotRoot$sep${meta1!.groupId}';
    final previewsDir = '$groupDir${sep}previews';
    final treesDir = '$groupDir${sep}trees';
    expect(listFiles(previewsDir), hasLength(2));

    // 删除 meta2：B 不再被引用，A 仍被 meta1 引用
    expect(await SnapshotService.delete(meta2!.groupId, meta2.id), isTrue);
    expect(listFiles(previewsDir), hasLength(1));
    expect(File('$treesDir$sep${meta2.id}.json').existsSync(), isFalse);
    final tree1 = await SnapshotService.load(meta1);
    final previewA = tree1!.root.items.first.previewPath!;
    expect(File(previewA).existsSync(), isTrue);

    // 删除最后一份快照：A 也被回收
    expect(await SnapshotService.delete(meta1.groupId, meta1.id), isTrue);
    expect(listFiles(previewsDir), isEmpty);
    expect(await SnapshotService.listFor(libDir), isEmpty);
  });
}
