import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/script_requirements.dart';
import '../../models/script_runtime.dart';
import 'script_paths.dart';

/// 解析 requirements.txt、检查依赖状态、以 --target 方式安装到脚本专属目录。
class ScriptDependencyService {
  static const String requirementsKey = 'requirements.txt';
  static const String _probeMarker = 'VIVY_REQ_PROBE:';

  final ScriptPaths paths;
  final String Function() probePath;
  bool Function(String scriptId)? isScriptBusy;

  ScriptDependencyService({required this.paths, required this.probePath});

  String scriptDataRoot(String scriptId) => paths.scriptDataRoot(scriptId);

  String dataDir(String scriptId) => paths.scriptDataDir(scriptId);

  String overlayDir(String scriptId, String abiTag) =>
      paths.depsDir(scriptId, abiTag);

  String requirementsPath(String packageDir) =>
      p.join(packageDir, requirementsKey);

  Future<bool> hasRequirementsFile(String packageDir) =>
      File(requirementsPath(packageDir)).exists();

  /// 读取原始依赖行（探针无法使用时供界面提示）。
  Future<List<String>> readRawRequirements(String packageDir) async {
    try {
      final file = File(requirementsPath(packageDir));
      if (!await file.exists()) return const [];
      final text = await file.readAsString(encoding: utf8);
      return text
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<RequirementReport> inspect({
    required String scriptId,
    required String packageDir,
    required ResolvedPython runtime,
  }) async {
    final reqFile = File(requirementsPath(packageDir));
    if (!await reqFile.exists()) {
      return const RequirementReport(entries: []);
    }
    final overlay = overlayDir(scriptId, runtime.abiTag);
    await Directory(p.dirname(overlay)).create(recursive: true);

    ProcessResult result;
    try {
      result = await Process.run(
        runtime.executable,
        [
          ...runtime.prefixArgs,
          probePath(),
          '--requirements',
          reqFile.path,
          '--overlay',
          overlay,
        ],
        workingDirectory: packageDir,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        runInShell: false,
        environment: {
          ...Platform.environment,
          'PYTHONUTF8': '1',
          'PYTHONIOENCODING': 'utf-8',
          'PYTHONDONTWRITEBYTECODE': '1',
        },
      ).timeout(const Duration(seconds: 45));
    } catch (e) {
      return RequirementReport(
        parsed: false,
        error: runtime.hasPip ? '$e' : '当前 Python 没有 pip，无法检查依赖',
      );
    }

    String? payload;
    for (final line in const LineSplitter().convert('${result.stdout}')) {
      if (line.startsWith(_probeMarker)) {
        payload = line.substring(_probeMarker.length).trim();
        break;
      }
    }
    if (payload == null) {
      final err = '${result.stderr}'.trim();
      return RequirementReport(
        parsed: false,
        error: err.isEmpty ? '依赖检查没有输出（exit ${result.exitCode}）' : err,
      );
    }
    try {
      final map = jsonDecode(payload) as Map<String, dynamic>;
      if (map['error'] != null) {
        final error = '${map['error']}';
        return RequirementReport(parsed: false, error: error);
      }
      final rawEntries = (map['entries'] as List?) ?? const [];
      final entries = <RequirementEntry>[];
      for (final raw in rawEntries.whereType<Map>()) {
        final m = Map<String, dynamic>.from(raw);
        entries.add(
          RequirementEntry(
            line: (m['line'] as num?)?.toInt() ?? 0,
            raw: m['raw'] as String? ?? '',
            spec: m['spec'] as String?,
            name: m['name'] as String?,
            specifier: m['specifier'] as String?,
            status: RequirementEntry.parseStatus(m['status']),
            installedVersion: m['installedVersion'] as String?,
            reason: m['reason'] as String?,
          ),
        );
      }
      return RequirementReport(entries: entries, parsed: true);
    } catch (e) {
      return RequirementReport(parsed: false, error: '依赖检查结果无法解析：$e');
    }
  }

  Future<DependencyInstallResult> install({
    required String scriptId,
    required String packageDir,
    required ResolvedPython runtime,
    required List<RequirementEntry> entries,
  }) async {
    if (isScriptBusy?.call(scriptId) == true) {
      throw const ScriptDependencyException('scriptBusy', '');
    }
    if (!runtime.hasPip) {
      throw const ScriptDependencyException('pipMissing', '');
    }
    final specs = <String>[];
    for (final e in entries) {
      if (!e.installable || e.spec == null) continue;
      if (!specs.contains(e.spec)) specs.add(e.spec!);
    }
    if (specs.isEmpty) {
      return DependencyInstallResult(
        scriptId: scriptId,
        abiTag: runtime.abiTag,
        success: true,
        exitCode: 0,
        output: '没有需要安装的依赖',
      );
    }
    final overlay = overlayDir(scriptId, runtime.abiTag);
    await Directory(overlay).create(recursive: true);

    try {
      final result = await Process.run(
        runtime.executable,
        [
          ...runtime.prefixArgs,
          '-m',
          'pip',
          'install',
          '--disable-pip-version-check',
          '--no-input',
          '--upgrade',
          '--target',
          overlay,
          ...specs,
        ],
        workingDirectory: packageDir,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        runInShell: false,
        environment: {
          ...Platform.environment,
          'PYTHONUTF8': '1',
          'PYTHONIOENCODING': 'utf-8',
          'PYTHONDONTWRITEBYTECODE': '1',
        },
      ).timeout(const Duration(minutes: 20));
      var output = '${result.stdout}${result.stderr}'.trim();
      if (output.length > 120000) {
        output = output.substring(output.length - 120000);
      }
      return DependencyInstallResult(
        scriptId: scriptId,
        abiTag: runtime.abiTag,
        success: result.exitCode == 0,
        exitCode: result.exitCode,
        output: output,
        error: result.exitCode == 0 ? null : 'pip exited with ${result.exitCode}',
      );
    } on TimeoutException {
      return DependencyInstallResult(
        scriptId: scriptId,
        abiTag: runtime.abiTag,
        success: false,
        error: 'pip 安装超时',
      );
    } catch (e) {
      return DependencyInstallResult(
        scriptId: scriptId,
        abiTag: runtime.abiTag,
        success: false,
        error: '$e',
      );
    }
  }

  Future<void> deleteAllForScript(String scriptId) async {
    final dir = Directory(scriptDataRoot(scriptId));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> deleteOverlay(String scriptId, String abiTag) async {
    final dir = Directory(overlayDir(scriptId, abiTag));
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
