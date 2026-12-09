import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/script_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/widgets/file_browser_panel.dart';

/// 「无来源项目 → 右键 → 来源信息」崩溃的回归测试。
///
/// 现象：项目内没有 `.source/` 时，在文件面板右键任一文件选「来源信息」，
/// 抛 `Null check operator used on a null value`，随后 MouseTracker 断言
/// `!_debugDuringDeviceUpdate` 失败导致鼠标整体失效（界面"卡死"）。
///
/// 本测试的目标是**捕获第一个异常**（MouseTracker 断言只是次级症状）。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_source_repro_');
    root = Directory('${tmp.path}${Platform.pathSeparator}root')..createSync();
    item = LibraryItem(
      category: 'tmp',
      categoryPath: tmp.path,
      folderName: 'root',
      path: root.path,
      info: ItemInfo.hardcodedDefaults,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );
    // 注意：**故意不创建 .source/**，还原"没有来源的项目"
    for (final n in ['a.mp4', 'b.mp4']) {
      File('${root.path}${Platform.pathSeparator}$n').writeAsStringSync('x');
    }
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> openPanel(WidgetTester tester, LibraryState state) async {
    final panel = FileBrowserPanel(
      key: GlobalKey(),
      item: item,
      state: state,
      scriptService: ScriptService(),
      embedded: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 600, height: 400, child: panel),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('无 .source/ 项目：右键文件 → 来源信息，不应抛异常', (tester) async {
    final state = LibraryState();
    await openPanel(tester, state);

    final tile = find.text('a.mp4');
    expect(tile, findsWidgets);
    final center = tester.getCenter(tile.first);

    // 用真实鼠标右键（与 _FileTile 的 onRightClick 路径一致）
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    await mouse.moveTo(center);
    await tester.pump();
    // 右键 = secondary button
    await tester.tapAt(
      center,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();

    // 菜单里应当有「来源信息」
    final menuItem = find.text(Strings.t('sourceInfo'));
    expect(menuItem, findsWidgets, reason: '右键菜单应有「来源信息」项');

    // 点击它 —— 这里会走到 _openSourceManager
    await tester.tap(menuItem.first);
    await tester.pump(); // 触发 route push
    await tester.pump(const Duration(milliseconds: 400));

    final err = tester.takeException();
    expect(err, isNull, reason: '打开来源管理页不应抛异常，实际：$err');

    // 再让鼠标动一动，确认 MouseTracker 未被污染
    await mouse.moveTo(center + const Offset(10, 10));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
