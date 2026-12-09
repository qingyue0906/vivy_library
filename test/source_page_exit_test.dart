import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/source_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 来源管理页的「快捷退出」：
/// - Esc 退出；
/// - 右键内容区空白处退出；
/// - 但右键**附件磁贴**仍是磁贴自己的右键菜单，不能被退出抢走
///   （这正是用 onSecondaryTapUp 而不是 onSecondaryTapDown 的原因）。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_exit_');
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
    // 附件目录同步落盘：setUp 是同步的，await 服务方法会来不及完成，
    // 页面就会渲染出「暂无附件」空态，后面的断言全部假通过。
    final filesDir = Directory(SourceService.filesDirOf(root.path))
      ..createSync(recursive: true);
    File(
      '${filesDir.path}${Platform.pathSeparator}note.txt',
    ).writeAsStringSync('hello');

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

  /// 把管理页 push 到一个真实 Navigator 上（pop 才可观测），
  /// 并等 `_reload()` 的真实磁盘 I/O 落地。
  Future<GlobalKey<NavigatorState>> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        navigatorKey: navKey,
        home: const Scaffold(body: Center(child: Text('HOME'))),
      ),
    );
    navKey.currentState!.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SourceManagerPage(item: item, state: LibraryState()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 轮询「加载指示消失」，而不是等一个固定时长：
    // 假时钟下 runAsync(真实延迟) 与 pump(重建) 必须交替。
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    return navKey;
  }

  testWidgets('Esc 退出来源管理页', (tester) async {
    await pumpPage(tester);
    expect(find.byType(SourceManagerPage), findsOneWidget);
    expect(
      find.text('note.txt'),
      findsOneWidget,
      reason: '页面没渲染出附件磁贴，说明还停在加载态或空态',
    );
    expect(tester.takeException(), isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SourceManagerPage), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('右键内容区空白处退出来源管理页', (tester) async {
    await pumpPage(tester);
    expect(find.text('note.txt'), findsOneWidget);

    // 右栏（x>421）磁贴下方的空白处
    await tester.tapAt(
      const Offset(900, 600),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SourceManagerPage), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('右键附件磁贴仍然是磁贴菜单，不会退出本页', (tester) async {
    await pumpPage(tester);
    expect(find.text('note.txt'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(
      tester.getCenter(find.text('note.txt')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(Strings.t('open')), findsOneWidget, reason: '磁贴右键菜单没弹出');
    expect(
      find.byType(SourceManagerPage),
      findsOneWidget,
      reason: '右键磁贴把整页也关掉了（退出手势抢了内层菜单）',
    );
  });
}
