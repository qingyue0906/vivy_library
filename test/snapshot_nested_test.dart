import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/services/snapshot_service.dart';

/// 快照适配"文件夹下钻"的数据契约测试：
/// - create/load round-trip：子目录清单被记录并能按目录路径查到
/// - 键格式与文件面板的查表方式一致（面板按"当前目录绝对路径"查 snapshotItemFiles）
/// - 深度上限、版本号、旧格式（无 dirs / 无 version）兼容
void main() {
  final sep = Platform.pathSeparator;

  late Directory tmp;
  late String libDir;
  late String itemDir;

  void mk(String path) => Directory(path).createSync(recursive: true);
  void write(String path, String content) =>
      File(path).writeAsStringSync(content);

  LibraryItem itemFor(String path, String folder) => LibraryItem(
        category: 'cat',
        categoryPath: libDir,
        folderName: folder,
        path: path,
        info: ItemInfo.hardcodedDefaults,
        sizeInBytes: 0,
        modifiedTime: DateTime.now(),
      );

  /// 造一个项目：顶层 top.txt + sub/inner.txt + sub/deep/leaf.txt
  void buildSimpleItem(String dir) {
    mk(dir);
    write('$dir${sep}top.txt', 't');
    mk('$dir${sep}sub');
    write('$dir${sep}sub${sep}inner.txt', 'i');
    mk('$dir${sep}sub${sep}deep');
    write('$dir${sep}sub${sep}deep${sep}leaf.txt', 'l');
  }

  /// 造一个深链项目：d1/d2/.../d9 每层一个文件
  void buildDeepItem(String dir) {
    mk(dir);
    for (var i = 1; i <= 9; i++) {
      final parts = [for (var j = 1; j <= i; j++) 'd$j'];
      final path = '$dir$sep${parts.join(sep)}';
      mk(path);
      write('$path${sep}level$i.txt', '$i');
    }
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_snapshot_nested_');
    // 快照写入临时目录，避免污染真实 %APPDATA%
    SnapshotService.setRootOverrideForTest('${tmp.path}${sep}snapshots');
    libDir = '${tmp.path}${sep}lib';
    itemDir = '$libDir${sep}item';
  });

  tearDown(() {
    SnapshotService.setRootOverrideForTest(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 构建 root 并创建快照，返回加载后的树。
  Future<SnapshotTree> createAndLoad({
    required bool nested,
    required List<LibraryItem> items,
    required String sourcePath,
  }) async {
    final meta = await SnapshotService.create(
      sourcePath: sourcePath,
      root: CategoryNode(
        path: sourcePath,
        name: 'lib',
        items: items,
      ),
      name: 'test',
      note: '',
      nestedFiles: nested,
      onProgress: (done, total, message) {},
    );
    expect(meta, isNotNull, reason: '快照应创建成功');
    final tree = await SnapshotService.load(meta!);
    expect(tree, isNotNull, reason: '快照应能加载');
    return tree!;
  }

  List<String> namesAt(SnapshotTree tree, String dir) =>
      (tree.itemFiles[dir] ?? const <SnapshotFileEntry>[])
          .map((e) => e.name)
          .toList();

  test('开启嵌套：子目录清单按目录绝对路径可查，版本为 2', () async {
    buildSimpleItem(itemDir);
    final tree = await createAndLoad(
      nested: true,
      items: [itemFor(itemDir, 'item')],
      sourcePath: libDir,
    );

    expect(tree.version, SnapshotService.treeVersionWithNested);
    expect(namesAt(tree, itemDir), ['sub', 'top.txt']);
    expect(namesAt(tree, '$itemDir${sep}sub'), ['deep', 'inner.txt']);
    expect(namesAt(tree, '$itemDir${sep}sub${sep}deep'), ['leaf.txt']);
    // 目录条目应带 isDir，面板据此渲染文件夹图标并与文件区分
    final sub = tree.itemFiles[itemDir]!.firstWhere((e) => e.name == 'sub');
    expect(sub.isDir, isTrue);
  });

  test('键格式与文件面板查表方式一致：目录条目拼出的路径必须能查到', () async {
    buildSimpleItem(itemDir);
    final tree = await createAndLoad(
      nested: true,
      items: [itemFor(itemDir, 'item')],
      sourcePath: libDir,
    );

    // 模拟面板：从某目录的条目拼出子路径（'<dir><sep><name>'），再查表
    var checked = 0;
    for (final dir in tree.itemFiles.keys.toList()) {
      for (final entry in tree.itemFiles[dir]!) {
        if (!entry.isDir) continue;
        final childPath = '$dir$sep${entry.name}';
        expect(
          tree.itemFiles.containsKey(childPath),
          isTrue,
          reason: '目录 $dir 下的子目录 ${entry.name} 拼出的 $childPath 查不到清单',
        );
        checked++;
      }
    }
    // 根目录 + sub 各一个子目录
    expect(checked, 2);
  });

  test('深度上限：第 1~8 层记录内容，第 9 层只作为目录条目', () async {
    final deepDir = '$libDir${sep}deepItem';
    buildDeepItem(deepDir);
    final tree = await createAndLoad(
      nested: true,
      items: [itemFor(deepDir, 'deepItem')],
      sourcePath: libDir,
    );

    String rel(int n) => [for (var j = 1; j <= n; j++) 'd$j'].join(sep);

    // 1..8 层有清单
    for (var n = 1; n <= SnapshotService.maxNestedDepth; n++) {
      expect(
        tree.itemFiles.containsKey('$deepDir$sep${rel(n)}'),
        isTrue,
        reason: '第 $n 层应被记录',
      );
    }
    // 第 9 层不展开
    final level9 = '$deepDir$sep${rel(9)}';
    expect(tree.itemFiles.containsKey(level9), isFalse);
    // 但第 9 层的目录条目仍然存在（能看见、只是点不进去）
    expect(namesAt(tree, '$deepDir$sep${rel(8)}'), contains('d9'));
  });

  test('关闭嵌套：退回旧格式（版本 1、无 dirs、只有项目顶层）', () async {
    buildSimpleItem(itemDir);
    final tree = await createAndLoad(
      nested: false,
      items: [itemFor(itemDir, 'item')],
      sourcePath: libDir,
    );

    expect(tree.version, 1);
    expect(tree.itemFiles.keys.toList(), [itemDir]);
    expect(namesAt(tree, itemDir), ['sub', 'top.txt']);

    // 落盘内容：仍保留 files，不应出现 dirs
    final snapDir = '${SnapshotService.snapshotRoot}$sep'
        '${SnapshotService.hashFor(libDir)}';
    final id = Directory(snapDir)
        .listSync()
        .whereType<Directory>()
        .map((d) => d.path.replaceAll('\\', '/').split('/').last)
        .first;
    final raw = jsonDecode(
      File('$snapDir$sep$id${sep}tree.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(raw['version'], 1);
    final item = ((raw['tree'] as Map<String, dynamic>)['items'] as List)
        .cast<Map<String, dynamic>>()
        .first;
    expect(item.containsKey('files'), isTrue);
    expect(item.containsKey('dirs'), isFalse);
  });

  test('兼容更旧的快照：tree.json 缺 version 字段时按版本 1 处理', () async {
    buildSimpleItem(itemDir);
    final meta = await SnapshotService.create(
      sourcePath: libDir,
      root: CategoryNode(path: libDir, name: 'lib', items: [itemFor(itemDir, 'item')]),
      name: 'test',
      note: '',
      nestedFiles: false,
      onProgress: (done, total, message) {},
    );
    expect(meta, isNotNull);

    // 手动抹掉 version 字段，模拟"更早版本写出的 tree.json"
    final treePath = '${SnapshotService.snapshotRoot}$sep'
        '${SnapshotService.hashFor(libDir)}$sep${meta!.id}${sep}tree.json';
    final file = File(treePath);
    final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    raw.remove('version');
    file.writeAsStringSync(jsonEncode(raw));

    final tree = await SnapshotService.load(meta);
    expect(tree, isNotNull);
    expect(tree!.version, 1);
    expect(tree.itemFiles.containsKey(itemDir), isTrue);
  });
}
