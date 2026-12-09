import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 回归：附件为空时管理页不得出现布局期异常。
///
/// 根因（由 debug 日志堆栈确认）：
/// `_buildAttachmentsList` 的附件空态用了 `SizedBox(height: double.infinity)`，
/// 而该方法的返回值**始终**被放进外层 ListView 的 children 里 —— ListView 需要
/// 每个子项有确定高度，无限高度会让父级 `RenderSliverList.performLayout` 抛
/// "RenderBox was not laid out"，随后 post-frame 的 MouseTracker 更新命中
/// 这棵不一致的渲染树再次抛错，把 `_debugDuringDeviceUpdate` 永久置为 true，
/// 表现为鼠标整体失效（界面"卡死"）。
///
/// 触发条件就是"项目没有来源"：无 `.source/` → 无附件 → 走空态分支。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_layout_');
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
    // 无 .source/ —— 附件必然为空
    File('${root.path}${Platform.pathSeparator}a.mp4').writeAsStringSync('x');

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

  /// 不固定 surfaceSize，并分别按窄屏/宽屏两个分支各跑一次 ——
  /// 两条路径都会把"附件空态"放进 ListView 的 children。
  Future<void> pumpAndCheck(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final state = LibraryState();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: state),
      ),
    );
    // _reload() 走真实磁盘 I/O（dart:io），必须在真时钟下多轮让出，
    // 再 pump 把结果反映到 UI —— 单次 delay + pump 往往仍停在加载态。
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }

    final err = tester.takeException();
    expect(err, isNull, reason: '附件为空时管理页布局抛异常（$size）：$err');
    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: '页面仍停在加载态，说明 _reload() 未完成',
    );
    // 用 textContaining：空态文案里还带了"可拖入文件"的提示，措辞可能再调。
    expect(
      find.textContaining('暂无附件'),
      findsWidgets,
      reason: '空附件提示未渲染 —— 说明该分支没有正常完成布局',
    );
  }

  testWidgets('附件为空 · 窄屏（<900，外层单列 ListView）', (tester) async {
    await pumpAndCheck(tester, const Size(600, 900));
  });

  testWidgets('附件为空 · 宽屏（>=900，左右分栏，各自 ListView）', (tester) async {
    await pumpAndCheck(tester, const Size(1300, 900));
  });
}
