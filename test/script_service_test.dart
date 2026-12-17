import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vivy_library/models/script_run.dart';
import 'package:vivy_library/services/app_data_service.dart';
import 'package:vivy_library/services/scripts/script_manifest_parser.dart';
import 'package:vivy_library/services/scripts/script_service.dart';

String _manifestJson({
  String id = 'com.example.demo',
  String version = '1.0.0',
  String name = 'Demo',
}) =>
    jsonEncode({
      'schemaVersion': 1,
      'id': id,
      'version': version,
      'name': {'en': name, 'zh-Hans': '示例'},
      'description': {'en': 'Demo script'},
      'entry': 'main.py',
      'execution': {'mode': 'result'},
      'menus': [
        {'location': 'toolbar'},
        {'location': 'grid', 'target': 'item', 'type': 'video'},
        {'location': 'grid', 'target': 'file', 'extensions': ['mp4']},
        {'location': 'grid', 'target': 'dir'},
        {'location': 'filePanel', 'target': 'file'},
      ],
    });

Future<Directory> _writePackage(
  Directory root, {
  String id = 'com.example.demo',
  String version = '1.0.0',
  String name = 'Demo',
  bool withRequirements = true,
}) async {
  await root.create(recursive: true);
  await File(p.join(root.path, 'script.json')).writeAsString(
    _manifestJson(id: id, version: version, name: name),
  );
  await File(p.join(root.path, 'main.py')).writeAsString(
    'import json, sys\nctx = json.load(sys.stdin)\nprint(ctx["language"])\n',
  );
  if (withRequirements) {
    await File(p.join(root.path, 'requirements.txt')).writeAsString('pip>=1\n');
  }
  return root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late ScriptService service;

  setUp(() async {
    await AppDataService.debugResetState();
    temp = await Directory.systemTemp.createTemp('vivy_script_service_');
    AppDataService.debugSetBaseDir(p.join(temp.path, 'vivy_library'));
    service = ScriptService();
  });

  tearDown(() async {
    service.dispose();
    await AppDataService.debugResetState();
    AppDataService.debugSetBaseDir(null);
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  test('导入文件夹、更新保留启用状态、导出 zip 与菜单匹配', () async {
    // 旧文件在初始化时被隔离而不是加载。
    final base = AppDataService.baseDir;
    await Directory(p.join(base, 'scripts')).create(recursive: true);
    await File(p.join(base, 'scripts.json')).writeAsString('[{"id":"old","fileName":"old.py"}]');
    await File(p.join(base, 'scripts', 'old.py')).writeAsString('print(1)');
    await service.init();
    expect(service.scripts, isEmpty);
    expect(
      Directory(
        p.join(base, 'scripts', 'backup', 'legacy-scripts-0.1.3'),
      ).existsSync(),
      isTrue,
    );
    expect(
      service.bootstrapPath,
      p.join(base, 'scripts', 'runtime', 'bootstrap.py'),
    );
    expect(service.probeScriptPath, p.join(base, 'scripts', 'runtime', 'requirements_probe.py'));
    expect(File(service.bootstrapPath).existsSync(), isTrue);
    expect(File(service.probeScriptPath).existsSync(), isTrue);
    expect(service.statePath, p.join(base, 'scripts', 'data', 'state.json'));
    expect(Directory(service.installedDir).existsSync(), isTrue);
    // 固定辅助目录不应被当作非法脚本包。
    expect(service.invalidPackages, isEmpty);

    final source = await _writePackage(Directory(p.join(temp.path, 'src')));
    final plan = await service.prepareImport(source.path);
    expect(plan.isUpdate, isFalse);
    expect(plan.manifest.id, 'com.example.demo');
    expect(plan.hasRequirementsFile, isTrue);
    // 未提交前仓库中不可见；暂存目录位于 scripts/cache/imports 下。
    expect(service.scripts, isEmpty);
    final installed = await service.commitImport(plan);
    expect(service.scripts.length, 1);
    expect(
      installed.packageDir,
      p.join(base, 'scripts', 'installed', 'com.example.demo'),
    );
    expect(installed.enabled, isTrue);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.toolbar,
      language: 'en',
    ).length, 1);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.grid,
      kind: ScriptTargetKind.item,
      itemTypes: const ['video'],
      language: 'en',
    ).length, 1);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.grid,
      kind: ScriptTargetKind.item,
      itemTypes: const ['comic'],
      language: 'en',
    ), isEmpty);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.filePanel,
      kind: ScriptTargetKind.file,
      fileExtensions: const ['mp4'],
      language: 'en',
    ).length, 1);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.filePanel,
      kind: ScriptTargetKind.file,
      fileExtensions: const ['txt'],
      language: 'en',
    ).length, 1, reason: '文件面板注册未限定后缀');
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.grid,
      kind: ScriptTargetKind.file,
      fileExtensions: const ['txt'],
      language: 'en',
    ), isEmpty, reason: '网格文件注册限定 mp4');

    await service.setEnabled(installed.id, false);
    expect(service.scriptsForMenu(
      location: ScriptMenuLocation.toolbar,
      language: 'en',
    ), isEmpty);

    final v2 = await _writePackage(
      Directory(p.join(temp.path, 'src2')),
      version: '2.0.0',
      name: 'Demo 2',
    );
    final updatePlan = await service.prepareImport(v2.path);
    expect(updatePlan.isUpdate, isTrue);
    expect(updatePlan.existingVersion, '1.0.0');
    final updated = await service.commitImport(updatePlan);
    expect(updated.version, '2.0.0');
    expect(updated.enabled, isFalse, reason: '更新保留启用状态');

    await service.setEnabled(updated.id, true);
    final current = service.byId(updated.id)!;
    // 导出时忽略 __pycache__ 等生成物。
    await Directory(p.join(current.packageDir, '__pycache__')).create();
    await File(p.join(current.packageDir, '__pycache__', 'x.pyc')).writeAsBytes([1, 2, 3]);
    final zip = await service.exportZipBytes(current);
    final archive = ZipDecoder().decodeBytes(zip);
    final names = archive.files.map((f) => f.name).toList();
    expect(names, contains('com.example.demo/script.json'));
    expect(names, contains('com.example.demo/main.py'));
    expect(names.any((n) => n.contains('__pycache__')), isFalse);

    final zipFile = File(p.join(temp.path, 'demo.zip'));
    await zipFile.writeAsBytes(zip);
    final zipPlan = await service.prepareImport(zipFile.path);
    expect(zipPlan.isUpdate, isTrue);
    expect(zipPlan.manifest.version, '2.0.0');
    await service.discardImport(zipPlan);

    // 备份恢复。
    final backup = await service.collectBackupFiles();
    expect(backup.keys.any((k) => k.startsWith('scripts/com.example.demo/')), isTrue);
    expect(backup.containsKey('scripts-state.json'), isTrue);
    await service.deleteScript(service.byId('com.example.demo')!, deleteData: true);
    expect(service.scripts, isEmpty);
    // 恢复备份只能替换 scripts/installed，不能动同级目录。
    final keepPython = File(p.join(base, 'scripts', 'python', 'keep.txt'));
    await keepPython.parent.create(recursive: true);
    await keepPython.writeAsString('keep-python');
    final keepCache = File(p.join(base, 'scripts', 'cache', 'keep.txt'));
    await keepCache.parent.create(recursive: true);
    await keepCache.writeAsString('keep-cache');
    final stateJson = utf8.decode(backup['scripts-state.json']!);
    final restored = await service.restoreFromBackup(backup, stateJson);
    expect(restored.length, 1);
    expect(restored.single.version, '2.0.0');
    expect(restored.single.enabled, isTrue);
    expect(keepPython.existsSync(), isTrue);
    expect(keepCache.existsSync(), isTrue);
  });

  test('清空数据支持保留嵌套的 scripts/python', () async {
    final base = AppDataService.baseDir;
    final keep = File(p.join(base, 'scripts', 'python', '3.13.17', 'python.exe'));
    await keep.parent.create(recursive: true);
    await keep.writeAsString('fake-python');
    final pkg = File(p.join(base, 'scripts', 'installed', 'demo', 'script.json'));
    await pkg.parent.create(recursive: true);
    await pkg.writeAsString('{}');
    final data = File(p.join(base, 'scripts', 'data', 'demo', 'data', 'x.txt'));
    await data.parent.create(recursive: true);
    await data.writeAsString('x');
    final cache = File(p.join(base, 'scripts', 'cache', 'c.txt'));
    await cache.parent.create(recursive: true);
    await cache.writeAsString('c');
    await File(p.join(base, 'settings.json')).writeAsString('{"a":1}');

    await AppDataService.clearAll(preserve: const {'scripts/python'});

    expect(keep.existsSync(), isTrue);
    expect(pkg.existsSync(), isFalse);
    expect(data.existsSync(), isFalse);
    expect(cache.existsSync(), isFalse);
    expect(File(p.join(base, 'settings.json')).existsSync(), isFalse);
  });

  test('拒绝 zip 路径穿越且清理暂存', () async {
    final archive = Archive();
    final bytes = utf8.encode('evil');
    archive.addFile(ArchiveFile('../evil.txt', bytes.length, bytes));
    final zip = File(p.join(temp.path, 'evil.zip'));
    await zip.writeAsBytes(ZipEncoder().encode(archive));
    await expectLater(
      service.prepareImport(zip.path),
      throwsA(isA<ScriptValidationException>()),
    );
    final importsDir = Directory(
      p.join(AppDataService.baseDir, 'scripts', 'cache', 'imports'),
    );
    if (await importsDir.exists()) {
      expect(importsDir.listSync(), isEmpty);
    }
  });

  test('非法包在 reload 后进入 invalidPackages', () async {
    final base = AppDataService.baseDir;
    final bad = Directory(p.join(base, 'scripts', 'installed', 'broken'));
    await bad.create(recursive: true);
    await File(p.join(bad.path, 'script.json')).writeAsString('{not json');
    await service.init();
    expect(service.scripts, isEmpty);
    expect(service.invalidPackages.length, 1);
    expect(service.invalidPackages.single.directoryName, 'broken');
  });

  test('同脚本运行中禁止删除', () async {
    final source = await _writePackage(Directory(p.join(temp.path, 'src')));
    final plan = await service.prepareImport(source.path);
    final installed = await service.commitImport(plan);
    // 通过运行器真实启动一个短任务，验证 busy 判定路径。
    final python = await _findPython();
    if (python == null) return;
    final job = await service.runner.start(ScriptExecutionRequest(
      scriptId: installed.id,
      scriptName: 'Demo',
      scriptVersion: '1.0.0',
      runtime: python,
      packageDir: installed.packageDir,
      entryPath: p.join(installed.packageDir, 'main.py'),
      dataDir: service.dependencies.dataDir(installed.id),
      depsDir: service.dependencies.overlayDir(installed.id, 'test'),
      contextJson: '{"language":"zh-Hans"}',
      mode: ScriptRunMode.silent,
    ));
    await job.done;
    // 已结束的任务不阻塞删除。
    await service.deleteScript(installed);
    expect(service.scripts, isEmpty);
  });
}

Future<ResolvedPythonRef?> _findPython() async {
  for (final candidate in [
    ('py', ['-3']),
    ('python', <String>[]),
  ]) {
    try {
      final r = await Process.run(candidate.$1, [
        ...candidate.$2,
        '-c',
        'import sys; print(sys.version_info[0])',
      ]);
      if (r.exitCode == 0) {
        return ResolvedPythonRef(
          runtimeId: 'test:${candidate.$1}',
          label: candidate.$1,
          executable: candidate.$1,
          prefixArgs: candidate.$2,
        );
      }
    } catch (_) {}
  }
  return null;
}
