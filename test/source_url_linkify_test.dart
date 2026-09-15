import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/source_service.dart';
import 'package:vivy_library/widgets/source_manager_page.dart';

/// 锁定第 2 项需求：来源管理页里出现的 URL 必须是
/// 「主题色 + 下划线 + 可点击」的富文本，而不是纯文本。
///
/// 之所以要能断言到 recognizer，是因为"看起来像链接"和"点了真的会开"
/// 是两件事：只把颜色改蓝很容易，但漏挂手势的话用户点下去毫无反应，
/// 这类回退很难靠肉眼发现。
void main() {
  late Directory tmp;
  late Directory root;
  late LibraryItem item;

  const kPlatformUrl = 'https://example.com/platform/post/12345';
  const kDownloadUrl = 'https://pan.example.com/s/abcdef';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_src_url_');
    root = Directory('${tmp.path}${Platform.pathSeparator}root')..createSync();
    File('${root.path}${Platform.pathSeparator}a.mp4').writeAsStringSync('x');

    item = LibraryItem(
      category: 'tmp',
      categoryPath: tmp.path,
      folderName: 'root',
      path: root.path,
      info: ItemInfo.hardcodedDefaults,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );

    // 写入一条带 URL 的来源，其中「处理说明」故意混入
    // 中文备注 + 提取码 + URL，模拟自由格式文本框的真实内容。
    //
    // 注意：这里必须走同步写盘。SourceService.save() 是 async，
    // 而 setUp 是同步的；不等它写完页面就 _reload()，会读到空 bundle
    // （表现为页面显示"暂无来源记录"，测试直接失败）。
    final entry = SourceEntry.create(files: const ['a.mp4'])
        .copyWith(
          platformUrl: kPlatformUrl,
          downloadUrl: kDownloadUrl,
          processing: '二次压制，压缩密码 1234，参考 $kPlatformUrl 说明',
        );
    final dir = Directory(SourceService.sourceDirOf(root.path))
      ..createSync(recursive: true);
    Directory('${dir.path}${Platform.pathSeparator}files')
        .createSync(recursive: true);
    File(SourceService.jsonPathOf(root.path)).writeAsStringSync(
      const JsonEncoder.withIndent('  ')
          .convert(SourceBundle(version: 1, entries: [entry]).toJson()),
      encoding: utf8,
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async {
        switch (call.method) {
          case 'isMaximized':
          case 'isFullScreen':
          case 'isMinimized':
            return false;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    );
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 等 `_reload()` 的真实磁盘 I/O 结束。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// 取出所有「带 TapGestureRecognizer 的 TextSpan」，即被识别为链接的片段。
  List<TextSpan> linksOf(WidgetTester tester) {
    final out = <TextSpan>[];
    for (final w in tester.widgetList<Text>(find.byType(Text))) {
      final span = w.textSpan;
      if (span is! TextSpan) continue;
      void walk(InlineSpan s) {
        if (s is TextSpan) {
          if (s.recognizer is TapGestureRecognizer) out.add(s);
          for (final child in s.children ?? const <InlineSpan>[]) {
            walk(child);
          }
        }
      }

      walk(span);
    }
    return out;
  }

  testWidgets('来源页：platformUrl / downloadUrl 渲染为可点击富文本', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: LibraryState()),
      ),
    );
    await settle(tester);

    expect(tester.takeException(), isNull);

    // 入口磁贴用的 .source/ 真被识别了，说明数据确实加载出来了
    expect(SourceService.hasSourceDir(root.path), isTrue);

    final links = linksOf(tester);
    final texts = links.map((s) => s.text ?? '').toList();

    expect(texts, contains(kPlatformUrl), reason: '平台网址未识别为链接：$texts');
    expect(texts, contains(kDownloadUrl), reason: '下载链接未识别为链接：$texts');
    // 自由格式「处理说明」里的 URL 也要被识别出来
    expect(
      texts.where((t) => t == kPlatformUrl).length,
      greaterThanOrEqualTo(2),
      reason: '处理说明中的 URL 未被识别：$texts',
    );

    // 样式：主题色 + 下划线
    final cs = ThemeData(platform: TargetPlatform.windows).colorScheme;
    for (final s in links) {
      expect(s.style?.color, cs.primary, reason: '${s.text} 不是主题色');
      expect(s.style?.decoration, TextDecoration.underline);
    }
  });

  testWidgets('来源页：URL 外的普通文本不挂手势', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: SourceManagerPage(item: item, state: LibraryState()),
      ),
    );
    await settle(tester);

    final linkTexts =
        linksOf(tester).map((s) => s.text ?? '').toList();
    expect(linkTexts, isNotEmpty, reason: '一个链接都没识别到');

    for (final t in linkTexts) {
      // 挂了手势的片段必须整体就是一个 URL：
      // 既不能把中文备注/提取码卷进来（例如"压缩密码 1234"），
      // 也不能把 URL 的前后缀切错。
      expect(t.startsWith('http'), isTrue, reason: '非 URL 片段挂了手势：$t');
      expect(t.contains(' '), isFalse, reason: '链接里混进了空白/中文：$t');
      expect(
        RegExp(r'^https?://\S+$').hasMatch(t),
        isTrue,
        reason: '链接片段不是完整 URL：$t',
      );
    }
  });
}
