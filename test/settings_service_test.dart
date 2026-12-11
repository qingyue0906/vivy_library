import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/services/app_data_service.dart';
import 'package:vivy_library/services/settings_service.dart';

void main() {
  late Directory root;
  late String base;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('vivy_settings_service_test_');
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

  test('日期分组合并默认开启并可持久化', () async {
    expect(await SettingsService.loadMergeDateGroups(), isTrue);

    await SettingsService.saveMergeDateGroups(false);
    expect(await SettingsService.loadMergeDateGroups(), isFalse);

    await SettingsService.saveMergeDateGroups(true);
    expect(await SettingsService.loadMergeDateGroups(), isTrue);
  });
}
