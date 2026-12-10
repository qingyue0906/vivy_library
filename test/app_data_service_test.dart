import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/services/app_data_service.dart';

void main() {
  late Directory root;
  late String base;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('vivy_settings_test_');
    base = '${root.path}${Platform.pathSeparator}vivy_library';
    await AppDataService.debugResetState();
    AppDataService.debugSetBaseDir(base);
  });

  tearDown(() async {
    await AppDataService.debugResetState();
    AppDataService.debugSetBaseDir(null);
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  test('setStrings 一次写入多个 key', () async {
    await AppDataService.setStrings({'x': '1', 'y': '2'});

    final data = await AppDataService.loadSettings();
    expect(data['x'], '1');
    expect(data['y'], '2');
  });

  test('并发更新不会互相覆盖', () async {
    await AppDataService.setString('seed', '1');

    await Future.wait([
      for (var i = 0; i < 64; i++) AppDataService.setString('key_$i', '$i'),
    ]);

    final data = await AppDataService.loadSettings();
    expect(data['seed'], '1');
    expect(data.length, 65);
    for (var i = 0; i < 64; i++) {
      expect(data['key_$i'], '$i', reason: 'key_$i 丢失');
    }
  });

  test('主文件损坏时从 .bak 恢复，并保留损坏文件', () async {
    await AppDataService.setString('theme_mode', 'light');

    final main = File(AppDataService.settingsPath);
    await File(
      '${main.path}.bak',
    ).writeAsString(jsonEncode({'theme_mode': 'light', 'kept': 42}));
    await main.writeAsString('{ this is not json');

    final loaded = await AppDataService.loadSettings();
    expect(loaded['theme_mode'], 'light');
    expect(loaded['kept'], 42);

    // 下一次修改会修复主文件，同时保留损坏副本。
    await AppDataService.setString('theme_mode', 'dark');

    final repaired = await AppDataService.loadSettings();
    expect(repaired['theme_mode'], 'dark');
    expect(repaired['kept'], 42);

    final corrupt = Directory(
      base,
    ).listSync().where((e) => e.path.contains('.corrupt-')).toList();
    expect(corrupt, isNotEmpty);
  });

  test('主文件缺失时从 .bak 恢复', () async {
    final main = File(AppDataService.settingsPath);
    await main.parent.create(recursive: true);
    await File(
      '${main.path}.bak',
    ).writeAsString(jsonEncode({'recovered': true, 'theme_mode': 'dark'}));

    final loaded = await AppDataService.loadSettings();
    expect(loaded['recovered'], true);
    expect(loaded['theme_mode'], 'dark');

    await AppDataService.setString('new_key', '1');
    final data = await AppDataService.loadSettings();
    expect(data['recovered'], true);
    expect(data['new_key'], '1');
  });

  test('rename 被占用时不会截断正式文件', () async {
    await AppDataService.setString('a', '1');

    final main = File(AppDataService.settingsPath);
    final handle = await main.open();

    try {
      await expectLater(
        AppDataService.setString('b', '2'),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      await handle.close();
    }

    final data = await AppDataService.loadSettings();
    expect(data['a'], '1');
    expect(data.containsKey('b'), isFalse);

    final leftovers = Directory(
      base,
    ).listSync().where((e) => e.path.endsWith('.tmp')).toList();
    expect(leftovers, isEmpty);

    // 锁释放后仍可正常保存。
    await AppDataService.setString('c', '3');
    expect((await AppDataService.loadSettings())['c'], '3');
  }, skip: !Platform.isWindows);
}
