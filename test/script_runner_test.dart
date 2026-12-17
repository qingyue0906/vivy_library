import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vivy_library/models/script_requirements.dart';
import 'package:vivy_library/models/script_run.dart';
import 'package:vivy_library/models/script_runtime.dart';
import 'package:vivy_library/services/app_data_service.dart';
import 'package:vivy_library/services/scripts/python_runtime_service.dart';
import 'package:vivy_library/services/scripts/script_runner.dart';
import 'package:vivy_library/services/scripts/script_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late ScriptService service;

  setUp(() async {
    await AppDataService.debugResetState();
    temp = await Directory.systemTemp.createTemp('vivy_script_runner_');
    AppDataService.debugSetBaseDir(p.join(temp.path, 'vivy_library'));
    service = ScriptService();
    await service.init();
  });

  tearDown(() async {
    service.dispose();
    await AppDataService.debugResetState();
    AppDataService.debugSetBaseDir(null);
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  Future<String> installDemoScript(String pythonBody, {String? requirements}) async {
    final src = Directory(p.join(temp.path, 'src'));
    await src.create(recursive: true);
    final id = 'com.example.runner';
    await File(p.join(src.path, 'script.json')).writeAsString(jsonEncode({
      'schemaVersion': 1,
      'id': id,
      'version': '1.0.0',
      'name': {'en': 'Runner Demo'},
      'entry': 'main.py',
      'execution': {'mode': 'result'},
      'menus': [
        {'location': 'toolbar'},
      ],
    }));
    await File(p.join(src.path, 'main.py')).writeAsString(pythonBody);
    if (requirements != null) {
      await File(p.join(src.path, 'requirements.txt')).writeAsString(requirements);
    }
    final plan = await service.prepareImport(src.path);
    await service.commitImport(plan);
    return id;
  }

  test('bootstrap 注入上下文、依赖目录、cwd 与 UTF-8 输出', () async {
    ResolvedPython runtime;
    try {
      runtime = await service.runtimes.resolve();
    } on PythonRuntimeException {
      return; // 本机没有 Python 时跳过真实进程测试
    }
    final id = await installDemoScript(r'''
import json, os, sys
import dep_mod
ctx = json.load(sys.stdin)
print(json.dumps({
    "language": ctx["language"],
    "params": ctx["params"],
    "target": ctx["target"]["paths"],
    "cwd": os.getcwd(),
    "argv": sys.argv,
    "stdin_second_read": sys.stdin.read(),
    "dep": dep_mod.VALUE,
}, ensure_ascii=False))
''');
    final script = service.byId(id)!;
    final depsDir = service.dependencies.overlayDir(id, runtime.abiTag);
    await Directory(depsDir).create(recursive: true);
    await File(p.join(depsDir, 'dep_mod.py')).writeAsString('VALUE = "依赖注入成功"\n');
    final contextJson = jsonEncode({
      'language': 'zh-Hans',
      'params': {'count': 3},
      'target': {'paths': ['D:\\Library\\条目 1']},
      'script': {'id': id},
    });
    final job = await service.runner.start(ScriptExecutionRequest(
      scriptId: id,
      scriptName: 'Runner Demo',
      scriptVersion: '1.0.0',
      runtime: runtimeRefOf(runtime),
      packageDir: script.packageDir,
      entryPath: p.join(script.packageDir, 'main.py'),
      dataDir: service.dependencies.dataDir(id),
      depsDir: depsDir,
      contextJson: contextJson,
      mode: ScriptRunMode.result,
    ));
    final result = await job.done;
    expect(result.exitCode, 0, reason: job.stderr);
    expect(job.status, ScriptRunStatus.success);
    final out = jsonDecode(job.stdout.trim()) as Map<String, dynamic>;
    expect(out['language'], 'zh-Hans');
    expect(out['params'], {'count': 3});
    expect(out['target'], ['D:\\Library\\条目 1']);
    expect(out['cwd'].toString().toLowerCase(), endsWith('com.example.runner'));
    expect(out['stdin_second_read'], '');
    expect(out['dep'], '依赖注入成功');
    expect((out['argv'] as List).length, 1);
    expect(Directory(service.dependencies.dataDir(id)).existsSync(), isTrue);
  });

  test('非零退出码与 stderr 被记录', () async {
    ResolvedPython runtime;
    try {
      runtime = await service.runtimes.resolve();
    } on PythonRuntimeException {
      return;
    }
    final id = await installDemoScript(r'''
import sys
print("hello")
print("boom", file=sys.stderr)
sys.exit(3)
''');
    final script = service.byId(id)!;
    final job = await service.runner.start(ScriptExecutionRequest(
      scriptId: id,
      scriptName: 'Runner Demo',
      scriptVersion: '1.0.0',
      runtime: runtimeRefOf(runtime),
      packageDir: script.packageDir,
      entryPath: p.join(script.packageDir, 'main.py'),
      dataDir: service.dependencies.dataDir(id),
      depsDir: service.dependencies.overlayDir(id, runtime.abiTag),
      contextJson: '{}',
      mode: ScriptRunMode.result,
    ));
    final result = await job.done;
    expect(result.exitCode, 3);
    expect(job.status, ScriptRunStatus.failed);
    expect(job.stdout.trim(), 'hello');
    expect(job.stderr.trim(), 'boom');
  });

  test('取消运行会结束进程', () async {
    ResolvedPython runtime;
    try {
      runtime = await service.runtimes.resolve();
    } on PythonRuntimeException {
      return;
    }
    final id = await installDemoScript(r'''
import time
print("started", flush=True)
time.sleep(30)
''');
    final script = service.byId(id)!;
    final job = await service.runner.start(ScriptExecutionRequest(
      scriptId: id,
      scriptName: 'Runner Demo',
      scriptVersion: '1.0.0',
      runtime: runtimeRefOf(runtime),
      packageDir: script.packageDir,
      entryPath: p.join(script.packageDir, 'main.py'),
      dataDir: service.dependencies.dataDir(id),
      depsDir: service.dependencies.overlayDir(id, runtime.abiTag),
      contextJson: '{}',
      mode: ScriptRunMode.result,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await job.cancel();
    final result = await job.done.timeout(const Duration(seconds: 10));
    expect(result.cancelled, isTrue);
    expect(job.status, ScriptRunStatus.cancelled);
  });

  test('requirements 探针识别已满足、缺失、跳过与不支持格式', () async {
    ResolvedPython runtime;
    try {
      runtime = await service.runtimes.resolve();
    } on PythonRuntimeException {
      return;
    }
    final id = await installDemoScript('''
print("ok")
''', requirements: '''
pip>=1.0
definitely-not-installed-xyz>=1.0
requests>=2; python_version < "3.0"
--index-url https://example.invalid/simple
''');
    final script = service.byId(id)!;
    final report = await service.dependencies.inspect(
      scriptId: id,
      packageDir: script.packageDir,
      runtime: runtime,
    );
    expect(report.error, isNull);
    expect(report.entries.length, 4);
    final byLine = {for (final e in report.entries) e.line: e};
    expect(byLine[2]!.status, isNot(RequirementStatus.satisfied));
    expect(byLine[3]!.status, RequirementStatus.skipped);
    expect(byLine[4]!.status, RequirementStatus.unsupported);
    if (runtime.hasPip) {
      expect(byLine[1]!.status, RequirementStatus.satisfied);
      expect(report.hasMissing, isTrue);
    }
  });
}
