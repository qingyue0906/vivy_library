import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../models/script_installed.dart';
import '../../models/script_manifest.dart';
import '../../models/script_menu_item.dart';
import '../app_data_service.dart';
import 'python_runtime_service.dart';
import 'script_dependency_service.dart';
import 'script_manifest_parser.dart';
import 'script_paths.dart';
import 'script_runner.dart';

export '../../models/script_installed.dart';
export '../../models/script_manifest.dart';
export '../../models/script_menu_item.dart';

/// 脚本仓库：扫描已安装包、导入导出、启用状态、菜单匹配。
class ScriptService extends ChangeNotifier {
  /// 数据备份归档里的逻辑键，与磁盘上的 scripts/data/state.json 解耦。
  static const String backupStateKey = 'scripts-state.json';
  static const int _maxPackageBytes = 200 * 1024 * 1024;
  static const int _maxPackageFiles = 5000;

  final Uuid _uuid = const Uuid();
  final ScriptPaths paths;
  final PythonRuntimeService runtimes;
  late final ScriptDependencyService dependencies;
  late final ScriptRunner runner;

  List<InstalledScript> _scripts = const [];
  List<InvalidScriptPackage> _invalid = const [];
  Set<String> _disabled = {};
  bool _initialized = false;
  bool _disposed = false;

  ScriptService({
    PythonRuntimeService? runtimes,
    this.paths = const ScriptPaths(),
  }) : runtimes = runtimes ?? PythonRuntimeService(paths: paths) {
    dependencies = ScriptDependencyService(
      paths: paths,
      probePath: () => probeScriptPath,
    );
    runner = ScriptRunner(paths: paths, bootstrapPath: () => bootstrapPath);
    this.runtimes.isManagedRuntimeBusy = runner.isManagedVersionBusy;
    dependencies.isScriptBusy = runner.isScriptBusy;
  }

  String get baseDir => paths.baseDir;
  String get scriptsRoot => paths.scriptsRoot;
  String get installedDir => paths.installedDir;
  String get dataRoot => paths.dataRoot;
  String get statePath => paths.statePath;
  String get runtimeDir => paths.runtimeDir;
  String get bootstrapPath => paths.bootstrapPath;
  String get probeScriptPath => paths.probeScriptPath;

  List<InstalledScript> get scripts => List.unmodifiable(_scripts);
  List<InvalidScriptPackage> get invalidPackages => List.unmodifiable(_invalid);
  bool get initialized => _initialized;

  InstalledScript? byId(String id) {
    for (final s in _scripts) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    runtimes.dispose();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _ensureLayoutDirs() async {
    await Directory(installedDir).create(recursive: true);
    await Directory(dataRoot).create(recursive: true);
    await Directory(runtimeDir).create(recursive: true);
    await Directory(paths.backupDir).create(recursive: true);
    await Directory(paths.cacheDir).create(recursive: true);
  }

  Future<void> init() async {
    await _ensureLayoutDirs();
    await _materializeRuntimeFiles();
    await _quarantineLegacy();
    await _loadState();
    await runtimes.init();
    await runner.cleanupTempFiles();
    await reload();
    _initialized = true;
    _notify();
  }

  Future<String> _loadAssetText(String name) async {
    final assetKey = 'assets/scripts/$name';
    try {
      return await rootBundle.loadString(assetKey);
    } catch (_) {
      final fallback = File(
        p.join(Directory.current.path, 'assets', 'scripts', name),
      );
      if (await fallback.exists()) {
        return fallback.readAsString(encoding: utf8);
      }
      rethrow;
    }
  }

  /// 重新创建固定目录（清空数据后调用）。
  Future<void> ensureLayoutDirs() => _ensureLayoutDirs();

  /// 重新写出 bootstrap 与依赖探针（清空数据后调用）。
  Future<void> ensureRuntimeFiles() => _materializeRuntimeFiles();

  Future<void> _materializeRuntimeFiles() async {
    await Directory(runtimeDir).create(recursive: true);
    for (final (name, path) in [
      ('bootstrap.py', bootstrapPath),
      ('requirements_probe.py', probeScriptPath),
    ]) {
      final text = await _loadAssetText(name);
      final file = File(path);
      try {
        if (await file.exists() &&
            await file.readAsString(encoding: utf8) == text) {
          continue;
        }
      } catch (_) {}
      await file.writeAsString(text, encoding: utf8, flush: true);
    }
  }

  /// 旧版平铺在 scripts 根目录的 *.py 与 scripts.json 不加载，移入
  /// scripts/backup/。只处理顶层 .py 文件，不触碰其他旧目录或旧脚本包。
  Future<void> _quarantineLegacy() async {
    final legacyFiles = <File>[];
    final meta = File(AppDataService.scriptsMetaPath);
    if (await meta.exists()) legacyFiles.add(meta);
    final dir = Directory(scriptsRoot);
    if (await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is File && e.path.toLowerCase().endsWith('.py')) {
          legacyFiles.add(e);
        }
      }
    }
    if (legacyFiles.isEmpty) return;
    var backupDir = Directory(p.join(paths.backupDir, 'legacy-scripts-0.1.3'));
    var suffix = 1;
    while (await backupDir.exists()) {
      backupDir = Directory(
        p.join(paths.backupDir, 'legacy-scripts-0.1.3-${suffix++}'),
      );
    }
    await backupDir.create(recursive: true);
    for (final f in legacyFiles) {
      try {
        final name = p.basename(f.path);
        await f.rename(p.join(backupDir.path, name));
      } catch (_) {
        try {
          await f.copy(p.join(backupDir.path, p.basename(f.path)));
          await f.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _loadState() async {
    _disabled = <String>{};
    try {
      final file = File(statePath);
      if (!await file.exists()) return;
      final map = jsonDecode(await file.readAsString(encoding: utf8)) as Map;
      final list = map['disabled'];
      if (list is List) {
        _disabled = list.whereType<String>().toSet();
      }
    } catch (_) {
      _disabled = <String>{};
    }
  }

  Future<void> _persistState() async {
    final list = _disabled.toList()..sort();
    await Directory(dataRoot).create(recursive: true);
    await AppDataService.writeText(
      statePath,
      jsonEncode({'schemaVersion': 1, 'disabled': list}),
    );
  }

  Future<void> reload() async {
    final scripts = <InstalledScript>[];
    final invalid = <InvalidScriptPackage>[];
    final dir = Directory(installedDir);
    if (await dir.exists()) {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final dirName = p.basename(entity.path);
        if (dirName.startsWith('.')) continue;
        try {
          final manifest = ScriptManifestParser.parsePackage(entity.path);
          if (manifest.id != dirName) {
            throw ScriptValidationException(
              '目录名 "$dirName" 与 script.json 的 id "${manifest.id}" 不一致',
            );
          }
          scripts.add(
            InstalledScript(
              manifest: manifest,
              packageDir: entity.path,
              enabled: !_disabled.contains(manifest.id),
            ),
          );
        } catch (e) {
          invalid.add(
            InvalidScriptPackage(
              directoryName: dirName,
              path: entity.path,
              error: '$e',
            ),
          );
        }
      }
    }
    scripts.sort((a, b) => a.id.compareTo(b.id));
    invalid.sort((a, b) => a.directoryName.compareTo(b.directoryName));

    final presentIds = scripts.map((s) => s.id).toSet();
    final before = _disabled.length;
    _disabled.removeWhere((id) => !presentIds.contains(id));
    if (_disabled.length != before) {
      try {
        await _persistState();
      } catch (_) {}
    }

    _scripts = List.unmodifiable(scripts);
    _invalid = List.unmodifiable(invalid);
    _notify();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final idx = _scripts.indexWhere((s) => s.id == id);
    if (idx == -1) return;
    if (enabled) {
      _disabled.remove(id);
    } else {
      _disabled.add(id);
    }
    final updated = List<InstalledScript>.from(_scripts);
    updated[idx] = updated[idx].copyWith(enabled: enabled);
    _scripts = List.unmodifiable(updated);
    await _persistState();
    _notify();
  }

  // ======== 导入 / 导出 ========

  Future<ScriptImportPlan> prepareImport(String sourcePath) async {
    final type = FileSystemEntity.typeSync(sourcePath, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      throw const ScriptValidationException('导入源不存在');
    }
    final stagingRoot = Directory(
      p.join(paths.importsDir, 'staging-${_uuid.v4()}'),
    );
    final rawDir = Directory(p.join(stagingRoot.path, 'raw'));
    try {
      await rawDir.create(recursive: true);
      if (type == FileSystemEntityType.directory) {
        await _copyDirectorySafe(Directory(sourcePath), rawDir.path);
      } else if (type == FileSystemEntityType.file) {
        if (!sourcePath.toLowerCase().endsWith('.zip')) {
          throw const ScriptValidationException('只支持导入 zip 文件或脚本文件夹');
        }
        await _extractZipSafe(File(sourcePath), rawDir.path);
      } else {
        throw const ScriptValidationException('不支持的导入源类型');
      }

      String packageRoot = rawDir.path;
      if (!await File(
        p.join(packageRoot, ScriptManifestParser.manifestFileName),
      ).exists()) {
        final dirs = <Directory>[];
        await for (final e in rawDir.list(followLinks: false)) {
          if (e is Directory) {
            final name = p.basename(e.path);
            if (name == '__MACOSX') continue;
            dirs.add(e);
          }
        }
        if (dirs.length == 1 &&
            await File(
              p.join(dirs.single.path, ScriptManifestParser.manifestFileName),
            ).exists()) {
          packageRoot = dirs.single.path;
        }
      }

      final manifest = ScriptManifestParser.parsePackage(packageRoot);
      final target = Directory(p.join(installedDir, manifest.id));
      String? existingVersion;
      if (await target.exists()) {
        try {
          existingVersion = ScriptManifestParser.parsePackage(
            target.path,
          ).version;
        } catch (_) {}
      }
      return ScriptImportPlan(
        stagingRoot: stagingRoot.path,
        packageRoot: packageRoot,
        manifest: manifest,
        isUpdate: await target.exists(),
        existingVersion: existingVersion,
      );
    } catch (e) {
      await discardImportStaging(stagingRoot.path);
      rethrow;
    }
  }

  Future<void> discardImport(ScriptImportPlan plan) =>
      discardImportStaging(plan.stagingRoot);

  Future<void> discardImportStaging(String stagingRoot) async {
    try {
      final dir = Directory(stagingRoot);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  Future<InstalledScript> commitImport(ScriptImportPlan plan) async {
    final id = plan.manifest.id;
    if (runner.isScriptBusy(id)) {
      throw ScriptBusyException(id);
    }
    await Directory(installedDir).create(recursive: true);
    await Directory(paths.importsDir).create(recursive: true);
    final target = Directory(p.join(installedDir, id));
    final packageRoot = Directory(plan.packageRoot);
    Directory? backup;
    if (await target.exists()) {
      backup = Directory(p.join(paths.importsDir, 'old-$id-${_uuid.v4()}'));
      await target.rename(backup.path);
    }
    try {
      await packageRoot.rename(target.path);
    } catch (e) {
      if (backup != null && await backup.exists() && !await target.exists()) {
        try {
          await backup.rename(target.path);
        } catch (_) {}
      }
      rethrow;
    }
    if (backup != null) {
      try {
        await backup.delete(recursive: true);
      } catch (_) {}
    }
    await discardImportStaging(plan.stagingRoot);
    await reload();
    return byId(id)!;
  }

  Future<void> deleteScript(
    InstalledScript script, {
    bool deleteData = false,
  }) async {
    if (runner.isScriptBusy(script.id)) {
      throw ScriptBusyException(script.id);
    }
    final dir = Directory(script.packageDir);
    if (await dir.exists()) await dir.delete(recursive: true);
    if (deleteData) {
      await dependencies.deleteAllForScript(script.id);
    }
    _disabled.remove(script.id);
    await _persistState();
    await reload();
  }

  Future<Uint8List> exportZipBytes(InstalledScript script) async {
    final archive = Archive();
    final prefix = script.id;
    final root = script.packageDir;
    final files = await _collectPackageFiles(root);
    for (final file in files) {
      final rel = p.relative(file.path, from: root).replaceAll('\\', '/');
      final bytes = await file.readAsBytes();
      archive.addFile(ArchiveFile('$prefix/$rel', bytes.length, bytes));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  Future<void> exportScript(InstalledScript script, String destPath) async {
    final bytes = await exportZipBytes(script);
    final file = File(destPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  List<File> _collectPackageFilesAsyncSync(Directory dir) {
    final result = <File>[];
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is File && !_isJunkPath(p.relative(e.path, from: dir.path))) {
        result.add(e);
      }
    }
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  Future<List<File>> _collectPackageFiles(String root) async {
    return _collectPackageFilesAsyncSync(Directory(root));
  }

  static bool _isJunkPath(String rel) {
    final parts = rel.replaceAll('\\', '/').split('/');
    if (parts.any(
      (seg) =>
          seg == '__pycache__' ||
          seg == '.git' ||
          seg == '.venv' ||
          seg == 'venv' ||
          seg == '.DS_Store' ||
          seg == '.idea' ||
          seg == '.vscode',
    )) {
      return true;
    }
    final lower = rel.toLowerCase();
    return lower.endsWith('.pyc') || lower.endsWith('.pyo');
  }

  Future<void> _copyDirectorySafe(Directory source, String dest) async {
    final root = p.normalize(p.absolute(dest));
    var fileCount = 0;
    var totalBytes = 0;

    Future<void> copyDir(Directory dir, String targetDir) async {
      await Directory(targetDir).create(recursive: true);
      await for (final e in dir.list(followLinks: false)) {
        final name = p.basename(e.path);
        if (_isJunkPath(name)) continue;
        if (e is Link) continue; // 不解引用符号链接，避免越出包目录
        final target = p.join(targetDir, name);
        if (!p.isWithin(root, p.normalize(p.absolute(target))) &&
            p.normalize(p.absolute(target)) != root) {
          throw const ScriptValidationException('导入目录包含非法路径');
        }
        if (e is Directory) {
          await copyDir(e, target);
        } else if (e is File) {
          final len = await e.length();
          fileCount++;
          totalBytes += len;
          if (fileCount > _maxPackageFiles || totalBytes > _maxPackageBytes) {
            throw const ScriptValidationException('脚本包过大（文件数或总大小超过限制）');
          }
          await e.copy(target);
        }
      }
    }

    await copyDir(source, dest);
  }

  Future<void> _extractZipSafe(File zipFile, String destDir) async {
    if (await zipFile.length() > _maxPackageBytes * 2) {
      throw const ScriptValidationException('zip 文件过大');
    }
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final root = p.normalize(p.absolute(destDir));
    var fileCount = 0;
    var totalBytes = 0;
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final rawName = entry.name.replaceAll('\\', '/');
      if (rawName.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(rawName)) {
        throw ScriptValidationException('zip 包含绝对路径：${entry.name}');
      }
      final normalized = p.posix.normalize(rawName);
      if (normalized == '..' ||
          normalized.startsWith('../') ||
          normalized.contains('/../') ||
          normalized == '.') {
        throw ScriptValidationException('zip 包含非法路径：${entry.name}');
      }
      if (_isJunkPath(normalized)) continue;
      final segments = normalized.split('/');
      if (segments.any(_isWindowsReservedSegment)) {
        throw ScriptValidationException('zip 包含非法文件名：${entry.name}');
      }
      final target = p.normalize(p.join(root, normalized));
      if (!p.isWithin(root, target)) {
        throw ScriptValidationException('zip 路径越界：${entry.name}');
      }
      final content = entry.content;
      fileCount++;
      totalBytes += content.length;
      if (fileCount > _maxPackageFiles || totalBytes > _maxPackageBytes) {
        throw const ScriptValidationException('脚本包过大（文件数或总大小超过限制）');
      }
      final out = File(target);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(content, flush: false);
    }
    if (fileCount == 0) {
      throw const ScriptValidationException('zip 为空');
    }
  }

  static bool _isWindowsReservedSegment(String segment) {
    final base = segment.split('.').first.toLowerCase();
    return const {
      'con',
      'prn',
      'aux',
      'nul',
      'com1',
      'com2',
      'com3',
      'com4',
      'com5',
      'com6',
      'com7',
      'com8',
      'com9',
      'lpt1',
      'lpt2',
      'lpt3',
      'lpt4',
      'lpt5',
      'lpt6',
      'lpt7',
      'lpt8',
      'lpt9',
    }.contains(base);
  }

  // ======== 数据备份 ========

  Future<Map<String, Uint8List>> collectBackupFiles() async {
    final result = <String, Uint8List>{};
    for (final script in _scripts) {
      final files = await _collectPackageFiles(script.packageDir);
      for (final file in files) {
        final rel = p
            .relative(file.path, from: script.packageDir)
            .replaceAll('\\', '/');
        result['scripts/${script.id}/$rel'] = await file.readAsBytes();
      }
    }
    try {
      final state = File(statePath);
      if (await state.exists()) {
        result[backupStateKey] = await state.readAsBytes();
      }
    } catch (_) {}
    return result;
  }

  /// 在替换现有脚本之前，先在临时目录验证备份中的脚本包是否完整。
  Future<void> validateBackupFiles(Map<String, Uint8List> files) async {
    final tempRoot = Directory(p.join(paths.validateDir, _uuid.v4()));
    await tempRoot.create(recursive: true);
    try {
      var count = 0;
      for (final e in files.entries) {
        final key = e.key.replaceAll('\\', '/');
        if (!key.startsWith('scripts/')) continue;
        final rel = key.substring('scripts/'.length);
        if (rel.isEmpty ||
            rel.startsWith('/') ||
            rel.contains('..') ||
            RegExp(r'^[A-Za-z]:').hasMatch(rel)) {
          throw ScriptValidationException('备份包含非法脚本路径：${e.key}');
        }
        final target = File(p.joinAll([tempRoot.path, ...rel.split('/')]));
        if (!p.isWithin(tempRoot.path, p.normalize(p.absolute(target.path)))) {
          throw ScriptValidationException('备份路径越界：${e.key}');
        }
        await target.parent.create(recursive: true);
        await target.writeAsBytes(e.value, flush: false);
      }
      await for (final e in tempRoot.list(followLinks: false)) {
        if (e is! Directory) continue;
        final manifest = ScriptManifestParser.parsePackage(e.path);
        if (manifest.id != p.basename(e.path)) {
          throw ScriptValidationException(
            '备份中脚本目录名与 id 不一致：${p.basename(e.path)}',
          );
        }
        count++;
      }
      if (count == 0) {
        throw const ScriptValidationException('备份中没有可识别的脚本包');
      }
    } finally {
      try {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 从数据备份中恢复脚本；files 的 key 为归档内相对路径。
  Future<List<InstalledScript>> restoreFromBackup(
    Map<String, Uint8List> files,
    String? stateJson,
  ) async {
    final scriptEntries = <String, Uint8List>{};
    for (final e in files.entries) {
      final key = e.key.replaceAll('\\', '/');
      if (!key.startsWith('scripts/')) continue;
      final rel = key.substring('scripts/'.length);
      if (rel.isEmpty ||
          rel.startsWith('/') ||
          rel.contains('..') ||
          RegExp(r'^[A-Za-z]:').hasMatch(rel)) {
        throw ScriptValidationException('备份包含非法脚本路径：${e.key}');
      }
      scriptEntries[rel] = e.value;
    }
    if (scriptEntries.isEmpty) return const [];
    if (runner.hasActiveJobs) {
      throw ScriptBusyException('backup-restore');
    }

    final tempRoot = Directory(
      p.join(paths.restoreDir, 'restore-${_uuid.v4()}'),
    );
    await tempRoot.create(recursive: true);
    Directory? oldInstalled;
    try {
      final staged = <Directory>[];
      for (final entry in scriptEntries.entries) {
        final parts = entry.key.split('/');
        if (parts.length < 2) continue;
        final dirName = parts.first;
        if (dirName.startsWith('.')) {
          throw ScriptValidationException('备份包含非法脚本目录：$dirName');
        }
        final target = File(p.joinAll([tempRoot.path, ...parts]));
        if (!p.isWithin(tempRoot.path, p.normalize(p.absolute(target.path)))) {
          throw ScriptValidationException('备份路径越界：${entry.key}');
        }
        await target.parent.create(recursive: true);
        await target.writeAsBytes(entry.value, flush: false);
      }
      await for (final e in tempRoot.list(followLinks: false)) {
        if (e is! Directory) continue;
        final manifest = ScriptManifestParser.parsePackage(e.path);
        if (manifest.id != p.basename(e.path)) {
          throw ScriptValidationException(
            '备份中脚本目录名与 id 不一致：${p.basename(e.path)}',
          );
        }
        staged.add(e);
      }
      if (staged.isEmpty) {
        throw const ScriptValidationException('备份中没有可识别的脚本包');
      }

      // 只替换 scripts/installed/ 里的脚本包，保留 scripts/python、scripts/data
      // 等同级目录。先把旧包整体挪到恢复暂存目录，失败时回滚。
      final installed = Directory(installedDir);
      await installed.create(recursive: true);
      oldInstalled = Directory(
        p.join(paths.restoreDir, 'old-installed-${_uuid.v4()}'),
      );
      await oldInstalled.create(recursive: true);
      final movedOld = <String>[];
      final movedNew = <String>[];
      try {
        await for (final e in installed.list(followLinks: false)) {
          final name = p.basename(e.path);
          await e.rename(p.join(oldInstalled.path, name));
          movedOld.add(name);
        }
        for (final dir in staged) {
          final name = p.basename(dir.path);
          await dir.rename(p.join(installed.path, name));
          movedNew.add(name);
        }
      } catch (e) {
        for (final name in movedNew) {
          try {
            final entity = FileSystemEntity.typeSync(
              p.join(installed.path, name),
              followLinks: false,
            );
            if (entity == FileSystemEntityType.directory) {
              await Directory(
                p.join(installed.path, name),
              ).delete(recursive: true);
            } else if (entity != FileSystemEntityType.notFound) {
              await File(p.join(installed.path, name)).delete();
            }
          } catch (_) {}
        }
        for (final name in movedOld) {
          try {
            await Directory(
              p.join(oldInstalled.path, name),
            ).rename(p.join(installed.path, name));
          } catch (_) {
            try {
              await File(
                p.join(oldInstalled.path, name),
              ).rename(p.join(installed.path, name));
            } catch (_) {}
          }
        }
        rethrow;
      }
      try {
        await oldInstalled.delete(recursive: true);
      } catch (_) {}

      _disabled = <String>{};
      if (stateJson != null && stateJson.trim().isNotEmpty) {
        try {
          final map = jsonDecode(stateJson) as Map;
          final list = map['disabled'];
          if (list is List) _disabled = list.whereType<String>().toSet();
        } catch (_) {}
      }
      await _persistState();
      await reload();
      return scripts;
    } finally {
      try {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      } catch (_) {}
    }
  }

  // ======== 菜单匹配 ========

  /// 返回当前位置/目标下实际显示的菜单项。
  ///
  /// 每个动作独立成项：同一动作有多个注册项同时命中也只显示一次（取声明顺序中
  /// 第一个命中的注册项）；同一脚本的不同动作各自出现。
  List<ScriptMenuItem> menuItemsForMenu({
    required ScriptMenuLocation location,
    ScriptTargetKind? kind,
    List<String> itemTypes = const [],
    List<String> fileExtensions = const [],
    String language = 'en',
  }) {
    if (location != ScriptMenuLocation.toolbar && kind == null) return const [];
    if (location == ScriptMenuLocation.filePanel &&
        kind != null &&
        kind != ScriptTargetKind.file) {
      return const [];
    }
    final matched = <ScriptMenuItem>[];
    for (final script in _scripts) {
      if (!script.enabled) continue;
      for (final action in script.manifest.effectiveActions) {
        for (final reg in action.menus) {
          if (reg.location != location) continue;
          final ok = location == ScriptMenuLocation.toolbar
              ? true
              : reg.matches(
                  kind: kind!,
                  itemTypes: itemTypes,
                  fileExtensions: fileExtensions,
                );
          if (ok) {
            matched.add(
              ScriptMenuItem(script: script, action: action, registration: reg),
            );
            break;
          }
        }
      }
    }
    matched.sort((a, b) {
      final c = a
          .label(language)
          .toLowerCase()
          .compareTo(b.label(language).toLowerCase());
      if (c != 0) return c;
      final s = a.script.id.compareTo(b.script.id);
      return s != 0 ? s : a.action.id.compareTo(b.action.id);
    });
    return List.unmodifiable(matched);
  }

  /// 兼容旧调用：按脚本去重后的匹配脚本（顺序与 [menuItemsForMenu] 一致）。
  List<InstalledScript> scriptsForMenu({
    required ScriptMenuLocation location,
    ScriptTargetKind? kind,
    List<String> itemTypes = const [],
    List<String> fileExtensions = const [],
    String language = 'en',
  }) {
    final seen = <String>{};
    final result = <InstalledScript>[];
    for (final item in menuItemsForMenu(
      location: location,
      kind: kind,
      itemTypes: itemTypes,
      fileExtensions: fileExtensions,
      language: language,
    )) {
      if (seen.add(item.script.id)) result.add(item.script);
    }
    return result;
  }
}

/// 兼容旧引用路径：ScriptService 已迁移到 services/scripts/。
typedef ScriptServiceLegacy = ScriptService;
