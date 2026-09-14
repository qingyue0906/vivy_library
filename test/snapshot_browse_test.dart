import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/script_service.dart';
import 'package:vivy_library/services/snapshot_service.dart';
import 'package:vivy_library/widgets/file_browser_panel.dart';

/// 端到端：快照模式下文件面板能否逐层下钻。
///
/// 数据侧的契约（键格式、版本、深度上限）见 snapshot_nested_test.dart；
/// 本文件只验证 UI 使用同一份数据时能正确进入/返回，以及旧格式快照被拦截。
void main() {
  final sep = Platform.pathSeparator;

  late Directory tmp;
  late String libDir;
  late String itemDir;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_snapshot_browse_');
    SnapshotService.setRootOverrideForTest('${tmp.path}${sep}snapshots');
    libDir = '${tmp.path}${sep}lib';
    itemDir = '$libDir${sep}item';
    Directory(itemDir).createSync(recursive: true);
    File('$itemDir${sep}top.txt').writeAsStringSync('t');
    Directory('$itemDir${sep}sub').createSync(recursive: true);
    File('$itemDir${sep}sub${sep}inner.txt').writeAsStringSync('i');
    Directory('$itemDir${sep}sub${sep}deep').createSync(recursive: true);
    File('$itemDir${sep}sub${sep}deep${sep}leaf.txt').writeAsStringSync('l');
  });

  tearDown(() {
    SnapshotService.setRootOverrideForTest(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 建快照 + 进入快照模式 + 挂载文件面板。
  Future<LibraryState> mountSnapshotPanel(
    WidgetTester tester, {
    required bool nested,
  }) async {
    final item = LibraryItem(
      category: 'cat',
      categoryPath: libDir,
      folderName: 'item',
      path: itemDir,
      info: ItemInfo.hardcodedDefaults,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );
    final meta = await tester.runAsync(
      () => SnapshotService.create(
        sourcePath: libDir,
        root: CategoryNode(path: libDir, name: 'lib', items: [item]),
        name: 'test',
        note: '',
        nestedFiles: nested,
        onProgress: (done, total, message) {},
      ),
    );
    expect(meta, isNotNull);

    final state = LibraryState();
    // 真实文件 I/O 必须放在 runAsync 里：testWidgets 的假时钟下
    // Future.delayed 永不完成，会导致测试进程静默挂掉。
    final loaded = await tester.runAsync(() => state.loadSnapshot(meta!));
    expect(loaded, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              height: 400,
              child: FileBrowserPanel(
                item: item,
                state: state,
                scriptService: ScriptService(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return state;
  }

  /// 双击某个网格磁贴（面板用 300ms 内的两次点击判定双击）。
  Future<void> doubleTapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    expect(finder, findsWidgets, reason: '应能看到 $text');
    final center = tester.getCenter(finder.first);
    await tester.tapAt(center);
    await tester.tapAt(center);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
  }

  testWidgets('含子目录数据：进入子目录能看到内容，并能返回上一级', (tester) async {
    final state = await mountSnapshotPanel(tester, nested: true);
    expect(state.snapshotSupportsNestedBrowsing, isTrue);

    // 项目顶层：文件夹 sub + top.txt
    expect(find.text('sub'), findsWidgets);
    expect(find.text('top.txt'), findsWidgets);
    expect(find.text('inner.txt'), findsNothing);

    // 进入 sub
    await doubleTapText(tester, 'sub');
    expect(find.text('inner.txt'), findsWidgets);
    expect(find.text('deep'), findsWidgets);
    expect(find.text('返回上一级'), findsWidgets);

    // 再进一层
    await doubleTapText(tester, 'deep');
    expect(find.text('leaf.txt'), findsWidgets);

    // 点"返回上一级"回到上一层
    await tester.tap(find.text('返回上一级').first);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(find.text('inner.txt'), findsWidgets);
    expect(find.text('leaf.txt'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('旧格式（无子目录数据）：下钻被拦并提示重新创建', (tester) async {
    final state = await mountSnapshotPanel(tester, nested: false);
    expect(state.snapshotSupportsNestedBrowsing, isFalse);

    await doubleTapText(tester, 'sub');
    // 仍停在顶层，没有进入
    expect(find.text('top.txt'), findsWidgets);
    expect(find.text('inner.txt'), findsNothing);
    expect(find.text('返回上一级'), findsNothing);
    // 给出可自助的提示
    await tester.pump();
    expect(find.textContaining('重新创建快照'), findsWidgets);

    // 放掉 SnackBar 的定时器
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });
}
