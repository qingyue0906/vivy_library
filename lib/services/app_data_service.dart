import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 统一管理 %APPDATA%/vivy_library/ 下的所有数据文件。
/// 替代 SharedPreferences。
class AppDataService {
  static String? _baseDirOverride;

  static String get _appDataDir =>
      Platform.environment['APPDATA'] ??
      '${Platform.environment['HOME']}/.config';

  static String get baseDir => _baseDirOverride ?? '$_appDataDir/vivy_library';

  static String get settingsPath => '$baseDir/settings.json';
  static String get scriptsMetaPath => '$baseDir/scripts.json';

  /// 跨进程写锁。放在数据目录外面：`clearAll()` 会递归删除 baseDir，
  /// 如果锁文件在目录内，其他实例的句柄会锁住一个已删除的文件，
  /// 新实例重建锁文件后两边就不再互斥。
  static String get _settingsLockPath => '$baseDir.settings.lock';

  static Future<void> ensureDir() async {
    final dir = Directory(baseDir);
    if (!await dir.exists()) await dir.create(recursive: true);
  }

  // ======== 日志 ========

  /// 这个 service 不依赖 Flutter，直接写 stderr，命令行启动时也能看到。
  static void _log(String message) {
    try {
      stderr.writeln('[vivy_library/settings] $message');
    } catch (_) {}
  }

  // ======== settings.json ========

  /// 读取设置。
  ///
  /// 这是给 UI 用的"宽松读"：主文件损坏时尝试 `.bak`，仍失败则记录日志并
  /// 返回空配置，保证界面还能启动。**修改设置不要走这里**，走
  /// [updateSettings]（内部使用严格读，读失败会中止写入，绝不会用空 map
  /// 覆盖正式文件）。
  static Future<Map<String, dynamic>> loadSettings() async {
    final file = File(settingsPath);
    if (!await file.exists()) {
      final backup = File('$settingsPath.bak');
      if (await backup.exists()) {
        try {
          return _decodeSettings(
            await backup.readAsString(encoding: utf8),
            backup.path,
          );
        } catch (_) {}
      }
      return <String, dynamic>{};
    }

    try {
      final content = await _readTextWithRetry(file);
      return _decodeSettings(content, file.path);
    } on FormatException catch (e) {
      _log('settings.json 解析失败（读取降级）：$e');
      final backup = File('$settingsPath.bak');
      if (await backup.exists()) {
        try {
          return _decodeSettings(
            await backup.readAsString(encoding: utf8),
            backup.path,
          );
        } catch (_) {}
      }
      return <String, dynamic>{};
    } on FileSystemException catch (e) {
      _log('settings.json 读取失败：$e');
      return <String, dynamic>{};
    }
  }

  /// 修改设置：进程内排队 + 跨进程文件锁内"重读最新文件 → 修改 → 原子写"。
  ///
  /// 多个窗口/多个实例同时保存时，各自都会先读到别人刚写的内容，只覆盖
  /// 自己改动的 key，不会再出现整份文件互相覆盖。
  ///
  /// [mutate] 必须是同步回调，且不要在里面 await 其他设置操作（会重入队列）。
  static Future<void> updateSettings(
    void Function(Map<String, dynamic> data) mutate,
  ) {
    return _enqueueSettings(
      () => _withSettingsFileLock(() async {
        final data = await _readSettingsStrict();
        mutate(data);
        await _writeFileAtomic(
          settingsPath,
          const JsonEncoder.withIndent('  ').convert(data),
          rotateBackup: true,
        );
      }),
    );
  }

  /// 整份替换（导入数据等场景）。同样走进程内队列 + 跨进程锁。
  static Future<void> saveSettings(Map<String, dynamic> data) {
    return _enqueueSettings(
      () => _withSettingsFileLock(
        () => _writeFileAtomic(
          settingsPath,
          const JsonEncoder.withIndent('  ').convert(data),
          rotateBackup: true,
        ),
      ),
    );
  }

  static Future<String?> getString(String key) async {
    final data = await loadSettings();
    return data[key] as String?;
  }

  static Future<void> setString(String key, String value) =>
      updateSettings((data) => data[key] = value);

  /// 一次读改写写入多个键，避免逐个 key 触发多次整文件读写。
  static Future<void> setStrings(Map<String, String> values) {
    if (values.isEmpty) return Future<void>.value();
    return updateSettings((data) => data.addAll(values));
  }

  static Future<double?> getDouble(String key) async {
    final data = await loadSettings();
    final v = data[key];
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return null;
  }

  static Future<void> setDouble(String key, double value) =>
      updateSettings((data) => data[key] = value);

  static Future<int?> getInt(String key) async {
    final data = await loadSettings();
    final v = data[key];
    if (v is int) return v;
    return null;
  }

  static Future<void> setInt(String key, int value) =>
      updateSettings((data) => data[key] = value);

  static Future<void> removeKey(String key) =>
      updateSettings((data) => data.remove(key));

  /// 清空数据目录。默认全部删除；[preserve] 为相对 baseDir 的路径集合
  /// （使用 `/` 分隔，例如 `scripts/python`），命中的文件或目录及其祖先
  /// 目录会保留，其余内容删除。
  static Future<void> clearAll({Set<String> preserve = const {}}) {
    final normalized = preserve
        .map((v) => v.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).join('/'))
        .where((v) => v.isNotEmpty)
        .toSet();
    return _enqueueSettings(
      () => _withSettingsFileLock(() async {
        final dir = Directory(baseDir);
        if (await dir.exists()) {
          if (normalized.isEmpty) {
            await dir.delete(recursive: true);
          } else {
            await _deleteChildrenExcept(dir, '', normalized);
          }
        }
        await ensureDir();
      }),
    );
  }

  static Future<void> _deleteChildrenExcept(
    Directory dir,
    String relPrefix,
    Set<String> preserve,
  ) async {
    await for (final entity in dir.list(followLinks: false)) {
      final name = entity.path.replaceAll('\\', '/').split('/').last;
      final rel = relPrefix.isEmpty ? name : '$relPrefix/$name';
      if (preserve.contains(rel)) continue;
      final hasPreservedDescendant = preserve.any((v) => v.startsWith('$rel/'));
      if (hasPreservedDescendant && entity is Directory) {
        await _deleteChildrenExcept(entity, rel, preserve);
        continue;
      }
      try {
        await entity.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 等待当前排队的设置写入全部落盘（退出前调用）。
  static Future<void> flushSettings() async {
    while (true) {
      final tail = _settingsQueue;
      if (tail == null) return;
      await tail;
      if (identical(tail, _settingsQueue)) return;
    }
  }

  // ======== 进程内串行化 ========

  static Future<void>? _settingsQueue;

  static Future<T> _enqueueSettings<T>(Future<T> Function() action) {
    final previous = _settingsQueue;
    final completer = Completer<void>();
    _settingsQueue = completer.future;
    return () async {
      try {
        await previous;
        return await action();
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    }();
  }

  // ======== 跨进程文件锁 ========

  static RandomAccessFile? _settingsLockHandle;

  static Future<RandomAccessFile> _ensureSettingsLockHandle() async {
    final existing = _settingsLockHandle;
    if (existing != null) return existing;

    final lockFile = File(_settingsLockPath);
    final parent = lockFile.parent;
    if (!await parent.exists()) await parent.create(recursive: true);

    // 独占锁要求文件以可写方式打开。
    final handle = await lockFile.open(mode: FileMode.append);
    _settingsLockHandle = handle;
    return handle;
  }

  static Future<T> _withSettingsFileLock<T>(Future<T> Function() action) async {
    final handle = await _ensureSettingsLockHandle();

    // 非阻塞锁 + 退避重试：另一个实例正在写时短暂等待，但绝不无限阻塞 UI。
    const maxAttempts = 400; // 约 6 秒
    for (var attempt = 0; ; attempt++) {
      try {
        handle.lockSync(FileLock.exclusive);
        break;
      } on FileSystemException catch (e) {
        if (attempt >= maxAttempts - 1) {
          throw StateError('等待 settings 写锁超时：$e');
        }
        await Future.delayed(const Duration(milliseconds: 15));
      }
    }

    try {
      return await action();
    } finally {
      try {
        handle.unlockSync();
      } catch (e) {
        // 解锁失败时关闭句柄，让操作系统释放锁，并在下次使用时重建。
        _log('释放 settings 写锁失败，重建锁句柄：$e');
        try {
          await handle.close();
        } catch (_) {}
        if (identical(_settingsLockHandle, handle)) {
          _settingsLockHandle = null;
        }
      }
    }
  }

  // ======== 严格读 / 损坏恢复 ========

  /// 修改设置时使用的严格读：文件存在但读/解析失败时**绝不返回空 map**。
  /// 主文件损坏时先尝试 `.bak`，并把损坏文件改名保留。
  static Future<Map<String, dynamic>> _readSettingsStrict() async {
    final file = File(settingsPath);
    if (!await file.exists()) {
      // 正常首次运行没有 .bak；但如果上一次恰好在"损坏文件改名 → 从 .bak
      // 恢复"之间退出，主文件会缺失，此时用 .bak 兜底。
      final backup = File('$settingsPath.bak');
      if (await backup.exists()) {
        try {
          final recovered = _decodeSettings(
            await backup.readAsString(encoding: utf8),
            backup.path,
          );
          _log('settings.json 缺失，已从 .bak 恢复');
          try {
            await _writeFileAtomic(
              settingsPath,
              const JsonEncoder.withIndent('  ').convert(recovered),
              rotateBackup: false,
            );
          } catch (writeError) {
            _log('从 .bak 恢复主文件失败：$writeError（内存中仍使用备份内容）');
          }
          return recovered;
        } catch (_) {}
      }
      return <String, dynamic>{};
    }

    late final String content;
    try {
      content = await _readTextWithRetry(file);
    } on FileSystemException catch (e) {
      if (_isNotFound(e)) return <String, dynamic>{};
      rethrow; // IO 失败：中止本次保存，保留旧文件
    }

    try {
      return _decodeSettings(content, file.path);
    } on FormatException catch (e) {
      _log('settings.json 解析失败：$e');

      final backup = File('$settingsPath.bak');
      Map<String, dynamic>? recovered;
      if (await backup.exists()) {
        try {
          recovered = _decodeSettings(
            await backup.readAsString(encoding: utf8),
            backup.path,
          );
          _log('已从 settings.json.bak 恢复设置');
        } catch (_) {}
      }

      // 无论能否从备份恢复，都先保留损坏的主文件，绝不静默覆盖。
      final corruptPath =
          '$settingsPath.corrupt-${DateTime.now().millisecondsSinceEpoch}';
      try {
        await file.rename(corruptPath);
        _log('损坏的 settings.json 已保留为 $corruptPath');
      } catch (renameError) {
        throw SettingsReadException('settings.json 损坏且无法保留（$renameError）');
      }

      if (recovered != null) {
        // 锁内恢复主文件；这里不再轮换备份，必须保住现有 .bak。
        try {
          await _writeFileAtomic(
            settingsPath,
            const JsonEncoder.withIndent('  ').convert(recovered),
            rotateBackup: false,
          );
        } catch (writeError) {
          _log('从 .bak 恢复主文件失败：$writeError（内存中仍使用备份内容）');
        }
        return recovered;
      }

      _log('无可用备份，使用空配置继续（损坏文件已保留）');
      return <String, dynamic>{};
    }
  }

  static Future<String> _readTextWithRetry(
    File file, {
    int attempts = 3,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await file.readAsString(encoding: utf8);
      } on FileSystemException {
        if (attempt >= attempts - 1) rethrow;
        await Future.delayed(Duration(milliseconds: 15 * (attempt + 1)));
      }
    }
  }

  static Map<String, dynamic> _decodeSettings(String content, String path) {
    final decoded = jsonDecode(content);
    if (decoded is! Map) {
      throw FormatException('$path 的根节点不是 JSON 对象');
    }
    return Map<String, dynamic>.from(decoded);
  }

  static bool _isNotFound(FileSystemException e) {
    final code = e.osError?.errorCode;
    return code == 2 || code == 3; // ENOENT / ERROR_PATH_NOT_FOUND
  }

  // ======== 原子写 ========

  /// 串行化非 settings 的写入（scripts/快照），避免同进程内互相竞争。
  static Future<void>? _writeChain;
  static int _writeSeq = 0;

  static Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final previous = _writeChain;
    final completer = Completer<void>();
    _writeChain = completer.future;
    return () async {
      try {
        await previous;
        return await action();
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    }();
  }

  /// 原子写入：先写唯一命名的临时文件，再 rename 到目标。
  ///
  /// - 失败时只重试 rename，**绝不回退成直接覆盖正式文件**（直接覆盖会
  ///   先截断文件，崩溃/被杀时会留下 0 字节或半截 JSON）。
  /// - `rotateBackup` 为 true 时，替换前把当前文件轮换到 `.bak`。
  static Future<void> _writeFileAtomic(
    String targetPath,
    String content, {
    bool rotateBackup = false,
  }) async {
    await ensureDir();
    final tmp = File('$targetPath.$pid.${_writeSeq++}.tmp');
    try {
      await tmp.writeAsString(content, encoding: utf8, flush: true);

      if (rotateBackup) {
        await _rotateBackup(targetPath);
      }

      Object? lastError;
      for (var attempt = 0; attempt < 10; attempt++) {
        try {
          await tmp.rename(targetPath);
          return;
        } catch (e) {
          lastError = e;
          if (attempt == 9) break;
          await Future.delayed(Duration(milliseconds: 20 + attempt * 10));
        }
      }

      throw FileSystemException(
        '写入 $targetPath 失败（重试后仍无法替换，旧文件已保留）',
        targetPath,
        lastError is FileSystemException ? lastError.osError : null,
      );
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  static Future<void> _rotateBackup(String targetPath) async {
    final current = File(targetPath);
    if (!await current.exists()) return;

    final backup = File('$targetPath.bak');
    final backupTmp = File('$targetPath.bak.tmp');
    try {
      // 先复制到 .bak.tmp 再 rename，避免进程中途退出留下半截 .bak。
      await current.copy(backupTmp.path);
      if (await backup.exists()) await backup.delete();
      await backupTmp.rename(backup.path);
    } catch (e) {
      _log('轮换备份失败（不影响本次写入）：$e');
      try {
        if (await backupTmp.exists()) await backupTmp.delete();
      } catch (_) {}
    }
  }

  /// 供快照等服务向自己的 JSON 文件写入内容。
  static Future<void> writeText(String targetPath, String content) =>
      _enqueueWrite(() => _writeFileAtomic(targetPath, content));

  static Future<String?> readScriptsMeta() async {
    final file = File(scriptsMetaPath);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString(encoding: utf8);
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeScriptsMeta(String content) =>
      _enqueueWrite(() => _writeFileAtomic(scriptsMetaPath, content));

  // ======== 测试辅助 ========

  /// 仅测试使用：把数据目录指向临时目录，避免污染真实 %APPDATA%。
  static void debugSetBaseDir(String? path) {
    _baseDirOverride = path;
  }

  /// 仅测试使用：等待写入队列清空并释放跨进程锁句柄，允许删除临时目录。
  static Future<void> debugResetState() async {
    try {
      await flushSettings();
    } catch (_) {}
    try {
      await _settingsLockHandle?.close();
    } catch (_) {}
    _settingsLockHandle = null;
    _settingsQueue = null;
    _writeChain = null;
  }
}

class SettingsReadException implements Exception {
  final String message;

  const SettingsReadException(this.message);

  @override
  String toString() => 'SettingsReadException: $message';
}
