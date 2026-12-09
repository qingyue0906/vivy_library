import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/services/source_service.dart';
import 'package:vivy_library/widgets/source_binding_picker_dialog.dart';

/// 锁定第 3 项需求：关联文件（关联项）既能是文件也能是**文件夹**，
/// 且能在编辑来源时通过项目文件树勾选来增删。
///
/// 分两层验证：
/// 1. 纯函数层 —— 匹配语义（`bindingCovers` / `entryCovers`）不依赖 UI；
/// 2. widget 层 —— 选择器真的把项目递归列出来、勾选结果正确回传。
void main() {
  group('关联路径匹配语义', () {
    test('精确相等命中（文件对文件、文件夹对自身）', () {
      expect(SourceService.bindingCovers('a.mp4', 'a.mp4'), isTrue);
      expect(SourceService.bindingCovers('sub', 'sub'), isTrue);
    });

    test('绑定文件夹覆盖其全部子文件（含多级）', () {
      expect(SourceService.bindingCovers('sub', 'sub/a.mp4'), isTrue);
      expect(SourceService.bindingCovers('sub', 'sub/inner/b.mp4'), isTrue);
      expect(
        SourceService.bindingCovers('sub/inner', 'sub/inner/b.mp4'),
        isTrue,
      );
    });

    test('不越界：前缀相似但不是子路径时不算覆盖', () {
      // 'sub' 不应命中 'sub2/a.mp4'（这正是用 startsWith('sub/') 而非
      // startsWith('sub') 的原因）
      expect(SourceService.bindingCovers('sub', 'sub2/a.mp4'), isFalse);
      expect(SourceService.bindingCovers('a.mp4', 'a.mp4.bak'), isFalse);
      // 反向：子项不能覆盖父项
      expect(SourceService.bindingCovers('sub/a.mp4', 'sub'), isFalse);
    });

    test('大小写不敏感 + 反斜杠容错（Windows 语义）', () {
      expect(SourceService.bindingCovers('SUB', 'sub/a.MP4'), isTrue);
      expect(SourceService.bindingCovers(r'sub\a.mp4', 'sub/a.mp4'), isTrue);
    });

    test('空串不命中', () {
      expect(SourceService.bindingCovers('', 'a.mp4'), isFalse);
      expect(SourceService.bindingCovers('a.mp4', ''), isFalse);
    });

    test('entryCovers 遍历全部绑定项', () {
      final e = SourceEntry.create(files: const ['a.mp4', 'sub']);
      expect(SourceService.entryCovers(e, 'a.mp4'), isTrue);
      expect(SourceService.entryCovers(e, 'sub/deep/c.txt'), isTrue);
      expect(SourceService.entryCovers(e, 'other.mp4'), isFalse);
    });

    test('entriesForFile 用覆盖语义反查（绑定文件夹也被查到）', () {
      final bundle = SourceBundle(
        version: 1,
        entries: [
          SourceEntry.create(files: const ['sub']),
          SourceEntry.create(files: const ['other.mp4']),
        ],
      );
      expect(bundle.entriesForFile('sub/a.mp4').length, 1);
      expect(bundle.entriesForFile('sub/inner/b.mp4').length, 1);
      expect(bundle.entriesForFile('other.mp4').length, 1);
      expect(bundle.entriesForFile('nope.mp4'), isEmpty);
    });
  });

  group('项目文件树选择器', () {
    late Directory tmp;
    late Directory root;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('vivy_picker_');
      root = Directory('${tmp.path}${Platform.pathSeparator}root')
        ..createSync();
      final sep = Platform.pathSeparator;
      // 项目结构：
      //   a.mp4
      //   sub/b.mp4
      //   sub/inner/c.txt
      //   empty/            （空文件夹）
      //   .source/source.json  （必须被排除）
      File('${root.path}${sep}a.mp4').writeAsStringSync('x');
      Directory('${root.path}${sep}sub').createSync();
      File('${root.path}${sep}sub${sep}b.mp4').writeAsStringSync('x');
      Directory('${root.path}${sep}sub${sep}inner').createSync();
      File(
        '${root.path}${sep}sub${sep}inner${sep}c.txt',
      ).writeAsStringSync('x');
      Directory('${root.path}${sep}empty').createSync();
      final srcDir = Directory(SourceService.sourceDirOf(root.path))
        ..createSync();
      File(
        '${srcDir.path}${sep}source.json',
      ).writeAsStringSync(jsonEncode({'version': 1, 'entries': []}));
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    /// 展开/折叠指定名称目录的箭头。
    ///
    /// 不要用 `find.byIcon(Icons.chevron_right).first` —— 顶层文件夹按名称
    /// 升序排列，第一个箭头未必是目标目录（实测被 empty 抢走）。
    Future<void> toggleFolder(WidgetTester tester, String name) async {
      final arrow = find.descendant(
        of: find.ancestor(of: find.text(name), matching: find.byType(Row)),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Icon &&
              (w.icon == Icons.chevron_right || w.icon == Icons.expand_more),
        ),
      );
      await tester.tap(arrow.first);
      await tester.pump();
    }

    /// 打开选择器对话框。
    ///
    /// 对话框的扫描是**同步**的（见 `_scan` 注释），因此打开后一次 pump
    /// 即可拿到完整内容，不需要 runAsync 等待真实 I/O。
    Future<void> openPicker(
      WidgetTester tester, {
      List<String> selected = const [],
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showDialog<List<String>>(
                context: ctx,
                builder: (_) => SourceBindingPickerDialog(
                  itemPath: root.path,
                  selected: selected,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('递归列出全部层级，默认收起，并排除 .source/', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await openPicker(tester);
      expect(tester.takeException(), isNull);

      // 默认全部收起：只看到顶层的文件夹和文件
      expect(find.text('a.mp4'), findsOneWidget);
      expect(find.text('sub'), findsOneWidget);
      expect(find.text('empty'), findsOneWidget);
      expect(find.text('b.mp4'), findsNothing); // sub 未展开
      expect(find.text('inner'), findsNothing);
      expect(find.text('c.txt'), findsNothing);
      // .source 绝不出现在树里
      expect(find.text('.source'), findsNothing);
      expect(find.text('source.json'), findsNothing);
      // 收起状态下的空文件夹不显示提示（提示只在展开时出现）
      expect(find.text('（空文件夹）'), findsNothing);

      // 展开 sub → inner 与 b.mp4 出现（但 inner 自身仍收起）
      await toggleFolder(tester, 'sub');
      expect(find.text('b.mp4'), findsOneWidget);
      expect(find.text('inner'), findsOneWidget);
      expect(find.text('c.txt'), findsNothing);

      // 再展开 inner → c.txt 出现（三级递归）
      await toggleFolder(tester, 'inner');
      expect(find.text('c.txt'), findsOneWidget);
    });

    testWidgets('展开空文件夹才显示「（空文件夹）」提示', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await openPicker(tester);
      expect(find.text('（空文件夹）'), findsNothing);

      // 顶层只有 empty 一个空文件夹，展开它
      await toggleFolder(tester, 'empty');
      expect(find.text('（空文件夹）'), findsOneWidget);
    });

    testWidgets('勾选文件夹 → 子项显示「已被上级包含」且复选框禁用', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await openPicker(tester);

      // 勾选前不应有任何"已被上级包含"
      expect(find.text('已被上级包含'), findsNothing);

      // 点 sub 的复选框（默认收起状态下顶层顺序：empty, sub, a.mp4）
      await tester.tap(find.byType(Checkbox).at(1)); // 勾 sub
      await tester.pump();

      // 展开 sub → 其子项应显示"已被上级包含"且复选框禁用
      await toggleFolder(tester, 'sub');

      expect(
        find.text('已被上级包含').evaluate().length,
        greaterThanOrEqualTo(1),
        reason: 'sub 的子项未标记为被上级包含',
      );

      // 被包含项的 Checkbox：value == true 且 onChanged == null（不可改）
      final disabledChecked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((w) => w.value == true && w.onChanged == null)
          .length;
      expect(disabledChecked, greaterThanOrEqualTo(1), reason: '被包含的子项复选框未禁用');
    });

    testWidgets('勾文件夹后不残留冗余子项，确认回传结果正确', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      List<String>? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<List<String>>(
                  context: ctx,
                  builder: (_) =>
                      SourceBindingPickerDialog(itemPath: root.path),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // 按文本定位复选框，比数索引稳（树的扁平顺序会随展开状态变化）。
      Future<void> checkByName(String name) async {
        final box = find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(Row)),
          matching: find.byType(Checkbox),
        );
        await tester.tap(box.first, warnIfMissed: false);
        await tester.pump();
      }

      await checkByName('a.mp4');
      await checkByName('sub');

      // 展开 sub，其下 b.mp4 已被 sub 覆盖 → 复选框禁用，点击应无效
      await toggleFolder(tester, 'sub');
      await checkByName('b.mp4');

      // 摘要应为 2 项（a.mp4 + sub），不含被覆盖的 b.mp4
      expect(
        find.textContaining('已选 (2)'),
        findsOneWidget,
        reason: '勾了父文件夹后仍残留冗余子项',
      );

      await tester.tap(find.widgetWithText(FilledButton, '确定'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byType(SourceBindingPickerDialog),
        findsNothing,
        reason: '确认后对话框未关闭',
      );
      expect(result, isNotNull);
      expect(result!.toSet(), {
        'a.mp4',
        'sub',
      }, reason: '回传结果应为 a.mp4 + sub，实际：$result');
    });

    testWidgets('已有选中项打开时预勾选', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await openPicker(tester, selected: const ['a.mp4']);
      expect(find.textContaining('已选 (1)'), findsOneWidget);
    });

    testWidgets('预勾选深层项 → 自动展开其父路径，其他文件夹保持收起', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 预勾选三级深处的 sub/inner/c.txt
      await openPicker(tester, selected: const ['sub/inner/c.txt']);

      // 其父路径被自动展开 → c.txt 可见
      expect(find.text('sub'), findsOneWidget);
      expect(find.text('inner'), findsOneWidget);
      expect(find.text('c.txt'), findsOneWidget, reason: '预勾选的深层文件应自动展开到可见');
      expect(find.textContaining('已选 (1)'), findsOneWidget);

      // 无关的 empty 仍然收起（没有"（空文件夹）"提示）
      expect(find.text('（空文件夹）'), findsNothing);
    });

    testWidgets('取消返回 null（区别于"选了空"）', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      List<String>? result;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<List<String>>(
                  context: ctx,
                  builder: (_) =>
                      SourceBindingPickerDialog(itemPath: root.path),
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(closed, isTrue);
      expect(result, isNull, reason: '取消应返回 null');
    });
  });
}
