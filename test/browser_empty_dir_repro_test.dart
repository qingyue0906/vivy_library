import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/script_service.dart';
import 'package:vivy_library/widgets/file_browser_panel.dart';

/// 「进入空子文件夹后鼠标卡死」问题的回归测试。
///
/// 根因（已定位）：详情面板「文件」标签页在空态时用
/// `SliverFillRemaining(hasScrollBody: false)` 包住文件面板，而该 sliver 的
/// `performLayout` 会对子节点调用 `getMaxIntrinsicHeight()`；
/// 原先空目录分支里用了 `LayoutBuilder`，它被索取 intrinsic 时**直接抛
/// FlutterError**（"LayoutBuilder does not support returning intrinsic
/// dimensions."）。布局中断后渲染树处于不一致状态，紧随其后的
/// post-frame `MouseTracker.updateAllDevices()` 命中该树时再抛异常，
/// 使 `_debugDuringDeviceUpdate` 永久卡在 true —— 之后每个鼠标事件都在
/// 派发手势前抛断言，表现为鼠标整体失效 / 界面"卡死"。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_browser_repro_');
    root = Directory('${tmp.path}${Platform.pathSeparator}root')..createSync();
    Directory('${root.path}${Platform.pathSeparator}emptySub').createSync();
    item = LibraryItem(
      category: 'tmp',
      categoryPath: tmp.path,
      folderName: 'root',
      path: root.path,
      info: ItemInfo.hardcodedDefaults,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );
    for (final n in ['p1.jpg', 'p2.jpg', 'p3.jpg', 'preview.jpg']) {
      File('${root.path}${Platform.pathSeparator}$n').writeAsStringSync('x');
    }
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 按真实操作还原：鼠标先在文件夹磁贴上停留（触发 Tooltip 浮层），
  /// 再双击进入空文件夹；[buildShell] 负责面板外层结构。
  Future<void> enterEmptySub(
    WidgetTester tester,
    Widget Function(Widget panel) buildShell, {
    Future<void> Function(WidgetTester tester)? onEntered,
  }) async {
    final state = LibraryState();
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
          body: AnimatedBuilder(
            animation: state,
            builder: (context, _) => buildShell(panel),
          ),
        ),
      ),
    );
    await tester.pump();

    final tile = find.text('emptySub');
    expect(tile, findsWidgets);
    final center = tester.getCenter(tile.first);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    await mouse.moveTo(center);
    await tester.pump();

    // 先在其它磁贴间移动，制造 enter/exit 抖动
    final others = find.text('p1.jpg');
    if (others.evaluate().isNotEmpty) {
      await mouse.moveTo(tester.getCenter(others.first));
      await tester.pump();
      await mouse.moveTo(center);
      await tester.pump();
    }

    // 停留超过 Tooltip 的 waitDuration(500ms)，让浮层真正显示出来
    await mouse.moveTo(center + const Offset(1, 0));
    await tester.pump(const Duration(milliseconds: 700));

    // 双击进入（两次点击间隔 < 300ms）
    await tester.tapAt(center, kind: PointerDeviceKind.mouse);
    await tester.tapAt(center, kind: PointerDeviceKind.mouse);
    if (onEntered != null) await onEntered(tester);

    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    // 进入后再移动鼠标，触发 mouse device update
    await mouse.moveTo(center + const Offset(8, 8));
    await tester.pump();
    await mouse.moveTo(center + const Offset(-8, -8));
    await tester.pump();

    expect(find.text('返回上一级'), findsWidgets);
  }

  testWidgets('根因固化：LayoutBuilder 放进 SliverFillRemaining 会被索取 intrinsic 而抛错', (
    tester,
  ) async {
    // 直接捕获渲染库报出的错误文案（默认 onError 会把测试标记为失败，
    // 这里主动接管以便断言具体原因）
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add('${details.exception}');
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 200)),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        const SizedBox(height: 100),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    } finally {
      FlutterError.onError = previous;
    }
    expect(
      errors.any((e) => e.contains('intrinsic')),
      isTrue,
      reason:
          'SliverFillRemaining.performLayout 会对子节点索取固有高度，'
          '而 LayoutBuilder 不支持 intrinsic —— 空态内容里不能出现 LayoutBuilder',
    );
  });

  testWidgets('底部文件面板（非嵌入，高度有界）：进入空文件夹', (tester) async {
    await enterEmptySub(
      tester,
      (panel) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 600, height: 400, child: panel),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情面板"文件"标签页（空态从 SliverToBoxAdapter 切到 SliverFillRemaining）', (
    tester,
  ) async {
    final tabEmpty = ValueNotifier<bool>(false);
    addTearDown(tabEmpty.dispose);

    await enterEmptySub(
      tester,
      (panel) => ValueListenableBuilder<bool>(
        valueListenable: tabEmpty,
        builder: (context, isEmptyTab, _) => CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 200)),
            // 与 detail_panel 一致：空态用 SliverFillRemaining，
            // 非空态用 SliverToBoxAdapter —— 切换会重跑 sliver 的 performLayout
            isEmptyTab
                ? SliverFillRemaining(hasScrollBody: false, child: panel)
                : SliverToBoxAdapter(child: panel),
          ],
        ),
      ),
      // 与面板导航同一帧内切换 sliver 类型（真实场景由 detail_panel 的
      // onDirectoryChanged 回调 setState 触发）
      onEntered: (_) async => tabEmpty.value = true,
    );
    expect(tester.takeException(), isNull);
  });
}
