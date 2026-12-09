import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/services/source_service.dart';
import 'package:vivy_library/services/version_service.dart';

void main() {
  group('SourceService 附件目录', () {
    test('没有附件时 save 不创建 .source/files/，导入后才创建', () async {
      final root = await Directory.systemTemp.createTemp('vivy_source_test');
      addTearDown(() => root.delete(recursive: true));
      final itemPath = p.join(root.path, 'item');
      await Directory(itemPath).create(recursive: true);

      await SourceService.save(itemPath, SourceBundle.empty());
      expect(
        Directory(SourceService.filesDirOf(itemPath)).existsSync(),
        isFalse,
        reason: '无附件时不应自动创建 .source/files/',
      );

      final src = File(p.join(root.path, 'attach.txt'));
      await src.writeAsString('hello');
      await SourceService.importAttachments(itemPath, [src.path]);
      expect(
        Directory(SourceService.filesDirOf(itemPath)).existsSync(),
        isTrue,
      );
    });
  });

  group('VersionService', () {
    late Directory root;
    late String itemPath;
    late LibraryItem item;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('vivy_version_test');
      itemPath = p.join(root.path, 'item');
      await Directory(p.join(itemPath, 'sub', 'deep')).create(recursive: true);

      final info = ItemInfo.defaults('item').copyWith(
        title: '测试项目',
        type: 'video',
        contentRating: 'R-18',
        tags: const ['tag1', 'tag2'],
        classes: const ['class1'],
        description: '描述',
      );
      final preview = File(p.join(itemPath, 'preview.png'));
      await preview.writeAsBytes([0, 1, 2, 3]);

      await File(p.join(itemPath, 'video.mp4')).writeAsString('video');
      await File(p.join(itemPath, 'sub', 'a.txt')).writeAsString('a');
      await File(p.join(itemPath, 'sub', 'deep', 'b.txt')).writeAsString('bb');
      final subprojDir = Directory(p.join(itemPath, 'SubProj'));
      await subprojDir.create(recursive: true);
      await File(
        p.join(subprojDir.path, 'info.json'),
      ).writeAsString('{"define":"item","title":"SubProj","type":"picture"}');

      final src = File(p.join(root.path, 'attach.txt'));
      await src.writeAsString('attachment');
      await SourceService.importAttachments(itemPath, [src.path]);
      await SourceService.save(
        itemPath,
        SourceBundle(
          version: 1,
          entries: [
            SourceEntry(
              id: 'entry1',
              files: const ['video.mp4'],
              platformUrl: 'https://example.com',
              attachments: const ['files/attach.txt'],
            ),
          ],
        ),
      );

      item = LibraryItem(
        category: 'cat',
        categoryPath: root.path,
        folderName: 'item',
        path: itemPath,
        info: info,
        previewPath: preview.path,
        sizeInBytes: 0,
        modifiedTime: DateTime.now(),
      );
    });

    tearDown(() async {
      await root.delete(recursive: true);
    });

    test('创建版本、归档附件并记录多层文件清单', () async {
      final meta = await VersionService.create(
        item: item,
        effectiveInfo: item.info,
        name: 'v1',
        note: 'note',
      );

      final versionDir = Directory(
        VersionService.versionDirOf(itemPath, meta.id),
      );
      expect(versionDir.existsSync(), isTrue);
      expect(
        File(p.join(versionDir.path, 'version.json')).existsSync(),
        isTrue,
      );
      expect(File(p.join(versionDir.path, 'info.json')).existsSync(), isTrue);
      expect(File(p.join(versionDir.path, 'files.json')).existsSync(), isTrue);
      expect(
        File(p.join(versionDir.path, 'subprojects.json')).existsSync(),
        isTrue,
      );
      expect(File(p.join(versionDir.path, 'source.json')).existsSync(), isTrue);
      expect(
        File(
          p.join(versionDir.path, 'source_files', 'attach.txt'),
        ).existsSync(),
        isTrue,
      );
      expect(File(p.join(versionDir.path, 'preview.png')).existsSync(), isTrue);

      final infoJson =
          jsonDecode(
                await File(p.join(versionDir.path, 'info.json')).readAsString(),
              )
              as Map<String, dynamic>;
      expect(infoJson['preview'], 'preview.png');
      expect(infoJson['title'], '测试项目');

      final sourceJson =
          jsonDecode(
                await File(
                  p.join(versionDir.path, 'source.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final entries = sourceJson['entries'] as List<dynamic>;
      expect((entries.first as Map<String, dynamic>)['attachments'], [
        'source_files/attach.txt',
      ]);

      final filesJson =
          jsonDecode(
                await File(
                  p.join(versionDir.path, 'files.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final files = (filesJson['files'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final paths = files.map((f) => f['path']).toSet();
      expect(paths, contains('video.mp4'));
      expect(paths, contains('sub'));
      expect(paths, contains('sub/a.txt'));
      expect(paths, contains('sub/deep'));
      expect(paths, contains('sub/deep/b.txt'));
      expect(paths, isNot(contains('info.json')));
      expect(paths, isNot(contains('preview.png')));
      expect(paths.any((x) => x.toString().startsWith('.source')), isFalse);

      expect(VersionService.hasVersions(itemPath), isTrue);
      final list = await VersionService.list(itemPath);
      expect(list, hasLength(1));
      expect(list.first.name, 'v1');
      expect(list.first.fileCount, greaterThanOrEqualTo(3));

      final data = await VersionService.load(itemPath, meta.id);
      expect(data, isNotNull);
      expect(data!.info?.title, '测试项目');
      expect(data.previewPath, isNotNull);
      expect(data.source?.entries, hasLength(1));
      expect(data.sourceFiles, hasLength(1));
      expect(data.sourceFiles.first.path, 'source_files/attach.txt');
      expect(data.subprojects.map((e) => e.title), contains('SubProj'));
    });

    test('无来源时不会创建 source.json / source_files', () async {
      await Directory(
        SourceService.sourceDirOf(itemPath),
      ).delete(recursive: true);
      final itemWithoutSource = LibraryItem(
        category: item.category,
        categoryPath: item.categoryPath,
        folderName: item.folderName,
        path: item.path,
        info: item.info,
        previewPath: item.previewPath,
        sizeInBytes: item.sizeInBytes,
        modifiedTime: item.modifiedTime,
      );

      final meta = await VersionService.create(
        item: itemWithoutSource,
        effectiveInfo: item.info,
        name: 'no source',
        note: '',
      );
      final versionDir = Directory(
        VersionService.versionDirOf(itemPath, meta.id),
      );
      expect(
        File(p.join(versionDir.path, 'source.json')).existsSync(),
        isFalse,
      );
      expect(
        Directory(p.join(versionDir.path, 'source_files')).existsSync(),
        isFalse,
      );
    });
  });
}
