import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/widgets/source_edit_dialog.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 「添加来源」按钮从标题栏移到**左栏标题行的右上方**。
///
/// 判据是几何 + 归属，而不是"能不能找到"：按钮只要还在树里就能找到，
/// 必须断言它挂在标题行这个 Row 里、坐标落在左栏右半边、且标题栏里没有它。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_addbtn_');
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

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          switch (call.method) {
            case 'isMaximized':
            case 'isFullScreen':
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

  Future<void> pumpPage(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: LibraryState()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
  }

  /// 标题栏里不允许出现 OutlinedButton（标题栏只有 _toolbarIconButton 那种 InkWell）。
  void expectNoButtonInTitleBar(WidgetTester tester) {
    final buttons = find.byType(OutlinedButton);
    for (var i = 0; i < buttons.evaluate().length; i++) {
      final dy = tester.getCenter(buttons.at(i)).dy;
      expect(dy, greaterThan(30), reason: '标题栏（高 36）里仍有一个按钮，y=$dy');
    }
  }

  testWidgets('宽屏：添加来源按钮挂在左栏标题行、位于右上角', (tester) async {
    await pumpPage(tester, const Size(1200, 800));
    expect(tester.takeException(), isNull);

    // 左栏标题行：来源 (0)
    final title = find.text('${Strings.t('srcEntriesTitle')} (0)');
    expect(title, findsOneWidget, reason: '左栏标题行没渲染出来');

    // 标题行那个 Row 里应当正好有一个「添加来源」按钮
    final headerRow = find
        .ancestor(of: title, matching: find.byType(Row))
        .first;
    final headerBtn = find.descendant(
      of: headerRow,
      matching: find.byType(OutlinedButton),
    );
    expect(headerBtn, findsOneWidget, reason: '标题行里没有「添加来源」按钮');
    expect(
      find.descendant(of: headerBtn, matching: find.text(Strings.t('srcAdd'))),
      findsOneWidget,
    );

    // 位置：左栏宽 420（padding 12），按钮应贴在右半边
    final p = tester.getCenter(headerBtn);
    expect(p.dy, greaterThan(30), reason: '按钮跑到标题栏区域了（y=${p.dy}）');
    expect(p.dx, greaterThan(210), reason: '按钮不在左栏右半边（x=${p.dx}）');
    expect(p.dx, lessThan(420), reason: '按钮跑到右栏去了（x=${p.dx}）');

    expectNoButtonInTitleBar(tester);
  });

  testWidgets('宽屏：点标题行的按钮能打开添加来源对话框', (tester) async {
    await pumpPage(tester, const Size(1200, 800));
    final title = find.text('${Strings.t('srcEntriesTitle')} (0)');
    final headerBtn = find.descendant(
      of: find.ancestor(of: title, matching: find.byType(Row)).first,
      matching: find.byType(OutlinedButton),
    );

    await tester.tap(headerBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    // 对话框标题文案（srcAddTitle）与按钮文案（srcAdd）在中文下同为「添加来源」，
    // 按文案找会命中 3 个，所以按对话框类型断言。
    expect(
      find.byType(SourceEditDialog),
      findsOneWidget,
      reason: '点标题行按钮没打开添加来源对话框',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏：标题行排在条目列表上方，且不在标题栏', (tester) async {
    await pumpPage(tester, const Size(600, 900));
    expect(tester.takeException(), isNull);

    final title = find.text('${Strings.t('srcEntriesTitle')} (0)');
    expect(title, findsOneWidget);
    final headerBtn = find.descendant(
      of: find.ancestor(of: title, matching: find.byType(Row)).first,
      matching: find.byType(OutlinedButton),
    );
    expect(headerBtn, findsOneWidget);
    expect(tester.getCenter(headerBtn).dy, greaterThan(30));
    expectNoButtonInTitleBar(tester);
  });
}
