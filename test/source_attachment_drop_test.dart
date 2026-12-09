import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/source_service.dart';
import 'package:vivy_library/widgets/source_edit_dialog.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 附件拖入（第 4 项）：两个入口都要能拖入文件并高亮。
///
/// ## 为什么直接伪造平台通道消息
///
/// `desktop_drop` 的 `DropTarget` 并不走 Flutter 的手势系统 —— 它是在
/// `initState` 里向 `MethodChannel('desktop_drop')` 注册**入站**消息处理
/// （见该包 `src/channel.dart` 的 `_handleMethodChannel`），由原生侧把
/// `entered` / `exited` / `performOperation` 推进来。所以"模拟拖拽"就是伪造
/// 平台下行消息，比在测试里替换掉 `DropTarget` 更接近真实链路：
/// 坐标换算（`_scaleHoverPoint`）、`paintBounds` 命中判定、拖拽状态机
/// 都真的跑了一遍。
///
/// 由此带来两个必须照顾到的点：
/// - **坐标要乘 devicePixelRatio**：包内在 Windows 上会把收到的点**除以**
///   dpr 再与本地坐标比对。
/// - **必须先 `entered` 再 `performOperation`**：`DropDoneEvent` 只在非 idle
///   状态下才回调 `onDragDone`（Linux 除外），直接发 done 会被丢掉。
void main() {
  late Directory tmp;
  late Directory root;
  late Directory outside;
  late LibraryItem item;

  /// 模拟"从桌面拖进来"的源文件。
  late File srcFile;
  late String srcName;

  /// 导入后应落在 `.source/files/` 下的绝对路径。
  String destPathOf(String name) =>
      '${SourceService.filesDirOf(root.path)}'
      '${Platform.pathSeparator}$name';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_drop_');
    root = Directory('${tmp.path}${Platform.pathSeparator}root')..createSync();
    outside = Directory('${tmp.path}${Platform.pathSeparator}outside')
      ..createSync();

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

    srcName = 'dragged.txt';
    srcFile = File('${outside.path}${Platform.pathSeparator}$srcName')
      ..writeAsStringSync('拖进来的内容');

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

  // ====================== 拖拽模拟 ======================

  /// 以"平台侧"身份向 desktop_drop 通道发一条方法调用。
  Future<void> sendDropEvent(String method, Object? args) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'desktop_drop',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          ),
          (ByteData? _) {},
        );
  }

  /// 投放区中心点，换算成平台侧坐标（raw = 逻辑坐标 × dpr）。
  ///
  /// dpr 直接从被测 widget 的 `MediaQuery` 里取，而不是用
  /// `tester.view.devicePixelRatio` —— 包内就是读这个值来换算的，
  /// 取同一个来源才不会有偏差。
  List<double> rawCenterOf(WidgetTester tester, Finder zone) {
    final dpr = MediaQuery.of(tester.element(zone)).devicePixelRatio;
    final c = tester.getCenter(zone);
    return [c.dx * dpr, c.dy * dpr];
  }

  /// 悬停到投放区上方（触发高亮）。
  Future<void> hoverOver(WidgetTester tester, Finder zone) async {
    final pos = rawCenterOf(tester, zone);
    await tester.runAsync(() => sendDropEvent('entered', pos));
    await tester.pump();
  }

  /// 在投放区上方松手，把 [paths] 交给应用处理。
  ///
  /// 导入是「`onDragDone` 里 fire-and-forget 的真实磁盘 I/O」：测试拿不到
  /// 那个 Future；而且文件落盘之后调用方还会再重扫一次附件目录（管理页的
  /// `_reload()`），界面要等两步都完成才变。所以这里沿用仓库里既有的做法
  /// **多轮轮询 + pump**，直到 [untilText] 真的出现在界面上；不给
  /// [untilText] 时只等一小段，用于"断言什么都没发生"的用例。
  ///
  /// **不能等到文件出现就收工** —— 那时 `_reload()` 还没跑完，磁贴/chip
  /// 尚未重建，断言会以"文件明明导入了但界面没有"的假失败收场。
  ///
  /// 另外 `runAsync` 内部不能再调 `pump`（`TestAsyncUtils.guard` 会报冲突），
  /// 所以"让出真时钟"和 `pump` 必须交替放在两层里。
  Future<void> releaseOnto(
    WidgetTester tester,
    Finder zone,
    List<String> paths, {
    String? untilText,
  }) async {
    final pos = rawCenterOf(tester, zone);
    await tester.runAsync(() async {
      // 真实拖拽在 entered 之后还会持续发 updated，最后才是 performOperation；
      // 补一发既贴近真实事件序列，也顺带覆盖了包里的 DropUpdateEvent 分支。
      await sendDropEvent('updated', pos);
      await sendDropEvent('performOperation', paths);
    });
    await tester.pump();

    final rounds = untilText == null ? 8 : 60;
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();
      if (untilText != null && find.text(untilText).evaluate().isNotEmpty) {
        break;
      }
    }
  }

  /// 投放区容器的装饰。
  ///
  /// `DropTarget.build` 直接 return `widget.child`，所以 `DropTarget.child`
  /// 就是那个带高亮边框的 `Container`，比在树里按类型找 Container 精确。
  BoxDecoration dropZoneDeco(WidgetTester tester) {
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    return (target.child as Container).decoration! as BoxDecoration;
  }

  ColorScheme schemeOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(DropTarget))).colorScheme;

  // ====================== 入口一：来源管理页附件面板 ======================

  /// 挂载管理页并等 `_reload()`（真实磁盘 I/O）跑完。
  Future<void> pumpManager(WidgetTester tester, {LibraryState? state}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: state ?? LibraryState()),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
  }

  testWidgets('管理页（宽屏）· 拖入文件：先高亮，松手后导入并复原', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpManager(tester);

    final zone = find.byType(DropTarget);
    expect(zone, findsOneWidget, reason: '附件面板应可投放');
    expect(find.textContaining('暂无附件'), findsWidgets);

    // 未拖拽时不应有高亮（管理页的高亮边框只在拖拽时存在）
    expect(dropZoneDeco(tester).border, isNull);
    expect(dropZoneDeco(tester).color, isNull);

    await hoverOver(tester, zone);
    final hovered = dropZoneDeco(tester);
    expect(hovered.border, isNotNull, reason: '拖入时应出现高亮描边');
    expect(hovered.border!.top.color, schemeOf(tester).primary);
    expect(hovered.color, isNotNull, reason: '拖入时应出现高亮底色');

    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);

    // 松手后高亮复原
    expect(dropZoneDeco(tester).border, isNull, reason: '松手后高亮应复原');
    expect(dropZoneDeco(tester).color, isNull);
    // 文件真的落进 .source/files/ 并出现在附件网格里
    expect(File(destPathOf(srcName)).existsSync(), isTrue);
    expect(find.text(srcName), findsOneWidget);
    expect(find.textContaining('暂无附件'), findsNothing);
  });

  testWidgets('管理页（窄屏）· 拖入文件同样生效', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpManager(tester);

    final zone = find.byType(DropTarget);
    expect(zone, findsOneWidget);

    await hoverOver(tester, zone);
    expect(dropZoneDeco(tester).color, isNotNull);

    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);

    expect(File(destPathOf(srcName)).existsSync(), isTrue);
    expect(find.text(srcName), findsOneWidget);
  });

  testWidgets('管理页拖入不会连带触发下层投放区（真实症状：弹出「创建项目」）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // desktop_drop 会把拖拽事件广播给**所有**已注册的 DropTarget，
    // 包括被路由盖住、肉眼看不见的那些（该包文档里明确提醒过）。
    // shell 页面上那个"把文件拖到网格 → 创建项目"的投放区因此会被连带触发，
    // 于是"在来源页拖入附件"会莫名弹出创建项目对话框。
    final state = LibraryState();
    final leaked = <String>[];
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: _FakeGridDropZone(
          state: state,
          onFilesDropped: leaked.addAll,
          // 用 Navigator 承载来源页，而不是直接把它放在 home 上：
          // 关闭页面时**只有页面子树被卸载**，外层那个 ListenableBuilder
          // （真实 app 里是 shell 页面）仍然存活 —— 这正是
          // "widget tree was locked" 能触发的前提。
          // 若用 pumpWidget 换掉整棵树，监听者自己也已经 defunct，
          // 异常根本不会发生，测试就假绿了。
          child: Navigator(
            key: navigatorKey,
            onGenerateRoute: (_) => MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => SourceManagerPage(item: item, state: state),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }

    // 挂载阶段不能在 build 中 notifyListeners —— 那会触发
    // "setState() or markNeedsBuild() called during build"，框架拒绝重建，
    // 抑制标志就传不到下层投放区（表现为抑制完全失效）。
    expect(
      tester.takeException(),
      isNull,
      reason: '来源页挂载触发了异常（常见于 initState 里同步 notifyListeners）',
    );
    expect(state.modalDropActive, isTrue, reason: '来源页打开后应置位 modalDropActive');

    // 只取管理页附件区自己那个投放区
    final zone = find.descendant(
      of: find.byType(SourceManagerPage),
      matching: find.byType(DropTarget),
    );
    expect(zone, findsOneWidget);

    await hoverOver(tester, zone);
    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);

    expect(leaked, isEmpty, reason: '来源页的投放区应独占事件，不能连带触发下层的"创建项目"投放区');
    // 该导入的还是要导入
    expect(File(destPathOf(srcName)).existsSync(), isTrue);

    // 关掉来源页后标志必须复位：否则网格的"拖入即创建项目"会永久失效。
    // 这一步同样不能在 dispose 里同步 notifyListeners ——
    // dispose 处在 BuildOwner.finalizeTree 的 lockState 内部，树是锁着的
    // （"setState() or markNeedsBuild() called when widget tree was locked"）。
    navigatorKey.currentState!.pop();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      if (find.byType(SourceManagerPage).evaluate().isEmpty) break;
    }
    expect(find.byType(SourceManagerPage), findsNothing);
    expect(
      tester.takeException(),
      isNull,
      reason: '退出来源页触发了异常（常见于 dispose 里同步 notifyListeners）',
    );
    expect(state.modalDropActive, isFalse, reason: '来源页卸载后应复位 modalDropActive');
  });

  testWidgets('管理页 · 拖入文件夹被忽略（附件只收文件）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpManager(tester);

    final zone = find.byType(DropTarget);
    await hoverOver(tester, zone);
    // outside 是个目录：拖入后应当既不报错、也不产生任何附件
    await releaseOnto(tester, zone, [outside.path]);

    expect(tester.takeException(), isNull);
    final filesDir = Directory(SourceService.filesDirOf(root.path));
    expect(
      filesDir.existsSync() && filesDir.listSync().isNotEmpty,
      isFalse,
      reason: '拖入目录不应导入任何附件',
    );
    expect(find.textContaining('暂无附件'), findsWidgets);
  });

  testWidgets('管理页 · 快照（只读）模式不装投放区', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpManager(tester, state: _SnapshotState());

    expect(find.byType(DropTarget), findsNothing, reason: '快照只读模式下不应接受拖入');
    expect(find.textContaining('暂无附件'), findsWidgets);
  });

  // ====================== 入口二：添加来源对话框 ======================
  //
  // 这个入口的附件语义与上面的管理页**刻意不同**：它只是"编辑中的草稿"，
  // 选/拖入的附件先暂存，点「保存」才真正复制进 `.source/files/`，
  // 取消则不留痕。下面几条用例把这条差异钉住。

  /// 挂载一个能弹出 [SourceEditDialog] 的最小宿主。
  ///
  /// 对话框 `Navigator.pop` 回来的 [SourceEntry] 会追加进 [onResult]
  /// （取消时为 null），用于断言"保存后回传的附件清单"。
  Future<void> pumpEditDialog(
    WidgetTester tester, {
    List<SourceEntry?>? onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () async {
              final r = await showDialog<SourceEntry>(
                context: ctx,
                builder: (_) => SourceEditDialog(
                  itemPath: root.path,
                  entry: SourceEntry.create(),
                  isNew: true,
                ),
              );
              onResult?.add(r);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// 点对话框某个按钮，并等它内部可能存在的真实磁盘 I/O 跑完
  /// （保存会逐个复制待导入附件），直到对话框真的关掉。
  Future<void> tapDialogAndSettle(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();
      if (find.byType(SourceEditDialog).evaluate().isEmpty) break;
    }
  }

  testWidgets('编辑对话框 · 拖入文件：只暂存为「待导入」，不落盘', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpEditDialog(tester);

    final cs = schemeOf(tester);
    final zone = find.byType(DropTarget);
    expect(zone, findsOneWidget);
    expect(find.text('无附件'), findsOneWidget);

    // 对话框里的投放区**常驻一圈描边**（与 create_item_dialog 的导入区一致），
    // 所以静止态不能用 border == null 判定，要看颜色和有没有淡色底。
    final idle = dropZoneDeco(tester);
    expect(idle.color, isNull, reason: '静止态不应有高亮底色');
    expect(idle.border!.top.color, cs.outlineVariant);
    expect(idle.border!.top.width, 1);

    await hoverOver(tester, zone);
    final hovered = dropZoneDeco(tester);
    expect(hovered.border!.top.color, cs.primary, reason: '拖入时描边应变为主题色');
    expect(hovered.border!.top.width, 2);
    expect(hovered.color, cs.primary.withValues(alpha: 0.08));

    // 暂存后 chip 显示的是**原文件名**（相对路径还不存在）
    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);

    expect(dropZoneDeco(tester).color, isNull, reason: '松手后高亮应复原');
    expect(find.text(srcName), findsOneWidget);
    expect(find.text('无附件'), findsNothing);
    // 关键：文件还在外面，没有复制进 .source/files/
    expect(
      File(destPathOf(srcName)).existsSync(),
      isFalse,
      reason: '对话框里的附件应当延迟到保存时才落盘',
    );
  });

  testWidgets('编辑对话框 · 点保存才复制进来，并回传新的附件清单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <SourceEntry?>[];
    await pumpEditDialog(tester, onResult: results);

    final zone = find.byType(DropTarget);
    await hoverOver(tester, zone);
    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);
    expect(File(destPathOf(srcName)).existsSync(), isFalse);

    await tapDialogAndSettle(tester, '保存');

    expect(
      File(destPathOf(srcName)).existsSync(),
      isTrue,
      reason: '保存后才应真正复制进 .source/files/',
    );
    expect(results, hasLength(1));
    expect(results.single?.attachments, [
      '${SourceService.filesDirName}/$srcName',
    ]);
  });

  testWidgets('编辑对话框 · 点取消不落盘（草稿不留痕）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <SourceEntry?>[];
    await pumpEditDialog(tester, onResult: results);

    final zone = find.byType(DropTarget);
    await hoverOver(tester, zone);
    await releaseOnto(tester, zone, [srcFile.path], untilText: srcName);

    await tapDialogAndSettle(tester, '取消');

    expect(results, [null]);
    expect(File(destPathOf(srcName)).existsSync(), isFalse);
    final filesDir = Directory(SourceService.filesDirOf(root.path));
    expect(
      filesDir.existsSync() && filesDir.listSync().isNotEmpty,
      isFalse,
      reason: '取消后不该在 .source/files/ 留下任何东西',
    );
  });

  testWidgets('编辑对话框 · 拖入多个文件一次全部暂存并随保存导入', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <SourceEntry?>[];
    await pumpEditDialog(tester, onResult: results);

    final second = File('${outside.path}${Platform.pathSeparator}b.txt')
      ..writeAsStringSync('second');
    final zone = find.byType(DropTarget);
    await hoverOver(tester, zone);
    await releaseOnto(tester, zone, [
      srcFile.path,
      second.path,
    ], untilText: 'b.txt');

    expect(File(destPathOf('b.txt')).existsSync(), isFalse);

    await tapDialogAndSettle(tester, '保存');

    expect(File(destPathOf(srcName)).existsSync(), isTrue);
    expect(File(destPathOf('b.txt')).existsSync(), isTrue);
    expect(results.single?.attachments, hasLength(2));
  });

  testWidgets('编辑对话框打开时，管理页附件区让位（同一批文件不会被导入两遍）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpManager(tester);

    // 从管理页真的把「添加来源」对话框点出来。
    // 「添加来源」在左栏标题行和条目空态里各有一个（都调 _addEntry），取第一个即可。
    await tester.tap(find.text('添加来源').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SourceEditDialog), findsOneWidget);

    // 对话框自己那个投放区（对话框走的是根 Overlay，不是页面的子树）
    final dialogZone = find.descendant(
      of: find.byType(SourceEditDialog),
      matching: find.byType(DropTarget),
    );
    expect(dialogZone, findsOneWidget);

    await hoverOver(tester, dialogZone);
    await releaseOnto(tester, dialogZone, [srcFile.path], untilText: srcName);

    // 管理页那层已被 `enable: false` 摘掉监听：磁盘上不应该有东西
    expect(
      File(destPathOf(srcName)).existsSync(),
      isFalse,
      reason: '对话框打开时，背后的管理页附件区不应抢走这次 drop',
    );
    expect(find.text(srcName), findsOneWidget, reason: '应由对话框暂存');
  });
}

/// 只读（快照）模式的替身：`isSnapshotMode` 直接返回 true。
///
/// 真正进快照模式要 `loadSnapshot(meta)` 读一份真实快照，会在用户的
/// `%APPDATA%` 里造数据、还要先建好整个库目录结构，代价远大于收益。
/// 这里要验的只是"只读时不给装投放区"这一条分支。
class _SnapshotState extends LibraryState {
  @override
  bool get isSnapshotMode => true;
}

/// shell 页面上"把文件拖到网格 = 创建项目"那个投放区的站位替身。
///
/// 两处必须还原真实实现，否则测试会假绿：
/// 1. **`modalDropActive` 是作为 widget 属性传下去的**（`grid_area` 里就是
///    `modalDropActive: state.modalDropActive`），要生效必须经过一次 rebuild。
///    早期版本我在回调里**直接读** `state.modalDropActive`，那样即使框架
///    因为"build 阶段 notifyListeners"而拒绝重建，测试照样通过 —— 完全漏掉了
///    真实症状（flag 置了但 grid_area 拿到的还是旧值）。
/// 2. **保留 DropTarget 结构**（不用 `enable`、不换 child），只在回调里判断后
///    提前返回 —— 真实实现刻意如此，因为换 child 会让子树整体重挂载。
///    DropTarget 必须始终注册在案，才能复现"被路由盖住也照样收到事件"的问题。
class _FakeGridDropZone extends StatelessWidget {
  const _FakeGridDropZone({
    required this.state,
    required this.onFilesDropped,
    required this.child,
  });

  final LibraryState state;

  /// 真实代码里，走到这里就会 `showDialog(CreateItemDialog(...))`。
  final ValueChanged<List<String>> onFilesDropped;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => _GridDropTarget(
        modalDropActive: state.modalDropActive,
        onFilesDropped: onFilesDropped,
        child: child,
      ),
    );
  }
}

class _GridDropTarget extends StatefulWidget {
  const _GridDropTarget({
    required this.modalDropActive,
    required this.onFilesDropped,
    required this.child,
  });

  final bool modalDropActive;
  final ValueChanged<List<String>> onFilesDropped;
  final Widget child;

  @override
  State<_GridDropTarget> createState() => _GridDropTargetState();
}

class _GridDropTargetState extends State<_GridDropTarget> {
  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragDone: (detail) {
        if (widget.modalDropActive) return;
        widget.onFilesDropped(detail.files.map((f) => f.path).toList());
      },
      child: widget.child,
    );
  }
}
