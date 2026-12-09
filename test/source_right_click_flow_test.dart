import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/script_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/widgets/file_browser_panel.dart';

/// 完整链路：无 `.source/` 项目 → 右键文件 → 点「来源信息」→ 管理页 push
/// → 返回 → 面板刷新的全过程，还原用户真实操作序列。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_flow_');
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
    // 无 .source/，项目内两个文件
    for (final n in ['a.mp4', 'b.mp4']) {
      File('${root.path}${Platform.pathSeparator}$n').writeAsStringSync('x');
    }

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          if (call.method == 'isMaximized') return false;
          if (call.method == 'isFullScreen') return false;
          if (call.method == 'isMinimized') return false;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('右键 → 来源信息 → 管理页 → 返回，全程无异常', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final state = LibraryState();
    final panelKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 700,
              height: 500,
              child: FileBrowserPanel(
                key: panelKey,
                item: item,
                state: state,
                scriptService: ScriptService(),
                embedded: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1) 右键 a.mp4
    final tile = find.text('a.mp4');
    expect(tile, findsWidgets);
    final center = tester.getCenter(tile.first);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    await mouse.moveTo(center);
    await tester.pump();
    await tester.tapAt(
      center,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '弹出右键菜单时抛异常');

    // 2) 点「来源信息」
    final menuItem = find.text(Strings.t('sourceInfo'));
    expect(menuItem, findsWidgets);
    await tester.tap(menuItem.first);
    await tester.pump();

    // 3) 管理页真实 I/O 完成
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final err1 = tester.takeException();
    expect(err1, isNull, reason: '进入管理页后抛异常：$err1');

    // 4) 返回（点顶栏返回按钮）
    final backBtn = find.byIcon(Icons.arrow_back);
    if (backBtn.evaluate().isNotEmpty) {
      await tester.tap(backBtn.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    final err2 = tester.takeException();
    expect(err2, isNull, reason: '返回后抛异常：$err2');

    // 5) 返回后鼠标继续移动/右键，确认 MouseTracker 未被污染
    await mouse.moveTo(center + const Offset(10, 5));
    await tester.pump();
    await mouse.moveTo(center + const Offset(-10, -5));
    await tester.pump();
    await tester.tapAt(
      center,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final err3 = tester.takeException();
    expect(err3, isNull, reason: '返回后再次右键抛异常（MouseTracker 被污染）：$err3');
  });
}
