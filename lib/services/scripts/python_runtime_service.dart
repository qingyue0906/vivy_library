import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../models/script_runtime.dart';
import '../app_data_service.dart';
import 'script_paths.dart';

class PythonRuntimeException implements Exception {
  final String code;
  final String detail;

  const PythonRuntimeException(this.code, this.detail);

  @override
  String toString() => 'PythonRuntimeException($code): $detail';
}

/// 管理自动检测 / 自定义 / 官方便携 Python 的下载、切换与删除。
class PythonRuntimeService extends ChangeNotifier {
  static const String selectionSettingsKey = 'scripts_python_selection';
  static const String _officialDirUrl = 'https://www.python.org/ftp/python/';
  static const String _getPipUrl = 'https://bootstrap.pypa.io/get-pip.py';
  static const int minMajorMinor = 309; // Python 3.9

  final HttpClient Function() _httpClientFactory;
  final ScriptPaths paths;
  bool Function(String versionDir)? isManagedRuntimeBusy;

  PythonSelection _selection = const PythonSelection.auto();
  List<ManagedPythonRuntime> _managed = const [];
  bool _scanning = false;

  List<String> _catalog = const [];
  bool _catalogFromCache = false;
  DateTime? _catalogFetchedAt;
  bool _catalogLoading = false;
  String? _catalogError;

  PythonDownloadState? _download;
  bool _cancelDownload = false;
  bool _disposed = false;

  PythonRuntimeService({
    HttpClient Function()? httpClientFactory,
    this.paths = const ScriptPaths(),
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new;

  PythonSelection get selection => _selection;
  List<ManagedPythonRuntime> get managed => List.unmodifiable(_managed);
  bool get scanning => _scanning;
  List<String> get catalog => List.unmodifiable(_catalog);
  bool get catalogFromCache => _catalogFromCache;
  DateTime? get catalogFetchedAt => _catalogFetchedAt;
  bool get catalogLoading => _catalogLoading;
  String? get catalogError => _catalogError;
  PythonDownloadState? get download => _download;

  String get baseDir => paths.baseDir;
  String get pythonDir => paths.pythonDir;
  String get cacheDir => paths.cacheDir;
  String get catalogCachePath => paths.catalogCachePath;

  String managedDir(String versionDir) => p.join(pythonDir, versionDir);

  String managedExecutable(String dir) => Platform.isWindows
      ? p.join(dir, 'python.exe')
      : p.join(dir, 'bin', 'python3');

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    await Directory(pythonDir).create(recursive: true);
    await Directory(cacheDir).create(recursive: true);
    await _loadSelection();
    await refreshManaged();
  }

  Future<void> _loadSelection() async {
    final settings = await AppDataService.loadSettings();
    final raw = settings[selectionSettingsKey];
    var loaded = PythonSelection.fromJson(raw);
    if (loaded == null) {
      // 一次性迁移旧的自定义路径，减少升级损失。
      final legacyPath = settings['python_path'];
      if (legacyPath is String && legacyPath.trim().isNotEmpty) {
        loaded = PythonSelection.custom(legacyPath.trim());
        await _persistSelection(loaded, removeLegacyPath: true);
      }
    }
    _selection = loaded ?? const PythonSelection.auto();
  }

  Future<void> _persistSelection(
    PythonSelection selection, {
    bool removeLegacyPath = false,
  }) async {
    await AppDataService.updateSettings((data) {
      data[selectionSettingsKey] = selection.toJson();
      if (removeLegacyPath) data.remove('python_path');
    });
  }

  Future<void> setSelection(PythonSelection selection) async {
    if (_selection == selection) return;
    _selection = selection;
    await _persistSelection(selection);
    _notify();
  }

  /// 应用数据导入后从 settings.json 重新读取选择并刷新托管版本。
  Future<void> reloadFromSettings() async {
    await _loadSelection();
    await refreshManaged();
  }

  Future<void> selectAuto() => setSelection(const PythonSelection.auto());

  Future<void> selectManaged(String versionDir) =>
      setSelection(PythonSelection.managed(versionDir));

  Future<void> selectCustom(String path) =>
      setSelection(PythonSelection.custom(path));

  Future<void> refreshManaged() async {
    _scanning = true;
    _notify();
    final list = <ManagedPythonRuntime>[];
    final dir = Directory(pythonDir);
    if (await dir.exists()) {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        final exe = managedExecutable(entity.path);
        PythonInfo? info;
        String? error;
        if (!await File(exe).exists()) {
          error = 'missingExecutable';
        } else {
          try {
            info = await _probe(exe, const []);
          } catch (e) {
            error = e is PythonProbeException ? '${e.code}: ${e.detail}' : '$e';
          }
        }
        int? size;
        try {
          size = await _directorySize(entity.path);
        } catch (_) {}
        list.add(
          ManagedPythonRuntime(
            versionDir: name,
            directory: entity.path,
            executable: exe,
            info: info,
            error: error,
            sizeInBytes: size,
          ),
        );
      }
    }
    list.sort((a, b) => _compareVersions(b.versionDir, a.versionDir));
    _managed = List.unmodifiable(list);
    _scanning = false;
    _notify();
  }

  Future<int> _directorySize(String path) async {
    var total = 0;
    await for (final e in Directory(path).list(
      recursive: true,
      followLinks: false,
    )) {
      if (e is File) {
        try {
          total += await e.length();
        } catch (_) {}
      }
    }
    return total;
  }

  static const String _probeCode = r'''
import json, platform, sys, sysconfig
try:
    import importlib.util
    has_pip = importlib.util.find_spec("pip") is not None
except Exception:
    has_pip = False
info = {
    "version": platform.python_version(),
    "cacheTag": getattr(sys.implementation, "cache_tag", None) or ("py%d%d" % sys.version_info[:2]),
    "platformTag": sysconfig.get_platform(),
    "hasPip": bool(has_pip),
}
print("VIVY_RUNTIME_PROBE:" + json.dumps(info))
''';

  Future<PythonInfo> _probe(String executable, List<String> prefixArgs) async {
    if (executable.trim().isEmpty) {
      throw const PythonProbeException('emptyExecutable', '');
    }
    ProcessResult result;
    try {
      result = await Process.run(
        executable,
        [...prefixArgs, '-c', _probeCode],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        runInShell: false,
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const PythonProbeException('timeout', 'probe timed out');
    } catch (e) {
      throw PythonProbeException('launchFailed', '$e');
    }
    if (result.exitCode != 0) {
      final err = '${result.stderr}'.trim();
      throw PythonProbeException(
        'probeFailed',
        err.isEmpty ? 'exit ${result.exitCode}' : err,
      );
    }
    final out = '${result.stdout}';
    for (final line in const LineSplitter().convert(out)) {
      if (line.startsWith('VIVY_RUNTIME_PROBE:')) {
        try {
          final map =
              jsonDecode(line.substring('VIVY_RUNTIME_PROBE:'.length))
                  as Map<String, dynamic>;
          return PythonInfo(
            version: map['version'] as String? ?? '',
            cacheTag: map['cacheTag'] as String? ?? '',
            platformTag: map['platformTag'] as String? ?? '',
            hasPip: map['hasPip'] == true,
          );
        } catch (e) {
          throw PythonProbeException('invalidProbeOutput', '$e');
        }
      }
    }
    throw PythonProbeException('invalidProbeOutput', out.trim());
  }

  /// 按当前选择解析出可执行的 Python。
  Future<ResolvedPython> resolve() async {
    final selection = _selection;
    switch (selection.kind) {
      case PythonSelectionKind.managed:
        final versionDir = selection.managedVersion!;
        final dir = managedDir(versionDir);
        final exe = managedExecutable(dir);
        if (!await File(exe).exists()) {
          final missingDir = p.join(pythonDir, versionDir);
          throw PythonRuntimeException('managedMissing', missingDir);
        }
        PythonInfo info;
        try {
          info = await _probe(exe, const []);
        } catch (e) {
          throw PythonRuntimeException('managedInvalid', '$e');
        }
        _ensureSupported(info);
        return ResolvedPython(
          selection: selection,
          runtimeId: 'managed:$versionDir',
          label: 'Python ${info.version}',
          executable: exe,
          managedVersion: versionDir,
          managedDir: dir,
          info: info,
        );
      case PythonSelectionKind.custom:
        final path = selection.customPath!;
        if (!await File(path).exists()) {
          throw PythonRuntimeException('customMissing', path);
        }
        PythonInfo info;
        try {
          info = await _probe(path, const []);
        } catch (e) {
          throw PythonRuntimeException('customInvalid', '$e');
        }
        _ensureSupported(info);
        return ResolvedPython(
          selection: selection,
          runtimeId: 'custom:$path',
          label: 'Python ${info.version}',
          executable: path,
          info: info,
        );
      case PythonSelectionKind.auto:
        final candidates = <(String, List<String>)>[
          ('py', const ['-3']),
          ('python', const []),
        ];
        Object? lastError;
        for (final c in candidates) {
          try {
            final info = await _probe(c.$1, c.$2);
            if (info.majorMinor < minMajorMinor) {
              lastError = PythonRuntimeException(
                'unsupportedVersion',
                info.version,
              );
              continue;
            }
            return ResolvedPython(
              selection: selection,
              runtimeId: 'auto:${c.$1}',
              label:
                  '${c.$1}${c.$2.isEmpty ? '' : ' ${c.$2.join(' ')}'} (Python ${info.version})',
              executable: c.$1,
              prefixArgs: c.$2,
              info: info,
            );
          } catch (e) {
            lastError = e;
          }
        }
        if (lastError is PythonRuntimeException) throw lastError;
        throw PythonRuntimeException(
          'autoNotFound',
          lastError == null ? '' : '$lastError',
        );
    }
  }

  void _ensureSupported(PythonInfo info) {
    if (info.majorMinor < minMajorMinor) {
      throw PythonRuntimeException('unsupportedVersion', info.version);
    }
  }

  Future<void> deleteManaged(String versionDir) async {
    if (isManagedRuntimeBusy?.call(versionDir) == true) {
      throw const PythonRuntimeException('runtimeBusy', '');
    }
    final dir = Directory(managedDir(versionDir));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    var selectionChanged = false;
    if (_selection.kind == PythonSelectionKind.managed &&
        _selection.managedVersion == versionDir) {
      _selection = const PythonSelection.auto();
      selectionChanged = true;
    }
    if (selectionChanged) {
      await _persistSelection(_selection);
    }
    await refreshManaged();
  }

  // ======== 官方版本目录 ========

  /// 解析 python.org FTP 目录页，返回 3.9+ 稳定版本（倒序）。
  static List<String> parseOfficialVersionList(String html) {
    final versions = <String>{};
    final reg = RegExp(r'href="(\d+\.\d+\.\d+)/"');
    for (final match in reg.allMatches(html)) {
      final v = match.group(1)!;
      if (_majorMinorOf(v) >= minMajorMinor) versions.add(v);
    }
    final list = versions.toList();
    list.sort((a, b) => _compareVersions(b, a));
    return list;
  }

  static int _majorMinorOf(String version) {
    final parts = version.split('.');
    if (parts.length < 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 100 +
        (int.tryParse(parts[1]) ?? 0);
  }

  static int _compareVersions(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < max(pa.length, pb.length); i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return a.compareTo(b);
  }

  Future<List<String>> fetchCatalog({bool force = false}) async {
    if (_catalogLoading) return _catalog;
    _catalogLoading = true;
    _catalogError = null;
    _notify();
    try {
      if (!force) {
        final cached = await _readCachedCatalog();
        if (cached != null &&
            DateTime.now().difference(cached.$1) < const Duration(hours: 24)) {
          _catalog = cached.$2;
          _catalogFromCache = true;
          _catalogFetchedAt = cached.$1;
          return _catalog;
        }
      }
      try {
        final html = await _fetchText(
          Uri.parse(_officialDirUrl),
          allowedHosts: const {'www.python.org', 'python.org'},
        );
        final candidates = parseOfficialVersionList(html);
        // FTP 目录中可能存在尚未发布、只有空目录的版本号；逐个确认当前架构的
        // embeddable 包真实存在，避免列表里出现点了必然 404 的版本。
        final versions = await _filterDownloadable(candidates);
        if (versions.isEmpty) {
          throw const PythonDownloadException(
            'catalogEmpty',
            'No versions found in official listing',
          );
        }
        _catalog = versions;
        _catalogFromCache = false;
        _catalogFetchedAt = DateTime.now();
        await _writeCachedCatalog(_catalogFetchedAt!, versions);
        return _catalog;
      } catch (e) {
        final cached = await _readCachedCatalog();
        if (cached != null) {
          _catalog = cached.$2;
          _catalogFromCache = true;
          _catalogFetchedAt = cached.$1;
          _catalogError = '$e';
          return _catalog;
        }
        _catalogError = '$e';
        rethrow;
      }
    } finally {
      _catalogLoading = false;
      _notify();
    }
  }

  Future<(DateTime, List<String>)?> _readCachedCatalog() async {
    try {
      final file = File(catalogCachePath);
      if (!await file.exists()) return null;
      final map = jsonDecode(await file.readAsString(encoding: utf8)) as Map;
      final fetched = DateTime.tryParse('${map['fetchedAt']}');
      final versions = (map['versions'] as List?)?.whereType<String>().toList();
      if (fetched == null || versions == null || versions.isEmpty) return null;
      return (fetched, versions);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedCatalog(DateTime fetchedAt, List<String> v) async {
    try {
      await Directory(cacheDir).create(recursive: true);
      await AppDataService.writeText(
        catalogCachePath,
        jsonEncode({
          'fetchedAt': fetchedAt.toIso8601String(),
          'versions': v,
        }),
      );
    } catch (_) {}
  }

  String _embedArchiveName() {
    if (!Platform.isWindows) {
      throw const PythonDownloadException(
        'unsupportedPlatform',
        'Official portable download is only available on Windows',
      );
    }
    final arch =
        (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? 'AMD64')
            .toUpperCase();
    switch (arch) {
      case 'ARM64':
        return 'embed-arm64.zip';
      case 'X86':
        return 'embed-win32.zip';
      default:
        return 'embed-amd64.zip';
    }
  }

  String archiveUrlFor(String version) {
    final archive = _embedArchiveName();
    return '$_officialDirUrl$version/python-$version-$archive';
  }

  /// 并发探测各版本的 embeddable 包是否存在。明确的 4xx 视为不可下载；
  /// 网络瞬时错误保留该版本，交由下载阶段再次判断。
  Future<List<String>> _filterDownloadable(List<String> candidates) async {
    if (candidates.isEmpty) return candidates;
    try {
      // 仅用于验证当前平台有下载能力；非 Windows 会直接抛错。
      _embedArchiveName();
    } catch (_) {
      return candidates;
    }
    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 15);
    try {
      var cursor = 0;
      final results = List<bool>.filled(candidates.length, true);
      Future<void> worker() async {
        while (true) {
          final index = cursor++;
          if (index >= candidates.length) return;
          final v = candidates[index];
          try {
            final req = await client.openUrl('HEAD', Uri.parse(archiveUrlFor(v)));
            req.headers.set(HttpHeaders.userAgentHeader, 'VivyLibrary/0.1.4');
            final resp = await req.close().timeout(const Duration(seconds: 20));
            _checkRedirects(resp, const {'www.python.org', 'python.org'});
            await resp.drain<void>();
            if (resp.statusCode >= 400 && resp.statusCode < 500) {
              results[index] = false;
            }
          } catch (_) {
            // 网络波动时保留，避免因一次超时把所有版本隐藏。
          }
        }
      }

      await Future.wait([for (var i = 0; i < 6; i++) worker()]);
      final filtered = <String>[];
      for (var i = 0; i < candidates.length; i++) {
        if (results[i]) filtered.add(candidates[i]);
      }
      return filtered;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> cancelDownload() async {
    if (_download == null) return;
    _cancelDownload = true;
    _download = _download!.copyWith(cancelling: true);
    _notify();
  }

  /// 下载、解压、准备 pip 并切换为当前运行时。
  ///
  /// [replace] 为 true 时覆盖同版本目录（用于修复损坏版本）。
  Future<ManagedPythonRuntime> downloadAndInstall(
    String version, {
    bool replace = false,
  }) async {
    if (_download != null) {
      throw const PythonDownloadException('downloadBusy', '');
    }
    if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version) ||
        _majorMinorOf(version) < minMajorMinor) {
      throw PythonDownloadException('unsupportedVersion', version);
    }
    if (!replace && await Directory(managedDir(version)).exists()) {
      throw PythonDownloadException('versionExists', version);
    }
    if (replace && isManagedRuntimeBusy?.call(version) == true) {
      throw const PythonRuntimeException('runtimeBusy', '');
    }

    _cancelDownload = false;
    final nonce = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    final stagingDir = p.join(paths.stagingDir, 'python-$nonce');
    final archiveFile = File(
      p.join(paths.downloadsDir, 'python-$version-$nonce.zip'),
    );
    final getPipFile = File(p.join(stagingDir, '_get-pip.py'));

    Future<void> update(
      PythonDownloadPhase phase, {
      int received = 0,
      int? total,
    }) async {
      _download = PythonDownloadState(
        version: version,
        phase: phase,
        receivedBytes: received,
        totalBytes: total,
        cancelling: _cancelDownload,
      );
      _notify();
    }

    void checkCancelled() {
      if (_cancelDownload) throw const PythonDownloadCancelled();
    }

    await update(PythonDownloadPhase.downloading);
    try {
      final url = archiveUrlFor(version);
      await Directory(p.dirname(archiveFile.path)).create(recursive: true);
      await _downloadToFile(
        Uri.parse(url),
        archiveFile,
        allowedHosts: const {'www.python.org', 'python.org'},
        onProgress: (received, total) async {
          checkCancelled();
          await update(
            PythonDownloadPhase.downloading,
            received: received,
            total: total,
          );
        },
        isCancelled: () => _cancelDownload,
      );
      checkCancelled();

      await update(PythonDownloadPhase.extracting);
      await Directory(p.dirname(stagingDir)).create(recursive: true);
      await Directory(stagingDir).create(recursive: true);
      await _extractZipSafe(archiveFile.path, stagingDir, isCancelled: () => _cancelDownload);
      checkCancelled();

      await _enableSiteInPth(stagingDir);
      final exe = managedExecutable(stagingDir);

      await update(PythonDownloadPhase.preparingPip);
      final versionParts = version.split('.');
      final versionedGetPip =
          'https://bootstrap.pypa.io/pip/${versionParts[0]}.${versionParts[1]}/get-pip.py';
      final urls = <String>[_getPipUrl, versionedGetPip];
      Object? lastPipError;
      for (final pipUrl in urls) {
        checkCancelled();
        try {
          final bytes = await _downloadBytes(
            Uri.parse(pipUrl),
            allowedHosts: const {'bootstrap.pypa.io'},
            isCancelled: () => _cancelDownload,
          );
          await getPipFile.writeAsBytes(bytes, flush: true);
          final pipResult = await _runPipBootstrap(
            exe,
            [
              getPipFile.path,
              '--no-warn-script-location',
              '--disable-pip-version-check',
            ],
            stagingDir,
          );
          if (pipResult.exitCode == 0) {
            lastPipError = null;
            break;
          }
          lastPipError = 'exit ${pipResult.exitCode}: ${pipResult.stderr.trim()}';
        } on PythonDownloadCancelled {
          rethrow;
        } catch (e) {
          lastPipError = e;
        }
      }
      if (lastPipError != null) {
        throw PythonDownloadException('pipBootstrapFailed', '$lastPipError');
      }
      try {
        if (await getPipFile.exists()) await getPipFile.delete();
      } catch (_) {}
      checkCancelled();

      await update(PythonDownloadPhase.verifying);
      final info = await _probe(exe, const []);
      if (info.version != version) {
        throw PythonDownloadException(
          'versionMismatch',
          'expected $version, got ${info.version}',
        );
      }
      if (!info.hasPip) {
        throw const PythonDownloadException('pipMissingAfterSetup', '');
      }
      checkCancelled();

      // 替换正式目录前再确认没有脚本开始使用该版本。
      if (isManagedRuntimeBusy?.call(version) == true) {
        throw const PythonRuntimeException('runtimeBusy', '');
      }
      final target = Directory(managedDir(version));
      Directory? backup;
      if (await target.exists()) {
        if (!replace) {
          throw PythonDownloadException('versionExists', version);
        }
        backup = Directory(
          p.join(pythonDir, '.old-$version-$nonce'),
        );
        await target.rename(backup.path);
      }
      try {
        await Directory(stagingDir).rename(target.path);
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

      await update(PythonDownloadPhase.done);
      _selection = PythonSelection.managed(version);
      await _persistSelection(_selection);
      await refreshManaged();
      return _managed.firstWhere(
        (e) => e.versionDir == version,
        orElse: () => ManagedPythonRuntime(
          versionDir: version,
          directory: target.path,
          executable: managedExecutable(target.path),
          info: info,
        ),
      );
    } on PythonDownloadCancelled {
      await _cleanupStaging(stagingDir);
      rethrow;
    } catch (e) {
      await _cleanupStaging(stagingDir);
      rethrow;
    } finally {
      try {
        if (await archiveFile.exists()) await archiveFile.delete();
      } catch (_) {}
      try {
        if (await getPipFile.exists()) await getPipFile.delete();
      } catch (_) {}
      _download = null;
      _cancelDownload = false;
      _notify();
    }
  }

  /// 运行 get-pip.py，期间轮询取消标记与超时，避免用户点了取消还长时间等待。
  Future<({int exitCode, String stderr})> _runPipBootstrap(
    String exe,
    List<String> args,
    String workingDirectory,
  ) async {
    final process = await Process.start(
      exe,
      args,
      workingDirectory: workingDirectory,
      environment: {
        ...Platform.environment,
        'PYTHONUTF8': '1',
        'PYTHONIOENCODING': 'utf-8',
      },
      runInShell: false,
    );
    final stdoutBuf = StringBuffer();
    final stderrBuf = StringBuffer();
    final outDone = Completer<void>();
    final errDone = Completer<void>();
    process.stdout.transform(utf8.decoder).listen(
      (s) {
        if (stdoutBuf.length < 20000) stdoutBuf.write(s);
      },
      onError: (_) {},
      onDone: () {
        if (!outDone.isCompleted) outDone.complete();
      },
    );
    process.stderr.transform(utf8.decoder).listen(
      (s) {
        if (stderrBuf.length < 20000) stderrBuf.write(s);
      },
      onError: (_) {},
      onDone: () {
        if (!errDone.isCompleted) errDone.complete();
      },
    );
    final exitFuture = process.exitCode;
    final exitDone = Completer<int>();
    exitFuture.then((code) {
      if (!exitDone.isCompleted) exitDone.complete(code);
    }, onError: (e) {
      if (!exitDone.isCompleted) exitDone.completeError(e);
    });
    final started = DateTime.now();
    while (!exitDone.isCompleted) {
      await Future.any([
        exitDone.future.catchError((_) => -1),
        Future<void>.delayed(const Duration(milliseconds: 250)),
      ]);
      if (exitDone.isCompleted) break;
      if (_cancelDownload) {
        await _killProcessTree(process);
        throw const PythonDownloadCancelled();
      }
      if (DateTime.now().difference(started) > const Duration(minutes: 6)) {
        await _killProcessTree(process);
        throw const PythonDownloadException(
          'pipBootstrapFailed',
          'get-pip timed out',
        );
      }
    }
    final code = await exitDone.future;
    try {
      await Future.wait([outDone.future, errDone.future])
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    final combined = [
      stderrBuf.toString().trim(),
      stdoutBuf.toString().trim(),
    ].where((s) => s.isNotEmpty).join('\n');
    return (exitCode: code, stderr: combined);
  }

  Future<void> _killProcessTree(Process process) async {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', [
          '/PID',
          '${process.pid}',
          '/T',
          '/F',
        ], runInShell: false);
      } catch (_) {}
    }
    try {
      process.kill(ProcessSignal.sigkill);
    } catch (_) {}
  }

  Future<void> _cleanupStaging(String stagingDir) async {
    try {
      final dir = Directory(stagingDir);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _enableSiteInPth(String stagingDir) async {
    final entities = await Directory(stagingDir).list(followLinks: false).toList();
    final pth = entities
        .whereType<File>()
        .where((f) => p.basename(f.path).toLowerCase().endsWith('._pth'))
        .toList();
    for (final file in pth) {
      var text = await file.readAsString(encoding: utf8);
      text = text.replaceAll(RegExp(r'^#\s*import\s+site\s*$', multiLine: true), 'import site');
      if (!RegExp(r'^\s*import\s+site\s*$', multiLine: true).hasMatch(text)) {
        if (!text.endsWith('\n')) text += '\n';
        text += 'import site\n';
      }
      await file.writeAsString(text, encoding: utf8, flush: true);
    }
  }

  Future<void> _extractZipSafe(
    String zipPath,
    String destDir, {
    required bool Function() isCancelled,
  }) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final root = p.normalize(p.absolute(destDir));
    var total = 0;
    for (final entry in archive) {
      if (isCancelled()) throw const PythonDownloadCancelled();
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      if (name.isEmpty || name.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(name)) {
        throw const PythonDownloadException('unsafeArchive', 'absolute path');
      }
      final normalized = p.posix.normalize(name);
      if (normalized == '..' ||
          normalized.startsWith('../') ||
          normalized.contains('/../')) {
        throw PythonDownloadException('unsafeArchive', name);
      }
      final target = p.normalize(p.join(root, normalized));
      if (!p.isWithin(root, target)) {
        throw PythonDownloadException('unsafeArchive', name);
      }
      final content = entry.content;
      total += content.length;
      if (total > 400 * 1024 * 1024) {
        throw const PythonDownloadException('archiveTooLarge', '');
      }
      final out = File(target);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(content, flush: false);
    }
  }

  // ======== HTTP ========

  void _checkUrl(Uri uri, Set<String> allowedHosts) {
    if (uri.scheme != 'https' || !allowedHosts.contains(uri.host.toLowerCase())) {
      throw PythonDownloadException('blockedUrl', uri.toString());
    }
  }

  void _checkRedirects(HttpClientResponse response, Set<String> allowedHosts) {
    for (final redirect in response.redirects) {
      final uri = redirect.location;
      if (uri.hasScheme) _checkUrl(uri, allowedHosts);
    }
  }

  Future<String> _fetchText(
    Uri uri, {
    required Set<String> allowedHosts,
  }) async {
    _checkUrl(uri, allowedHosts);
    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'VivyLibrary/0.1.4');
      final response = await request.close().timeout(const Duration(seconds: 30));
      _checkRedirects(response, allowedHosts);
      if (response.statusCode != 200) {
        throw PythonDownloadException('httpStatus', '${response.statusCode}');
      }
      final text = await response.transform(utf8.decoder).join();
      if (text.length > 4 * 1024 * 1024) {
        throw const PythonDownloadException('responseTooLarge', '');
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _downloadBytes(
    Uri uri, {
    required Set<String> allowedHosts,
    required bool Function() isCancelled,
  }) async {
    _checkUrl(uri, allowedHosts);
    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'VivyLibrary/0.1.4');
      final response = await request.close().timeout(const Duration(seconds: 60));
      _checkRedirects(response, allowedHosts);
      if (response.statusCode != 200) {
        throw PythonDownloadException('httpStatus', '${response.statusCode}');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (isCancelled()) throw const PythonDownloadCancelled();
        builder.add(chunk);
        if (builder.length > 20 * 1024 * 1024) {
          throw const PythonDownloadException('responseTooLarge', '');
        }
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _downloadToFile(
    Uri uri,
    File dest, {
    required Set<String> allowedHosts,
    required Future<void> Function(int received, int? total) onProgress,
    required bool Function() isCancelled,
  }) async {
    _checkUrl(uri, allowedHosts);
    final client = _httpClientFactory();
    client.connectionTimeout = const Duration(seconds: 30);
    IOSink? sink;
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'VivyLibrary/0.1.4');
      final response = await request.close().timeout(const Duration(seconds: 60));
      _checkRedirects(response, allowedHosts);
      if (response.statusCode != 200) {
        throw PythonDownloadException('httpStatus', '${response.statusCode}');
      }
      final total = response.contentLength >= 0 ? response.contentLength : null;
      sink = dest.openWrite();
      var received = 0;
      var lastReport = 0;
      await for (final chunk in response) {
        if (isCancelled()) throw const PythonDownloadCancelled();
        sink.add(chunk);
        received += chunk.length;
        if (received > 300 * 1024 * 1024) {
          throw const PythonDownloadException('archiveTooLarge', '');
        }
        if (received - lastReport >= 32 * 1024) {
          lastReport = received;
          await onProgress(received, total);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      await onProgress(received, total);
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await dest.exists()) await dest.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
