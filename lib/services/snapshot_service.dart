import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../models/category_node.dart';
import '../models/direct_file.dart';
import '../models/item_info.dart';
import '../models/library_item.dart';
import '../models/snapshot_meta.dart';
import '../models/subproject_entry.dart';
import 'app_data_service.dart';
import 'snapshot_preview.dart';
import 'source_service.dart';
import 'subproject_service.dart';

/// 快照中记录的项目顶层文件条目（只有名称/大小/时间/是否目录，
/// 不存文件内容；用于快照模式下底部文件面板的只读展示）。
class SnapshotFileEntry {
  final String name;
  final int sizeInBytes;
  final DateTime modifiedTime;
  final bool isDir;

  const SnapshotFileEntry({
    required this.name,
    this.sizeInBytes = 0,
    required this.modifiedTime,
    this.isDir = false,
  });

  factory SnapshotFileEntry.fromJson(Map<String, dynamic> json) {
    return SnapshotFileEntry(
      name: json['name'] as String,
      sizeInBytes: json['size'] as int? ?? 0,
      modifiedTime:
          DateTime.tryParse(json['modified'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isDir: json['dir'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'size': sizeInBytes,
    'modified': modifiedTime.toIso8601String(),
    'dir': isDir,
  };
}

/// 加载快照后的内存数据：还原的树 + 每个项目的文件清单。
///
/// [itemFiles] 的键是**目录绝对路径**：每个项目的根目录（即 item.path），
/// 以及（格式版本 >= 2 时）项目内各层子目录。文件面板据此按"当前目录"查表，
/// 从而支持逐层下钻（见 FileBrowserPanel._getRawList）。
class SnapshotTree {
  final CategoryNode root;
  final Map<String, List<SnapshotFileEntry>> itemFiles;

  /// 每个项目的来源信息（tree.json item 节点内联的 `.source/` 数据：
  /// source.json 全文 + files/ 附件清单，键为 item.path）。
  /// 未记录来源的项目不在表中。见 [_collectSourceData]。
  final Map<String, Map<String, dynamic>> sourceData;

  /// tree.json 的格式版本。>= 2 表示记录了子目录内容（可下钻）；
  /// 旧快照为 1，只能浏览项目顶层。
  final int version;

  const SnapshotTree({
    required this.root,
    required this.itemFiles,
    this.sourceData = const {},
    this.version = 1,
  });
}

/// 编辑资源库组路径的结果状态。
enum SnapshotPathUpdateStatus { success, emptyPath, conflict, notFound }

class SnapshotPathUpdateResult {
  final SnapshotPathUpdateStatus status;

  /// 成功时为保存后的规范化路径。
  final String libraryPath;

  const SnapshotPathUpdateResult({
    required this.status,
    required this.libraryPath,
  });

  bool get isSuccess => status == SnapshotPathUpdateStatus.success;
}

/// 快照服务：负责快照的创建、加载、列表、重命名、删除、排序、分组路径管理，
/// 以及 CategoryNode/LibraryItem/DirectFile 与 tree.json 之间的序列化。
///
/// 存储布局（%APPDATA%/vivy_library/snapshot/）：
///   `<groupId>/`               资源库组目录（稳定 ID，不随资源库路径变化）
///     `index.json`             快照列表 + libraryPath
///     `preview_cache.json`     预览图复用索引 v2：记录源预览图指纹、预览规格
///                              与组共享产物文件名
///     `previews/`              组共享预览图（内容寻址：`<sha256>.<ext>`，
///                              同一资源库内相同产物只存一份）
///     `trees/`
///       `<时间戳id>.json`      完整 CategoryNode 树 + 项目文件清单
class SnapshotService {
  /// preview_cache.json 格式版本。若日后改变缓存结构加 1。
  static const int _previewCacheVersion = 2;

  /// 当前预览图处理规格。改变尺寸/质量/编码格式或编码器版本时更新此标识，
  /// 旧缓存条目自动失效并按新规格重新生成，旧快照仍引用旧产物不变。
  static const String currentPreviewSpec = 'jpeg-360-q80-v1';

  /// tree.json 格式版本：
  /// 1 = 只记录项目顶层文件（旧格式，快照模式下无法逐层下钻）
  /// 2 = 额外用 items[].dirs 记录各层级子目录内容（可逐层浏览）
  static const int treeVersionWithNested = 2;

  /// 子目录最大记录深度（相对项目根，项目根为 0）。
  /// 防止超深目录让 tree.json 体积与创建耗时失控：达到上限的目录仍会作为
  /// 目录条目被记录，只是不再展开其内容。
  static const int maxNestedDepth = 8;

  /// 迁移任务按组去重，避免并发 list/create 重复改写同一组。
  static final Map<String, Future<void>> _migrationInFlight = {};

  /// 快照根目录覆盖（仅测试用）：避免测试写入真实 %APPDATA%。
  static String? _rootOverride;

  @visibleForTesting
  static void setRootOverrideForTest(String? path) => _rootOverride = path;

  static String get snapshotRoot =>
      _rootOverride ??
      '${AppDataService.baseDir}${Platform.pathSeparator}snapshot';

  static final RegExp _windowsDriveRoot = RegExp(r'^[A-Za-z]:[\\/]$');

  /// 资源库路径的稳定短哈希（FNV-1a 双种子 64 位 hex，16 字符）。
  ///
  /// 仅用于优先命名新建的组目录与历史兼容；组归属以 index.json 的
  /// libraryPath 为准，目录名本身只是不透明 ID。
  static String hashFor(String libraryPath) {
    final norm = libraryPath.replaceAll('\\', '/').toLowerCase();
    return '${_fnv(norm, 0x811c9dc5)}${_fnv(norm, 0x01000193)}';
  }

  static String _fnv(String s, int seed) {
    var h = seed & 0xFFFFFFFF;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  /// 单条预览图/文件的短哈希（保留旧接口）。
  static String hashOf(String path) => hashFor(path);

  /// 预览产物字节的内容哈希（SHA-256，64 位 hex）。
  static String _hashBytes(List<int> bytes) => sha256.convert(bytes).toString();

  /// 清理待保存的资源库路径：去首尾空白、去掉末尾多余分隔符
  /// （保留 Windows 盘符根路径如 `D:\`）。
  static String cleanLibraryPath(String path) {
    var p = path.trim();
    if (p.isEmpty) return '';
    while (p.length > 1) {
      final last = p[p.length - 1];
      if (last != '/' && last != '\\') break;
      if (_windowsDriveRoot.hasMatch(p)) break;
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  /// 路径比较键：统一斜杠、忽略末尾分隔符与 Windows 大小写。
  static String _compareKey(String path) =>
      cleanLibraryPath(path).replaceAll('\\', '/').toLowerCase();

  static String _basename(String path) =>
      path.replaceAll('\\', '/').split('/').last;

  // ====================== 组目录辅助 ======================

  static String _groupDir(String groupId) =>
      '$snapshotRoot${Platform.pathSeparator}$groupId';

  static String _indexPathByGroup(String groupId) =>
      '${_groupDir(groupId)}${Platform.pathSeparator}index.json';

  static String _oldSnapshotDirByGroup(String groupId, String id) =>
      '${_groupDir(groupId)}${Platform.pathSeparator}$id';

  static String _oldTreePathByGroup(String groupId, String id) =>
      '${_oldSnapshotDirByGroup(groupId, id)}${Platform.pathSeparator}tree.json';

  static String _treesDir(String groupId) =>
      '${_groupDir(groupId)}${Platform.pathSeparator}trees';

  static String _treePathByGroup(String groupId, String id) =>
      '${_treesDir(groupId)}${Platform.pathSeparator}$id.json';

  static String _previewsDir(String groupId) =>
      '${_groupDir(groupId)}${Platform.pathSeparator}previews';

  static String _previewCachePathByGroup(String groupId) =>
      '${_groupDir(groupId)}${Platform.pathSeparator}preview_cache.json';

  /// 快照树文件所在路径：优先新格式 `trees/<id>.json`，
  /// 兼容尚未迁移的旧版 `<id>/tree.json`；都不存在返回 null。
  static String? _snapshotTreePathSync(String groupId, String id) {
    final treePath = _treePathByGroup(groupId, id);
    if (File(treePath).existsSync()) return treePath;
    final oldPath = _oldTreePathByGroup(groupId, id);
    if (File(oldPath).existsSync()) return oldPath;
    return null;
  }

  /// 读取一个组的 index.json（目录缺失/损坏返回 null）。
  /// 快照条目会自动带上 groupId，并把 sourcePath 统一为组级 libraryPath。
  static Future<_GroupIndex?> _readGroupIndex(String groupId) async {
    final file = File(_indexPathByGroup(groupId));
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      final rawLibraryPath = decoded['libraryPath'] as String? ?? '';
      final list = (decoded['snapshots'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((e) => SnapshotMeta.fromJson(e, groupId: groupId))
          .toList();
      final metas = <SnapshotMeta>[];
      for (final m in list) {
        if (_snapshotTreePathSync(groupId, m.id) == null) {
          continue;
        }
        if (rawLibraryPath.isNotEmpty && m.sourcePath != rawLibraryPath) {
          metas.add(m.copyWith(sourcePath: rawLibraryPath));
        } else {
          metas.add(m);
        }
      }
      final libraryPath = rawLibraryPath.isNotEmpty
          ? rawLibraryPath
          : (metas.isNotEmpty ? metas.first.sourcePath : '');
      return _GroupIndex(
        groupId: groupId,
        libraryPath: libraryPath,
        snapshots: metas,
      );
    } catch (_) {
      return null;
    }
  }

  /// 扫描快照根目录下的全部资源库组。
  static Future<List<_GroupIndex>> _readAllGroups() async {
    final root = Directory(snapshotRoot);
    if (!await root.exists()) return [];
    final result = <_GroupIndex>[];
    try {
      await for (final lib in root.list(followLinks: false)) {
        if (lib is! Directory) continue;
        final groupId = _basename(lib.path);
        final group = await _readGroupIndex(groupId);
        if (group != null) result.add(group);
      }
    } catch (_) {}
    return result;
  }

  static Future<void> _writeGroupIndex(
    String groupId,
    String libraryPath,
    List<SnapshotMeta> metas,
  ) async {
    await AppDataService.writeText(
      _indexPathByGroup(groupId),
      const JsonEncoder.withIndent('  ').convert({
        'libraryPath': libraryPath,
        'snapshots': metas.map((m) => m.toJson()).toList(),
      }),
    );
  }

  // ====================== 列表 ======================

  /// 某资源库的全部快照（顺序=组内拖拽排序）。
  ///
  /// 按 index.json 的 libraryPath 规范化比较查找所属组，不依赖目录名；
  /// 路径修改后仍能通过新路径找到原组。首次访问旧组时自动迁移旧预览图。
  static Future<List<SnapshotMeta>> listFor(String libraryPath) async {
    if (libraryPath.trim().isEmpty) return [];
    final key = _compareKey(libraryPath);
    final all = await _readAllGroups();
    final result = <SnapshotMeta>[];
    for (final g in all) {
      if (_compareKey(g.libraryPath) != key) continue;
      final migrated = await _migrateGroupIfNeeded(g);
      result.addAll(migrated.snapshots);
    }
    return result;
  }

  /// 全部资源库组（"管理所有快照"按资源库分组用）。
  /// 只返回至少有一份快照的组，按资源库路径排序。
  static Future<List<SnapshotGroup>> listGroups() async {
    final all = await _readAllGroups();
    final groups = <SnapshotGroup>[];
    for (final g in all) {
      if (g.snapshots.isEmpty) continue;
      final migrated = await _migrateGroupIfNeeded(g);
      if (migrated.snapshots.isEmpty) continue;
      groups.add(
        SnapshotGroup(
          id: migrated.groupId,
          libraryPath: migrated.libraryPath,
          snapshots: migrated.snapshots,
        ),
      );
    }
    groups.sort(
      (a, b) =>
          _compareKey(a.libraryPath).compareTo(_compareKey(b.libraryPath)),
    );
    return groups;
  }

  /// 全部资源库的所有快照（扁平列表，保留旧接口）。
  static Future<List<SnapshotMeta>> listAll() async {
    final groups = await listGroups();
    return [for (final g in groups) ...g.snapshots];
  }

  // ====================== 旧版快照一步到位迁移 ======================

  /// 检测该组是否仍是旧版布局（存在旧快照目录，或仍是 v1 预览缓存）。
  static Future<bool> _hasLegacyFormat(String groupId) async {
    final groupDir = Directory(_groupDir(groupId));
    if (!await groupDir.exists()) return false;
    try {
      await for (final entity in groupDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = _basename(entity.path);
        if (name == 'previews' || name == 'trees') continue;
        // 旧版快照目录：只要还留有 tree.json 就还需要迁移/清理。
        if (await File(
          '${entity.path}${Platform.pathSeparator}tree.json',
        ).exists()) {
          return true;
        }
      }
    } catch (_) {}
    final cacheFile = File(_previewCachePathByGroup(groupId));
    if (await cacheFile.exists()) {
      try {
        final decoded = jsonDecode(
          await cacheFile.readAsString(encoding: utf8),
        );
        if (decoded is Map && decoded['version'] == 1) return true;
      } catch (_) {}
    }
    return false;
  }

  /// 如果该组仍是旧版布局，则直接迁移到最终格式：
  /// - 旧 `<snapshotId>/tree.json` + 各自 previews/ → `trees/<id>.json` +
  ///   组共享 `previews/<sha256>.<ext>`；
  /// - 旧 preview_cache.json(v1) → v2；
  /// - 最后删除旧快照目录。迁移过程幂等，失败后下次访问可继续重试。
  static Future<_GroupIndex> _migrateGroupIfNeeded(_GroupIndex group) async {
    final groupId = group.groupId;
    if (!await _hasLegacyFormat(groupId)) return group;
    final inFlight = _migrationInFlight[groupId];
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {}
      return (await _readGroupIndex(groupId)) ?? group;
    }
    final completer = Completer<void>();
    _migrationInFlight[groupId] = completer.future;
    try {
      await _migrateLegacyGroup(group);
    } catch (_) {
      // 迁移失败不阻断快照列表查看，下次访问该组时重试。
    } finally {
      _migrationInFlight.remove(groupId);
      if (!completer.isCompleted) completer.complete();
    }
    return (await _readGroupIndex(groupId)) ?? group;
  }

  static Future<void> _migrateLegacyGroup(_GroupIndex group) async {
    final groupId = group.groupId;
    await Directory(_previewsDir(groupId)).create(recursive: true);
    await Directory(_treesDir(groupId)).create(recursive: true);

    // 1. 旧预览缓存 v1 → v2：必须先于删除旧快照目录完成。
    final existingV2 = await _readPreviewCache(groupId);
    final legacyCache = existingV2 == null
        ? await _readLegacyPreviewCache(groupId)
        : null;
    final newCacheItems = <String, _PreviewCacheEntry>{};
    if (existingV2 != null) newCacheItems.addAll(existingV2.items);
    var cacheNeedsWrite = false;
    if (legacyCache != null) {
      cacheNeedsWrite = true;
      final oldSnapDir = _oldSnapshotDirByGroup(
        groupId,
        legacyCache.snapshotId,
      );
      final sep = Platform.pathSeparator;
      for (final e in legacyCache.items.entries) {
        try {
          final rel = e.value.file.replaceAll('\\', '/').replaceAll('/', sep);
          final oldFile = File('$oldSnapDir$sep$rel');
          if (!await oldFile.exists()) continue;
          final sharedName = await _importFileToShared(groupId, oldFile);
          newCacheItems[e.key] = _PreviewCacheEntry(
            spec: currentPreviewSpec,
            size: e.value.size,
            mtimeMs: e.value.mtimeMs,
            file: sharedName,
          );
        } catch (_) {}
      }
    }

    // 2. 逐份快照把旧 tree.json 迁移到 trees/<id>.json，并重写预览引用。
    final legacyDirsToClean = <String>[];
    for (final meta in group.snapshots) {
      final newTreeFile = File(_treePathByGroup(groupId, meta.id));
      final oldSnapDir = _oldSnapshotDirByGroup(groupId, meta.id);
      final oldTreeFile = File(_oldTreePathByGroup(groupId, meta.id));
      try {
        if (await newTreeFile.exists()) {
          // 上次迁移已写入新树文件，只需清理残留旧目录
          if (await Directory(oldSnapDir).exists()) {
            legacyDirsToClean.add(oldSnapDir);
          }
          continue;
        }
        if (!await oldTreeFile.exists()) continue;
        final decoded =
            jsonDecode(await oldTreeFile.readAsString(encoding: utf8))
                as Map<String, dynamic>;
        final treeRaw = decoded['tree'];
        if (treeRaw is! Map<String, dynamic>) continue;
        await _migrateLegacyTreeRefs(groupId, oldSnapDir, treeRaw);
        await AppDataService.writeText(
          newTreeFile.path,
          const JsonEncoder.withIndent('  ').convert(decoded),
        );
        legacyDirsToClean.add(oldSnapDir);
      } catch (_) {
        // 保留该旧目录，下次访问重试
      }
    }

    // 3. 写回 v2 缓存（导入旧预览文件仍在清理旧目录之前完成）。
    if (cacheNeedsWrite) {
      try {
        await _writePreviewCache(groupId, newCacheItems);
      } catch (_) {}
    }

    // 4. 删除已迁移完成的旧快照目录（含旧 previews/）。
    for (final oldDir in legacyDirsToClean) {
      try {
        final dir = Directory(oldDir);
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 递归改写旧版树中每个 item 的 previewRef：旧文件从快照目录迁入组共享目录。
  static Future<void> _migrateLegacyTreeRefs(
    String groupId,
    String oldSnapDir,
    Map<String, dynamic> tree,
  ) async {
    final items = tree['items'];
    if (items is List) {
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        if (!raw.containsKey('previewRef')) continue;
        final ref = raw['previewRef'];
        if (ref is! String || ref.isEmpty) continue;
        final sep = Platform.pathSeparator;
        final rel = ref.replaceAll('\\', '/').replaceAll('/', sep);
        final oldFile = File('$oldSnapDir$sep$rel');
        try {
          if (await oldFile.exists()) {
            final sharedName = await _importFileToShared(groupId, oldFile);
            raw['previewRef'] = 'previews/$sharedName';
          } else {
            raw['previewRef'] = null;
          }
        } catch (_) {
          raw['previewRef'] = null;
        }
      }
    }
    final subDirs = tree['subDirs'];
    if (subDirs is List) {
      for (final s in subDirs) {
        if (s is Map<String, dynamic>) {
          await _migrateLegacyTreeRefs(groupId, oldSnapDir, s);
        }
      }
    }
  }

  /// 把已有预览文件按内容哈希导入组共享 previews/，返回共享文件名。
  static Future<String> _importFileToShared(
    String groupId,
    File oldFile,
  ) async {
    final bytes = await oldFile.readAsBytes();
    final ext = _extOf(oldFile.path);
    final sharedName = '${_hashBytes(bytes)}$ext';
    await _ensureSharedFile(groupId, bytes, sharedName);
    return sharedName;
  }

  /// 确保共享 previews/ 下存在指定内容文件；不存在时原子写入。
  static Future<void> _ensureSharedFile(
    String groupId,
    List<int> bytes,
    String sharedName,
  ) async {
    final previewsDir = _previewsDir(groupId);
    await Directory(previewsDir).create(recursive: true);
    final sep = Platform.pathSeparator;
    final dest = File('$previewsDir$sep$sharedName');
    if (await dest.exists()) return;
    final tmp = File(
      '$previewsDir$sep.tmp_import_${pid}_'
      '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 20)}',
    );
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(dest.path);
    } catch (_) {
      if (!await dest.exists()) rethrow;
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  // ====================== 创建 ======================

  static String _allocateGroupId(String sourcePath) {
    final base = hashFor(sourcePath);
    var candidate = base;
    var suffix = 2;
    while (Directory(_groupDir(candidate)).existsSync()) {
      candidate = '${base}_$suffix';
      suffix++;
    }
    return candidate;
  }

  /// 找到路径对应的已有组（并确保完成旧预览迁移）；没有则创建新组目录。
  static Future<_GroupIndex> _resolveOrCreateGroup(String sourcePath) async {
    final key = _compareKey(sourcePath);
    final all = await _readAllGroups();
    for (final g in all) {
      if (_compareKey(g.libraryPath) == key) {
        return await _migrateGroupIfNeeded(g);
      }
    }
    final groupId = _allocateGroupId(sourcePath);
    await Directory(_groupDir(groupId)).create(recursive: true);
    return _GroupIndex(
      groupId: groupId,
      libraryPath: sourcePath,
      snapshots: const [],
    );
  }

  /// 创建快照：序列化内存树 + 枚举项目文件 + 处理预览图。
  ///
  /// 预览图共享复用：源预览图的 (size+mtime) 指纹与预览规格匹配缓存，且组共享
  /// previews/ 里产物仍在时，直接引用已有文件（不复制、不重新编码）。未命中时
  /// 才重新处理，产物按内容哈希（SHA-256）命名，相同内容只存一份。
  ///
  /// [nestedFiles] 为真时递归记录项目内各子目录的文件清单（tree.json 写成
  /// 版本 2，快照模式下可逐层下钻）；为假时退回只记项目顶层的旧行为（版本 1）。
  ///
  /// [enumeratingMessage] 非空时，会在耗时最长的"枚举文件"阶段开始前先推一条
  /// 进度（约定：total <= 0 表示阶段提示，不含逐项进度），避免进度条长时间停在 0%。
  ///
  /// [onProgress] 进度回调（done/total/message），用于 UI 进度条。
  static Future<SnapshotMeta?> create({
    required String sourcePath,
    required CategoryNode root,
    required String name,
    required String note,
    required void Function(int done, int total, String message) onProgress,
    bool nestedFiles = true,
    String enumeratingMessage = '',
  }) async {
    try {
      final id = _timestampId();
      final group = await _resolveOrCreateGroup(sourcePath);
      final groupId = group.groupId;
      final libraryPath = group.libraryPath;
      final previewsDir = _previewsDir(groupId);
      final sep = Platform.pathSeparator;

      final items = root.allItems;

      // 0. 读取组级预览图复用索引（无索引/版本不符为 null）
      final prevCache = await _readPreviewCache(groupId);

      // 1. 枚举每个项目的文件（只记名称/大小/时间/是否目录）。
      //    nestedFiles 时递归记录子目录内容，供快照模式下逐层下钻。
      //    该阶段没有逐项进度，先推一条阶段提示。
      if (enumeratingMessage.isNotEmpty) {
        onProgress(0, 0, enumeratingMessage);
      }
      final itemFiles = await _collectItemFiles(items, nested: nestedFiles);

      // 1.5 收集每个项目 `.source/` 的来源数据（source.json 全文内联 +
      //     files/ 附件清单；不复制附件本体，控制快照体积）。
      final itemSource = await _collectSourceData(items);

      // 1.6 子项目是懒加载数据；创建快照时需要显式访问并序列化，
      //     否则快照里无法显示子项目。每个项目最多记录 16 个。
      final itemSubprojects = await _collectSubprojects(items);

      // 2. 处理预览图：命中缓存直接引用共享目录已有文件；
      //    未命中才处理并按产物内容哈希去重写入组共享 previews/。
      final previewItems = items.where((i) => i.previewPath != null).toList();
      final previewRefs = <String, String>{};
      final cacheItems = <String, _PreviewCacheEntry>{};
      final total = previewItems.length;
      var tmpCounter = 0;
      for (var i = 0; i < previewItems.length; i++) {
        final item = previewItems[i];
        final src = item.previewPath!;
        onProgress(i, total, item.info.title);

        // 源预览图指纹：文件缺失/非普通文件/出错时返回 null（不复用）
        final fp = await _statFingerprint(src);

        // 命中缓存：指纹一致、规格一致且共享产物仍在 → 直接引用，不复制不处理。
        String? fileName;
        final cached = prevCache?.items[src];
        if (fp != null &&
            cached != null &&
            cached.spec == currentPreviewSpec &&
            cached.size == fp.$1 &&
            cached.mtimeMs == fp.$2) {
          final cachedFile = File(
            '$previewsDir$sep${cached.file.replaceAll('/', sep)}',
          );
          if (await cachedFile.exists()) {
            fileName = cached.file;
          }
        }

        // 未命中 → 重新处理（输出到同目录临时文件，算内容哈希后原子改名）
        if (fileName == null) {
          await Directory(previewsDir).create(recursive: true);
          final token =
              '${pid}_${DateTime.now().microsecondsSinceEpoch}_${tmpCounter++}';
          String? tmpPath;
          String ext = '.jpg';
          final tmpJpg = '$previewsDir$sep.tmp_$token.jpg';
          final ok = await compute(processPreviewSync, PreviewJob(src, tmpJpg));
          if (ok) {
            tmpPath = tmpJpg;
          } else {
            try {
              final f = File(tmpJpg);
              if (await f.exists()) await f.delete();
            } catch (_) {}
            final srcExt = _extOf(src);
            final tmpFallback = '$previewsDir$sep.tmp_$token$srcExt';
            final copied = await compute(
              copyOriginalPreviewSync,
              PreviewJob(src, tmpFallback),
            );
            if (copied) {
              tmpPath = tmpFallback;
              ext = srcExt;
            }
          }
          if (tmpPath != null) {
            try {
              final bytes = await File(tmpPath).readAsBytes();
              final sharedName = '${_hashBytes(bytes)}$ext';
              final dest = '$previewsDir$sep$sharedName';
              if (await File(dest).exists()) {
                try {
                  await File(tmpPath).delete();
                } catch (_) {}
              } else {
                try {
                  await File(tmpPath).rename(dest);
                } catch (_) {
                  if (await File(dest).exists()) {
                    try {
                      await File(tmpPath).delete();
                    } catch (_) {}
                  } else {
                    // rename 失败时退回复制再删临时文件
                    await File(tmpPath).copy(dest);
                    try {
                      await File(tmpPath).delete();
                    } catch (_) {}
                  }
                }
              }
              if (await File(dest).exists()) fileName = sharedName;
            } catch (_) {
              try {
                final f = File(tmpPath);
                if (await f.exists()) await f.delete();
              } catch (_) {}
            }
          }
        }

        if (fileName != null) {
          previewRefs[item.path] = 'previews/$fileName';
          if (fp != null) {
            cacheItems[src] = _PreviewCacheEntry(
              spec: currentPreviewSpec,
              size: fp.$1,
              mtimeMs: fp.$2,
              file: fileName,
            );
          }
        }
      }

      // 3. 序列化树（版本号 = 2 表示带子目录清单，1 表示仅顶层）
      final treeJson = _treeToJson(
        root,
        previewRefs,
        itemFiles,
        itemSource,
        itemSubprojects,
      );
      await Directory(_treesDir(groupId)).create(recursive: true);
      await AppDataService.writeText(
        _treePathByGroup(groupId, id),
        const JsonEncoder.withIndent('  ').convert({
          'version': nestedFiles ? treeVersionWithNested : 1,
          'sourcePath': libraryPath,
          'tree': treeJson,
        }),
      );

      // 4. 统计快照逻辑大小（树文件 + 引用的共享预览文件，去重计一次）
      final sizeBytes = await _snapshotLogicalSize(
        groupId,
        id,
        previewRefs.values.toSet(),
      );

      // 5. 更新 index.json（追加到末尾）
      final meta = SnapshotMeta(
        id: id,
        name: name,
        note: note,
        sourcePath: libraryPath,
        groupId: groupId,
        createdAt: DateTime.now(),
        sizeBytes: sizeBytes,
      );
      final metas = [...group.snapshots, meta];
      await _writeGroupIndex(groupId, libraryPath, metas);

      // 6. 更新预览图复用索引（失败不影响快照本身）
      try {
        await _writePreviewCache(groupId, cacheItems);
      } catch (_) {}

      onProgress(total, total, '');
      return meta;
    } catch (_) {
      return null;
    }
  }

  static Future<int> _snapshotLogicalSize(
    String groupId,
    String snapshotId,
    Set<String> previewRefs,
  ) async {
    final sep = Platform.pathSeparator;
    var total = 0;
    try {
      final treeFile = File(_treePathByGroup(groupId, snapshotId));
      if (await treeFile.exists()) total += await treeFile.length();
    } catch (_) {}
    final groupDir = _groupDir(groupId);
    for (final ref in previewRefs) {
      try {
        final f = File('$groupDir$sep${ref.replaceAll('/', sep)}');
        if (await f.exists()) total += await f.length();
      } catch (_) {}
    }
    return total;
  }

  /// 时间戳快照 ID：yyyyMMdd_HHmmss_xx（xx 为随机后缀防同秒冲突）。
  static String _timestampId() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final base =
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final rand = Random().nextInt(1296); // 36*36
    return '${base}_${rand.toRadixString(36).padLeft(2, '0')}';
  }

  static String _extOf(String path) {
    final name = path.replaceAll('\\', '/').split('/').last;
    final dot = name.lastIndexOf('.');
    return dot >= 0 ? name.substring(dot).toLowerCase() : '';
  }

  // ====================== 预览图复用索引 ======================

  /// 读取某资源库组的预览图复用索引 v2。文件缺失/损坏/版本不符返回 null。
  static Future<_PreviewCache?> _readPreviewCache(String groupId) async {
    final file = File(_previewCachePathByGroup(groupId));
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      if (decoded['version'] != _previewCacheVersion) return null;
      final items = <String, _PreviewCacheEntry>{};
      final raw = decoded['items'] as Map<String, dynamic>? ?? const {};
      raw.forEach((src, v) {
        final m = v as Map<String, dynamic>?;
        if (m == null) return;
        final size = m['size'] as int?;
        final mtime = m['mtime'] as int?;
        final file = m['file'] as String?;
        final spec = m['spec'] as String?;
        if (size != null &&
            mtime != null &&
            file != null &&
            file.isNotEmpty &&
            spec != null &&
            spec.isNotEmpty) {
          items[src] = _PreviewCacheEntry(
            spec: spec,
            size: size,
            mtimeMs: mtime,
            file: file,
          );
        }
      });
      return _PreviewCache(items: items);
    } catch (_) {
      return null;
    }
  }

  /// 读取旧版 v1 preview_cache.json（用于迁移转换）。
  static Future<_LegacyPreviewCache?> _readLegacyPreviewCache(
    String groupId,
  ) async {
    final file = File(_previewCachePathByGroup(groupId));
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      if (decoded['version'] != 1) return null;
      final snapId = decoded['snapshotId'] as String? ?? '';
      if (snapId.isEmpty) return null;
      final items = <String, _LegacyPreviewCacheEntry>{};
      final raw = decoded['items'] as Map<String, dynamic>? ?? const {};
      raw.forEach((src, v) {
        final m = v as Map<String, dynamic>?;
        if (m == null) return;
        final size = m['size'] as int?;
        final mtime = m['mtime'] as int?;
        final file = m['file'] as String?;
        if (size != null && mtime != null && file != null && file.isNotEmpty) {
          items[src] = _LegacyPreviewCacheEntry(
            size: size,
            mtimeMs: mtime,
            file: file,
          );
        }
      });
      return _LegacyPreviewCache(snapshotId: snapId, items: items);
    } catch (_) {
      return null;
    }
  }

  /// 覆写某资源库组的预览图复用索引 v2。
  static Future<void> _writePreviewCache(
    String groupId,
    Map<String, _PreviewCacheEntry> items,
  ) async {
    await AppDataService.writeText(
      _previewCachePathByGroup(groupId),
      const JsonEncoder.withIndent('  ').convert({
        'version': _previewCacheVersion,
        'items': {for (final e in items.entries) e.key: e.value.toJson()},
      }),
    );
  }

  /// 读取源预览图指纹 (size, mtime毫秒)。文件缺失/非普通文件/出错返回 null。
  static Future<(int, int)?> _statFingerprint(String path) async {
    try {
      final st = await File(path).stat();
      if (st.type != FileSystemEntityType.file) return null;
      return (st.size, st.modified.millisecondsSinceEpoch);
    } catch (_) {
      return null;
    }
  }

  /// 有界并发枚举项目文件；[nested] 为 true 时递归记录子目录内容。
  static Future<Map<String, _ItemFileListing>> _collectItemFiles(
    List<LibraryItem> items, {
    required bool nested,
  }) async {
    final result = <String, _ItemFileListing>{};
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= items.length) return;
        final item = items[i];
        final top = <SnapshotFileEntry>[];
        final subDirs = <String, List<SnapshotFileEntry>>{};
        await _collectDir(Directory(item.path), top, subDirs, '', nested, 0);
        top.sort((a, b) => a.name.compareTo(b.name));
        for (final list in subDirs.values) {
          list.sort((a, b) => a.name.compareTo(b.name));
        }
        result[item.path] = _ItemFileListing(top: top, subDirs: subDirs);
      }
    }

    final count = items.isEmpty ? 0 : 16.clamp(1, items.length);
    await Future.wait(List.generate(count, (_) => worker()));
    return result;
  }

  /// 收集每个项目的子项目元数据（有界并发，键为 item.path）。
  /// 子项目本身是懒加载数据，快照创建时需要显式扫描并写入 tree.json。
  static Future<Map<String, SubprojectScanResult>> _collectSubprojects(
    List<LibraryItem> items,
  ) async {
    final result = <String, SubprojectScanResult>{};
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= items.length) return;
        final item = items[i];
        try {
          result[item.path] = await SubprojectService.scan(item.path);
        } catch (_) {
          result[item.path] = SubprojectScanResult.empty;
        }
      }
    }

    final count = items.isEmpty ? 0 : 16.clamp(1, items.length);
    await Future.wait(List.generate(count, (_) => worker()));
    return result;
  }

  /// 收集每个项目 `.source/` 的来源数据（有界并发，键为 item.path）：
  /// - source.json 全文内联（解析为 map，供快照模式只读查看条目）；
  /// - `attachments`: files/ 附件清单（name/size/modified）——只记清单
  ///   不复制文件本体，快照体积不受附件影响；
  /// 无 `.source/` 的项目不进表。
  static Future<Map<String, Map<String, dynamic>>> _collectSourceData(
    List<LibraryItem> items,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= items.length) return;
        final item = items[i];
        final sep = Platform.pathSeparator;
        final sourceDir = '${item.path}$sep${SourceService.sourceDirName}';
        final jsonFile = File('$sourceDir$sep${SourceService.fileName}');
        Map<String, dynamic>? bundle;
        if (await jsonFile.exists()) {
          try {
            final decoded = jsonDecode(
              await jsonFile.readAsString(encoding: utf8),
            );
            if (decoded is Map<String, dynamic>) bundle = decoded;
          } catch (_) {}
        }
        final filesDir = Directory(
          '$sourceDir$sep${SourceService.filesDirName}',
        );
        final attachments = <Map<String, dynamic>>[];
        if (await filesDir.exists()) {
          try {
            await for (final e in filesDir.list(
              recursive: true,
              followLinks: false,
            )) {
              if (e is! File) continue;
              try {
                final stat = await e.stat();
                attachments.add({
                  'name': e.path
                      .substring(filesDir.path.length + 1)
                      .replaceAll('\\', '/'),
                  'size': stat.size,
                  'modified': stat.modified.toIso8601String(),
                });
              } catch (_) {}
            }
          } catch (_) {}
        }
        if (bundle == null && attachments.isEmpty) continue;
        result[item.path] = {...?bundle, 'attachments': attachments};
      }
    }

    final count = items.isEmpty ? 0 : 16.clamp(1, items.length);
    await Future.wait(List.generate(count, (_) => worker()));
    return result;
  }

  /// 枚举 [dir] 下的条目：本层结果追加到 [out]；当 [nested] 为真且未达深度上限时，
  /// 递归把各子目录内容写入 [subDirs]（键为相对项目根目录的路径；[rel] 为空表示
  /// 项目根自身，故项目根不进入 [subDirs]）。
  ///
  /// 不跟随目录链接（防 junction 成环），跳过点号开头的隐藏项，逐目录容错。
  static Future<void> _collectDir(
    Directory dir,
    List<SnapshotFileEntry> out,
    Map<String, List<SnapshotFileEntry>> subDirs,
    String rel,
    bool nested,
    int depth,
  ) async {
    final pending = <MapEntry<String, Directory>>[];
    try {
      if (!await dir.exists()) return;
      await for (final e in dir.list(followLinks: false)) {
        final name = e.path.replaceAll('\\', '/').split('/').last;
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          // 目录也记真实 mtime（stat 失败才退回当前时间）
          var modified = DateTime.now();
          try {
            modified = (await e.stat()).modified;
          } catch (_) {}
          out.add(
            SnapshotFileEntry(name: name, modifiedTime: modified, isDir: true),
          );
          if (nested && depth < maxNestedDepth) {
            pending.add(MapEntry(rel.isEmpty ? name : '$rel/$name', e));
          }
        } else if (e is File) {
          try {
            final stat = await e.stat();
            out.add(
              SnapshotFileEntry(
                name: name,
                sizeInBytes: stat.size,
                modifiedTime: stat.modified,
              ),
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
    // 本层列举完成后再递归，避免在 await for 里嵌套等待
    for (final entry in pending) {
      final list = <SnapshotFileEntry>[];
      await _collectDir(
        entry.value,
        list,
        subDirs,
        entry.key,
        nested,
        depth + 1,
      );
      subDirs[entry.key] = list;
    }
  }

  // ====================== 加载 ======================

  static Future<String> _resolveGroupId(SnapshotMeta meta) async {
    if (meta.groupId.isNotEmpty) return meta.groupId;
    try {
      final key = _compareKey(meta.sourcePath);
      final all = await _readAllGroups();
      for (final g in all) {
        if (_compareKey(g.libraryPath) == key) return g.groupId;
      }
    } catch (_) {}
    return hashFor(meta.sourcePath);
  }

  /// 加载快照：反序列化树，并把 previewRef 重写为组共享 previews/ 下的绝对路径。
  static Future<SnapshotTree?> load(SnapshotMeta meta) async {
    final groupId = await _resolveGroupId(meta);
    final file = File(_treePathByGroup(groupId, meta.id));
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      final treeRaw = decoded['tree'];
      if (treeRaw is! Map<String, dynamic>) return null;
      return _treeFromJson(
        treeRaw,
        _groupDir(groupId),
        // 旧快照没有 version 字段，按 1 处理（只能浏览项目顶层）
        version: decoded['version'] as int? ?? 1,
      );
    } catch (_) {
      return null;
    }
  }

  // ====================== 重命名 / 删除 / 排序 ======================

  static Future<bool> rename(
    String groupId,
    String id,
    String newName,
    String newNote,
  ) async {
    final group = await _readGroupIndex(groupId);
    if (group == null) return false;
    final metas = [...group.snapshots];
    final idx = metas.indexWhere((m) => m.id == id);
    if (idx == -1) return false;
    metas[idx] = metas[idx].copyWith(name: newName, note: newNote);
    await _writeGroupIndex(groupId, group.libraryPath, metas);
    return true;
  }

  static Future<bool> delete(String groupId, String id) async {
    final group = await _readGroupIndex(groupId);
    if (group == null) return false;
    final treeFile = File(_treePathByGroup(groupId, id));
    if (await treeFile.exists()) {
      try {
        await treeFile.delete();
      } catch (_) {
        return false;
      }
    }
    final metas = group.snapshots.where((m) => m.id != id).toList();
    await _writeGroupIndex(groupId, group.libraryPath, metas);
    // 回收组共享 previews/ 中不再被任何快照引用的文件，并清理失效缓存条目。
    await _gcUnreferencedPreviews(groupId);
    return true;
  }

  static Future<void> reorder(String groupId, List<String> orderedIds) async {
    final group = await _readGroupIndex(groupId);
    if (group == null) return;
    final byId = {for (final m in group.snapshots) m.id: m};
    final ordered = <SnapshotMeta>[];
    for (final id in orderedIds) {
      final m = byId[id];
      if (m != null) ordered.add(m);
    }
    // 兜底：列表外的快照（理论上不存在）追加到末尾
    for (final m in group.snapshots) {
      if (!orderedIds.contains(m.id)) ordered.add(m);
    }
    await _writeGroupIndex(groupId, group.libraryPath, ordered);
  }

  /// 编辑某个资源库组的资源库路径。
  ///
  /// 只更新组 index.json 的 libraryPath 与各快照 sourcePath，不改组目录名
  /// （目录名是稳定 ID）。如果新路径已被另一个组使用则拒绝并返回 conflict。
  static Future<SnapshotPathUpdateResult> setGroupLibraryPath(
    String groupId,
    String newPath,
  ) async {
    final cleaned = cleanLibraryPath(newPath);
    if (cleaned.isEmpty) {
      return const SnapshotPathUpdateResult(
        status: SnapshotPathUpdateStatus.emptyPath,
        libraryPath: '',
      );
    }
    final group = await _readGroupIndex(groupId);
    if (group == null) {
      return SnapshotPathUpdateResult(
        status: SnapshotPathUpdateStatus.notFound,
        libraryPath: cleaned,
      );
    }
    final key = _compareKey(cleaned);
    final all = await _readAllGroups();
    for (final g in all) {
      if (g.groupId == groupId) continue;
      if (_compareKey(g.libraryPath) == key) {
        return SnapshotPathUpdateResult(
          status: SnapshotPathUpdateStatus.conflict,
          libraryPath: cleaned,
        );
      }
    }
    final metas = [
      for (final m in group.snapshots) m.copyWith(sourcePath: cleaned),
    ];
    await _writeGroupIndex(groupId, cleaned, metas);
    return SnapshotPathUpdateResult(
      status: SnapshotPathUpdateStatus.success,
      libraryPath: cleaned,
    );
  }

  /// 扫描该组全部 `trees/*.json`，删除共享 previews/ 中无人引用的文件，
  /// 同时清理缓存中已不存在的产物条目。
  static Future<void> _gcUnreferencedPreviews(String groupId) async {
    final previewsDir = Directory(_previewsDir(groupId));
    if (!await previewsDir.exists()) return;
    final referenced = <String>{};
    final treesDir = Directory(_treesDir(groupId));
    try {
      if (await treesDir.exists()) {
        await for (final entity in treesDir.list(followLinks: false)) {
          if (entity is! File || !entity.path.endsWith('.json')) continue;
          try {
            final decoded =
                jsonDecode(await entity.readAsString(encoding: utf8))
                    as Map<String, dynamic>;
            _collectPreviewRefs(decoded['tree'], referenced);
          } catch (_) {}
        }
      }
    } catch (_) {}

    try {
      await for (final entity in previewsDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = _basename(entity.path);
        // 跳过迁移/创建过程中的临时文件
        if (name.startsWith('.tmp_')) continue;
        if (referenced.contains(name)) continue;
        try {
          await entity.delete();
        } catch (_) {}
      }
    } catch (_) {}

    final cache = await _readPreviewCache(groupId);
    if (cache != null) {
      final kept = <String, _PreviewCacheEntry>{};
      var changed = false;
      for (final e in cache.items.entries) {
        final f = File(
          '${previewsDir.path}${Platform.pathSeparator}'
          '${e.value.file.replaceAll('/', Platform.pathSeparator)}',
        );
        if (await f.exists()) {
          kept[e.key] = e.value;
        } else {
          changed = true;
        }
      }
      if (changed) {
        try {
          await _writePreviewCache(groupId, kept);
        } catch (_) {}
      }
    }
  }

  static void _collectPreviewRefs(dynamic node, Set<String> out) {
    if (node is! Map<String, dynamic>) return;
    final items = node['items'];
    if (items is List) {
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final ref = raw['previewRef'];
        if (ref is String && ref.startsWith('previews/')) {
          out.add(ref.substring('previews/'.length));
        }
      }
    }
    final subDirs = node['subDirs'];
    if (subDirs is List) {
      for (final s in subDirs) {
        _collectPreviewRefs(s, out);
      }
    }
  }

  // ====================== 序列化 ======================

  static Map<String, dynamic> _treeToJson(
    CategoryNode root,
    Map<String, String> previewRefs,
    Map<String, _ItemFileListing> itemFiles,
    Map<String, Map<String, dynamic>> itemSource,
    Map<String, SubprojectScanResult> itemSubprojects,
  ) {
    return _nodeToJson(
      root,
      previewRefs,
      itemFiles,
      itemSource,
      itemSubprojects,
    );
  }

  static Map<String, dynamic> _nodeToJson(
    CategoryNode node,
    Map<String, String> previewRefs,
    Map<String, _ItemFileListing> itemFiles,
    Map<String, Map<String, dynamic>> itemSource,
    Map<String, SubprojectScanResult> itemSubprojects,
  ) {
    return {
      'path': node.path,
      'name': node.name,
      'info': node.info?.toJson(),
      'subDirs': [
        for (final s in node.subDirs)
          _nodeToJson(s, previewRefs, itemFiles, itemSource, itemSubprojects),
      ],
      'items': [
        for (final i in node.items)
          {
            'path': i.path,
            'category': i.category,
            'categoryPath': i.categoryPath,
            'folderName': i.folderName,
            'info': i.info.toJson(),
            'sizeInBytes': i.sizeInBytes,
            'modifiedTime': i.modifiedTime.toIso8601String(),
            'previewRef': previewRefs[i.path],
            'files': [
              for (final f
                  in itemFiles[i.path]?.top ?? const <SnapshotFileEntry>[])
                f.toJson(),
            ],
            // 子目录清单（仅 nestedFiles 创建的快照非空）：
            // 键为相对项目根的目录路径，如 'sub'、'sub/deep'。
            // 只做加法：旧版本 App 读本文件时忽略本字段，仍能显示顶层。
            if ((itemFiles[i.path]?.subDirs.isNotEmpty) ?? false)
              'dirs': {
                for (final e in itemFiles[i.path]!.subDirs.entries)
                  e.key: [for (final f in e.value) f.toJson()],
              },
            // 来源信息内联（source.json 全文 + files/ 附件清单）。
            // 同为只做加法的可选字段：旧版本 App 忽略，新版本 App 读
            // 旧快照时无此字段 → 来源入口不显示。
            if (itemSource.containsKey(i.path)) 'source': itemSource[i.path],
            // 子项目懒加载结果：快照创建时显式扫描并序列化。
            if ((itemSubprojects[i.path]?.entries.isNotEmpty) ?? false)
              'subprojects': [
                for (final s in itemSubprojects[i.path]!.entries) s.toJson(),
              ],
            if (itemSubprojects[i.path]?.truncated ?? false)
              'subprojectsTruncated': true,
          },
      ],
      'files': [
        for (final f in node.files)
          {
            'name': f.name,
            'size': f.sizeInBytes,
            'modified': f.modifiedTime.toIso8601String(),
          },
      ],
    };
  }

  static SnapshotTree _treeFromJson(
    Map<String, dynamic> json,
    String groupDir, {
    int version = 1,
  }) {
    final itemFiles = <String, List<SnapshotFileEntry>>{};
    final sourceData = <String, Map<String, dynamic>>{};
    final root = _nodeFromJson(json, groupDir, itemFiles, sourceData);
    return SnapshotTree(
      root: root,
      itemFiles: itemFiles,
      sourceData: sourceData,
      version: version,
    );
  }

  static CategoryNode _nodeFromJson(
    Map<String, dynamic> json,
    String groupDir,
    Map<String, List<SnapshotFileEntry>> itemFiles,
    Map<String, Map<String, dynamic>> sourceData,
  ) {
    final infoRaw = json['info'];
    final items = <LibraryItem>[];
    for (final i in (json['items'] as List<dynamic>? ?? [])) {
      final m = i as Map<String, dynamic>;
      final itemPath = m['path'] as String;
      final ref = m['previewRef'] as String?;
      final item = LibraryItem(
        category: m['category'] as String,
        categoryPath: m['categoryPath'] as String,
        folderName: m['folderName'] as String,
        path: itemPath,
        info: ItemInfo.fromJson(
          m['info'] as Map<String, dynamic>,
          ItemInfo.hardcodedDefaults,
        ),
        previewPath: ref == null
            ? null
            : '$groupDir${Platform.pathSeparator}${ref.replaceAll('/', Platform.pathSeparator)}',
        sizeInBytes: m['sizeInBytes'] as int? ?? 0,
        modifiedTime:
            DateTime.tryParse(m['modifiedTime'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        subprojects: [
          for (final raw in (m['subprojects'] as List<dynamic>? ?? const []))
            if (raw is Map<String, dynamic>)
              SubprojectEntry.fromJson(raw, parentPath: itemPath),
        ],
        subprojectsTruncated: m['subprojectsTruncated'] == true,
      );
      items.add(item);
      final files = <SnapshotFileEntry>[];
      for (final f in (m['files'] as List<dynamic>? ?? [])) {
        files.add(SnapshotFileEntry.fromJson(f as Map<String, dynamic>));
      }
      itemFiles[item.path] = files;

      // 来源信息内联（创建时有 .source/ 的项目才有此字段）。
      final srcRaw = m['source'];
      if (srcRaw is Map<String, dynamic>) {
        sourceData[item.path] = srcRaw;
      }

      // 子目录清单（版本 2+）：展开成"绝对目录路径 -> 条目"并入同一张表，
      // 使文件面板可以像普通目录一样按当前目录直接查表（无需识别快照结构）。
      final dirsRaw = m['dirs'] as Map<String, dynamic>?;
      if (dirsRaw != null) {
        final sep = Platform.pathSeparator;
        for (final entry in dirsRaw.entries) {
          final list = <SnapshotFileEntry>[];
          for (final f in (entry.value as List<dynamic>? ?? [])) {
            list.add(SnapshotFileEntry.fromJson(f as Map<String, dynamic>));
          }
          final rel = entry.key.replaceAll('/', sep).replaceAll('\\', sep);
          itemFiles['${item.path}$sep$rel'] = list;
        }
      }
    }
    final nodePath = json['path'] as String;
    final files = <DirectFile>[];
    for (final f in (json['files'] as List<dynamic>? ?? [])) {
      final m = f as Map<String, dynamic>;
      files.add(
        DirectFile(
          path: '$nodePath${Platform.pathSeparator}${m['name']}',
          name: m['name'] as String,
          sizeInBytes: m['size'] as int? ?? 0,
          modifiedTime:
              DateTime.tryParse(m['modified'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
        ),
      );
    }
    return CategoryNode(
      path: nodePath,
      name: json['name'] as String,
      info: infoRaw == null
          ? null
          : ItemInfo.fromJson(
              infoRaw as Map<String, dynamic>,
              ItemInfo.hardcodedDefaults,
            ),
      subDirs: [
        for (final s in (json['subDirs'] as List<dynamic>? ?? []))
          _nodeFromJson(
            s as Map<String, dynamic>,
            groupDir,
            itemFiles,
            sourceData,
          ),
      ],
      items: items,
      files: files,
    );
  }
}

/// 一个组目录的 index.json 解析结果。
class _GroupIndex {
  final String groupId;
  final String libraryPath;
  final List<SnapshotMeta> snapshots;

  const _GroupIndex({
    required this.groupId,
    required this.libraryPath,
    required this.snapshots,
  });
}

/// 一个项目枚举出的文件清单。
///
/// [top] 为项目顶层条目（对应 tree.json 里 items[].files）；
/// [subDirs] 为项目内各子目录内容，键是**相对项目根目录**的目录路径
/// （如 'sub'、'sub/deep'），项目根自身不在此表内。未开启 nested 时恒为空。
class _ItemFileListing {
  final List<SnapshotFileEntry> top;
  final Map<String, List<SnapshotFileEntry>> subDirs;

  const _ItemFileListing({required this.top, required this.subDirs});

  bool get hasSubDirs => subDirs.isNotEmpty;
}

/// preview_cache.json(v2) 中单条记录：源预览图 fingerprint、生成它的预览规格
/// 与组共享 previews/ 中的产物文件名。
class _PreviewCacheEntry {
  final String spec;
  final int size;
  final int mtimeMs;
  final String file; // 共享 previews/ 下的文件名（如 <sha256>.jpg）

  const _PreviewCacheEntry({
    required this.spec,
    required this.size,
    required this.mtimeMs,
    required this.file,
  });

  Map<String, dynamic> toJson() => {
    'spec': spec,
    'size': size,
    'mtime': mtimeMs,
    'file': file,
  };
}

/// preview_cache.json(v2) 的解析结果。
class _PreviewCache {
  final Map<String, _PreviewCacheEntry> items; // key = 源预览图绝对路径
  const _PreviewCache({required this.items});
}

/// preview_cache.json(v1) 中单条记录（仅迁移读取用）。
class _LegacyPreviewCacheEntry {
  final int size;
  final int mtimeMs;
  final String file;
  const _LegacyPreviewCacheEntry({
    required this.size,
    required this.mtimeMs,
    required this.file,
  });
}

/// preview_cache.json(v1) 的解析结果（仅迁移读取用）。
class _LegacyPreviewCache {
  final String snapshotId;
  final Map<String, _LegacyPreviewCacheEntry> items;
  const _LegacyPreviewCache({required this.snapshotId, required this.items});
}
