import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/services/version_service.dart';
import 'package:vivy_library/widgets/version_history_page.dart';

void main() {
  testWidgets('过往版本页渲染版本列表与详情', (tester) async {
    final root = Directory.systemTemp.createTempSync('vivy_version_page_');
    addTearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });
    final itemPath = p.join(root.path, 'item');
    Directory(itemPath).createSync(recursive: true);

    final versionDir = Directory(VersionService.versionDirOf(itemPath, 'v1'))
      ..createSync(recursive: true);
    File(
      p.join(versionDir.path, VersionService.metaFileName),
    ).writeAsStringSync(
      '{"version":1,"id":"v1","name":"第一个版本",'
      '"createdAt":"2026-11-01T12:30:00.000",'
      '"projectName":"item","fileCount":1}',
    );
    File(
      p.join(versionDir.path, VersionService.infoFileName),
    ).writeAsStringSync(
      '{"title":"项目标题","type":"video","contentrating":"R-18",'
      '"rating":8,"tags":["tag"],"class":["class"]}',
    );
    File(
      p.join(versionDir.path, VersionService.filesFileName),
    ).writeAsStringSync(
      '{"version":1,"files":[{"path":"video.mp4","size":10,'
      '"modified":"2026-11-01T12:00:00.000","dir":false}]}',
    );
    final sourceFilesDir = Directory(
      p.join(versionDir.path, VersionService.sourceFilesDirName),
    )..createSync(recursive: true);
    File(p.join(sourceFilesDir.path, 'attach.txt')).writeAsStringSync('a');
    File(
      p.join(versionDir.path, VersionService.sourceFileName),
    ).writeAsStringSync(
      '{"version":1,"entries":[{"id":"e1","files":["video.mp4"],'
      '"attachments":["source_files/attach.txt"]}]}',
    );

    final info = ItemInfo.defaults('item').copyWith(title: '项目标题');
    final item = LibraryItem(
      category: 'cat',
      categoryPath: root.path,
      folderName: 'item',
      path: itemPath,
      info: info,
      sizeInBytes: 0,
      modifiedTime: DateTime.now(),
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          if (call.method == 'isMaximized') return false;
          if (call.method == 'isFullScreen') return false;
          if (call.method == 'isMinimized') return false;
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('window_manager'),
            null,
          );
    });

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: VersionHistoryPage(item: item),
      ),
    );
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text(Strings.t('versionOverview')).evaluate().isNotEmpty) {
        break;
      }
    }

    expect(tester.takeException(), isNull);
    expect(find.text('第一个版本'), findsWidgets);
    expect(find.text(Strings.t('versionOverview')), findsWidgets);
    expect(find.text(Strings.t('versionSource')), findsWidgets);
    expect(find.text(Strings.t('versionFiles')), findsWidgets);
    expect(find.text(Strings.t('versionOpenFolder')), findsOneWidget);

    await tester.tap(find.text(Strings.t('versionSource')).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('attach.txt'), findsWidgets);
    expect(find.byIcon(Icons.attach_file), findsWidgets);
  });
}
