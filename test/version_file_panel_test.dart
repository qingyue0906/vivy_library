import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/script_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/services/version_service.dart';
import 'package:vivy_library/widgets/file_browser_panel.dart';

void main() {
  testWidgets('项目根目录空态同时显示来源与版本磁贴', (tester) async {
    final root =
        Directory.systemTemp.createTempSync('vivy_version_panel_');
    addTearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });
    final itemPath = p.join(root.path, 'item');
    Directory(itemPath).createSync(recursive: true);

    // 来源目录。
    final sourceDir =
        Directory(p.join(itemPath, '.source'))..createSync(recursive: true);
    File(p.join(sourceDir.path, 'source.json'))
        .writeAsStringSync('{"version":1,"entries":[]}');

    // 一个最小的有效版本目录。
    final versionDir = Directory(
        VersionService.versionDirOf(itemPath, 'v1'))
      ..createSync(recursive: true);
    File(p.join(versionDir.path, VersionService.metaFileName))
        .writeAsStringSync(
      '{"version":1,"id":"v1","name":"v1",'
      '"createdAt":"2026-11-01T00:00:00.000",'
      '"projectName":"item","fileCount":0}',
    );

    final info = ItemInfo.defaults('item').copyWith(title: '测试项目');
    final item = LibraryItem(
      category: 'cat',
      categoryPath: root.path,
      folderName: 'item',
      path: itemPath,
      info: info,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );

    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final state = LibraryState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: FileBrowserPanel(
            item: item,
            state: state,
            scriptService: ScriptService(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text(Strings.t('sourceInfo')), findsOneWidget);
    expect(find.text(Strings.t('versionEntriesTitle')), findsOneWidget);
    expect(find.text(Strings.t('noFiles')), findsOneWidget);
  });
}
