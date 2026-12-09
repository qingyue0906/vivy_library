import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 直接驱动 SourceManagerPage（mock 掉 window_manager 通道，
/// 让页面**真正渲染出来**）：项目没有 `.source/` 时打开管理页。
///
/// 上一个版本因为没 mock 通道，页面在 initState 就抛 MissingPluginException
/// 短路了，根本没跑到真实渲染路径 —— 所以"通过"是假阳性。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_smp_repro2_');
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
    File('${root.path}${Platform.pathSeparator}a.mp4').writeAsStringSync('x');

    // mock window_manager 的三个方法
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          switch (call.method) {
            case 'isMaximized':
              return false;
            case 'isFullScreen':
              return false;
            case 'isMinimized':
              return false;
          }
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

  testWidgets('无 .source/：管理页真实渲染（宽 1000 走左右分栏）', (tester) async {
    // 固定成宽屏，走 Row 分栏分支
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final state = LibraryState();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: state),
      ),
    );
    // 让 _reload() 的真实 I/O 完成
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final err = tester.takeException();
    expect(err, isNull, reason: '管理页渲染抛异常：$err');
    expect(find.byType(SourceManagerPage), findsOneWidget);
  });

  testWidgets('无 .source/：管理页窄屏渲染 + 点「添加来源」', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final state = LibraryState();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: state),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);

    // 点「添加来源」打开编辑对话框
    final addBtn = find.text('添加来源');
    if (addBtn.evaluate().isNotEmpty) {
      await tester.tap(addBtn.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      final err = tester.takeException();
      expect(err, isNull, reason: '打开添加来源对话框抛异常：$err');
    }
  });
}
