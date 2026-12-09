import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vivy_library/services/file_import_service.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('vivy_import_test_');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('countFiles 递归统计目录内的文件', () async {
    final src = Directory(p.join(temp.path, 'src'))..createSync();
    File(p.join(src.path, 'a.txt')).writeAsStringSync('a');
    Directory(p.join(src.path, 'sub')).createSync();
    File(p.join(src.path, 'sub', 'b.txt')).writeAsStringSync('b');

    expect(await FileImportService.countFiles(src.path), 2);
    expect(await FileImportService.countFiles(p.join(src.path, 'a.txt')), 1);
  });

  test('copyAll 复制目录树并按文件数汇报进度', () async {
    final src = Directory(p.join(temp.path, 'src'))..createSync();
    File(p.join(src.path, 'a.txt')).writeAsStringSync('a');
    Directory(p.join(src.path, 'sub')).createSync();
    File(p.join(src.path, 'sub', 'b.txt')).writeAsStringSync('b');
    final dest = Directory(p.join(temp.path, 'dest'))..createSync();

    final progress = <double>[];
    await FileImportService.copyAll(
      [src.path],
      dest.path,
      onProgress: (value, _) => progress.add(value),
    );

    expect(File(p.join(dest.path, 'src', 'a.txt')).readAsStringSync(), 'a');
    expect(
      File(p.join(dest.path, 'src', 'sub', 'b.txt')).readAsStringSync(),
      'b',
    );
    expect(progress, isNotEmpty);
    expect(progress.last, 1.0);
  });

  test('同名文件自动追加 _1 后缀', () async {
    final src = Directory(p.join(temp.path, 'src'))..createSync();
    final source = File(p.join(src.path, 'file.txt'))
      ..writeAsStringSync('content');
    final dest = Directory(p.join(temp.path, 'dest'))..createSync();

    await FileImportService.copyAll([source.path], dest.path);
    await FileImportService.copyAll([source.path], dest.path);

    expect(File(p.join(dest.path, 'file.txt')).existsSync(), isTrue);
    expect(File(p.join(dest.path, 'file_1.txt')).existsSync(), isTrue);
    expect(File(p.join(dest.path, 'file_1.txt')).readAsStringSync(), 'content');
  });
}
