import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 统一管理 %APPDATA%/vivy_library/ 下的所有数据文件。
/// 替代 SharedPreferences。
class AppDataService {
  static String get _appDataDir =>
      Platform.environment['APPDATA'] ??
      '${Platform.environment['HOME']}/.config';

  static String get baseDir => '$_appDataDir/vivy_library';

  /// 旧版 Windows SharedPreferences 数据文件位置。
  ///
  /// 只按普通文件读取，不再调用 SharedPreferences API：其底层
  /// path_provider 会主动创建 %APPDATA%/com.example/vivy_library 目录。
  static String get _legacyPrefsPath =>
      '$_appDataDir/com.example/vivy_library/shared_preferences.json';

  static const String _legacyPrefsKeyPrefix = 'flutter.';

  static String get settingsPath => '$baseDir/settings.json';
  static String get scriptsMetaPath => '$baseDir/scripts.json';

  static Future<void> ensureDir() async {
    final dir = Directory(baseDir);
    if (!await dir.exists()) await dir.create(recursive: true);
  }

  // ======== settings.json ========

  static Future<Map<String, dynamic>> loadSettings() async {
    final file = File(settingsPath);
    if (!await file.exists()) return {};
    try {
      final content = await file.readAsString(encoding: utf8);
      return jsonDecode(content) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// 串行化所有写入，避免并发保存（如拖动结束同时触发多个面板 saveLayout）
  /// 竞争同一个 .tmp / settings.json 导致 rename 失败（errno=32 文件被占用）。
  static Future<void>? _writeChain;
  static int _writeSeq = 0;

  /// 原子写入：先写唯一命名的临时文件再 rename 到目标。
  /// - 串行化：后续写入等待前一次完成，互不干扰。
  /// - 唯一临时文件名（pid+自增序号）：即便并发也不会互相覆盖 .tmp。
  /// - rename 失败重试 3 次（间隔 25ms）以绕过 Windows 瞬时文件锁；
  ///   仍失败则退回直接覆盖写，确保布局等数据最终落盘。
  static Future<void> _atomicWrite(String targetPath, String content) async {
    final previous = _writeChain;
    final completer = Completer<void>();
    _writeChain = completer.future;
    try {
      await previous;
      final dir = Directory(baseDir);
      if (!await dir.exists()) await dir.create(recursive: true);
      final tmp = File('$targetPath.${pid}.${_writeSeq++}.tmp');
      await tmp.writeAsString(content, encoding: utf8);
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          await tmp.rename(targetPath);
          return;
        } catch (_) {
          if (attempt == 2) break;
          await Future.delayed(const Duration(milliseconds: 25));
        }
      }
      // 回退：直接覆盖写
      await File(targetPath).writeAsString(
        content,
        encoding: utf8,
        flush: true,
      );
    } finally {
      completer.complete();
    }
  }

  static Future<void> saveSettings(Map<String, dynamic> data) async {
    await _atomicWrite(
      settingsPath,
      const JsonEncoder.withIndent('  ').convert(data),
    );
  }

  /// 公开的原子写入口：供快照等服务向自己的 JSON 文件写入内容
  /// （串行化 + 唯一临时文件 + rename 重试，避免并发/被占用失败）。
  static Future<void> writeText(String targetPath, String content) =>
      _atomicWrite(targetPath, content);

  static Future<String?> getString(String key) async {
    final data = await loadSettings();
    return data[key] as String?;
  }

  static Future<void> setString(String key, String value) async {
    final data = await loadSettings();
    data[key] = value;
    await saveSettings(data);
  }

  /// 一次读改写写入多个键。
  ///
  /// [setString] 是「读整个 settings.json → 改一个键 → 整文件重写」，
  /// 同一次操作要写多个键时逐键调用会重复读写整文件（例如内容筛选的四个
  /// 维度，每次点 chip 会变成 4 次整文件重写）。
  static Future<void> setStrings(Map<String, String> values) async {
    if (values.isEmpty) return;
    final data = await loadSettings();
    data.addAll(values);
    await saveSettings(data);
  }

  static Future<double?> getDouble(String key) async {
    final data = await loadSettings();
    final v = data[key];
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return null;
  }

  static Future<void> setDouble(String key, double value) async {
    final data = await loadSettings();
    data[key] = value;
    await saveSettings(data);
  }

  static Future<int?> getInt(String key) async {
    final data = await loadSettings();
    final v = data[key];
    if (v is int) return v;
    return null;
  }

  static Future<void> setInt(String key, int value) async {
    final data = await loadSettings();
    data[key] = value;
    await saveSettings(data);
  }

  static Future<void> removeKey(String key) async {
    final data = await loadSettings();
    data.remove(key);
    await saveSettings(data);
  }

  static Future<void> clearAll() async {
    final dir = Directory(baseDir);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await ensureDir();
  }

  // ======== scripts.json ========

  static Future<String?> readScriptsMeta() async {
    final file = File(scriptsMetaPath);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString(encoding: utf8);
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeScriptsMeta(String content) async {
    await _atomicWrite(scriptsMetaPath, content);
  }

  // ======== 首次迁移 ========

  static bool _migrated = false;

  static Future<void> migrateIfNeeded() async {
    if (_migrated) return;
    _migrated = true;

    if (await File(settingsPath).exists()) return;

    final legacy = File(_legacyPrefsPath);
    if (!await legacy.exists()) return;

    try {
      final raw = jsonDecode(await legacy.readAsString(encoding: utf8));
      if (raw is! Map) return;

      final data = <String, dynamic>{};
      for (final entry in raw.entries) {
        final key = '${entry.key}';
        final normalized = key.startsWith(_legacyPrefsKeyPrefix)
            ? key.substring(_legacyPrefsKeyPrefix.length)
            : key;
        if (entry.value != null) data[normalized] = entry.value;
      }
      if (data.isEmpty) return;

      await saveSettings(data);

      final scriptsRaw = data['scripts'];
      if (scriptsRaw is String) {
        await writeText(scriptsMetaPath, scriptsRaw);
      }
    } catch (_) {
      // 旧数据损坏时不应阻止应用启动。
    }
  }
}
