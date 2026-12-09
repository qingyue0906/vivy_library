import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

/// 快照服务：负责快照的创建、加载、列表、重命名、删除、排序，
/// 以及 CategoryNode/LibraryItem/DirectFile 与 tree.json 之间的序列化。
///
/// 存储布局（%APPDATA%/vivy_library/snapshot/）：
///   <库路径hash>/
///     index.json                快照列表（数组顺序=拖拽顺序，单一事实来源）
///     preview_cache.json        预览图复用索引：记录"最新快照里各源预览图
///                               的 size/mtime 指纹与产物路径"，供下次创建时
///                               复用未变化的预览图（加速增量创建）
///     <时间戳id>/
///       tree.json               完整 CategoryNode 树 + 项目文件清单
///       previews/               压缩预览图（文件名=原路径hash）
class SnapshotService {
  /// preview_cache.json 格式版本。若日后改变预览图处理参数（尺寸/质量等），
  /// 加 1 即可让旧索引整体失效、强制全量重处理一次。
  static const int _previewCacheVersion = 1;

  /// tree.json 格式版本：
  /// 1 = 只记录项目顶层文件（旧格式，快照模式下无法逐层下钻）
  /// 2 = 额外用 items[].dirs 记录各层级子目录内容（可逐层浏览）
  static const int treeVersionWithNested = 2;

  /// 子目录最大记录深度（相对项目根，项目根为 0）。
  /// 防止超深目录让 tree.json 体积与创建耗时失控：达到上限的目录仍会作为
  /// 目录条目被记录，只是不再展开其内容。
  static const int maxNestedDepth = 8;

  /// 快照根目录覆盖（仅测试用）：避免测试写入真实 %APPDATA%。
  static String? _rootOverride;

  @visibleForTesting
  static void setRootOverrideForTest(String? path) => _rootOverride = path;

  static String get snapshotRoot =>
      _rootOverride ??
      '${AppDataService.baseDir}${Platform.pathSeparator}snapshot';

  /// 资源库路径的稳定短哈希（FNV-1a 双种子 64 位 hex，16 字符）。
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

  /// 单条预览图/文件的短哈希（用于 previews/ 文件名去重）。
  static String hashOf(String path) => hashFor(path);

  /// 库目录路径（不存在则返回 null）。
  static String? _libDir(String libraryPath) {
    final dir = '$snapshotRoot${Platform.pathSeparator}${hashFor(libraryPath)}';
    return dir;
  }

  static String _indexPath(String libraryPath) {
    final dir = _libDir(libraryPath)!;
    return '$dir${Platform.pathSeparator}index.json';
  }

  static String _snapshotDir(String libraryPath, String id) {
    final dir = _libDir(libraryPath)!;
    return '$dir${Platform.pathSeparator}$id';
  }

  static String _treePath(String libraryPath, String id) {
    return '${_snapshotDir(libraryPath, id)}${Platform.pathSeparator}tree.json';
  }

  // ====================== 列表 ======================

  /// 某资源库的全部快照（顺序=拖拽排序）。目录缺失的条目自动剔除。
  static Future<List<SnapshotMeta>> listFor(String libraryPath) async {
    final indexPath = _indexPath(libraryPath);
    final file = File(indexPath);
    if (!await file.exists()) return [];
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      final list = (decoded['snapshots'] as List<dynamic>? ?? [])
          .map((e) => SnapshotMeta.fromJson(e as Map<String, dynamic>))
          .toList();
      return list
          .where((m) => Directory(_snapshotDir(libraryPath, m.id)).existsSync())
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// 全部资源库的所有快照（"管理所有快照"用）。
  static Future<List<SnapshotMeta>> listAll() async {
    final root = Directory(snapshotRoot);
    if (!await root.exists()) return [];
    final result = <SnapshotMeta>[];
    await for (final lib in root.list()) {
      if (lib is! Directory) continue;
      try {
        final indexPath = '${lib.path}${Platform.pathSeparator}index.json';
        final file = File(indexPath);
        if (!await file.exists()) continue;
        final decoded =
            jsonDecode(await file.readAsString(encoding: utf8))
                as Map<String, dynamic>;
        final list = (decoded['snapshots'] as List<dynamic>? ?? [])
            .map((e) => SnapshotMeta.fromJson(e as Map<String, dynamic>))
            .toList();
        for (final m in list) {
          if (Directory(_snapshotDir(m.sourcePath, m.id)).existsSync()) {
            result.add(m);
          }
        }
      } catch (_) {}
    }
    return result;
  }

  static Future<void> _writeIndex(
    String libraryPath,
    List<SnapshotMeta> metas,
  ) async {
    await AppDataService.writeText(
      _indexPath(libraryPath),
      const JsonEncoder.withIndent('  ').convert({
        'libraryPath': libraryPath,
        'snapshots': metas.map((m) => m.toJson()).toList(),
      }),
    );
  }

  // ====================== 创建 ======================

  /// 创建快照：序列化内存树 + 枚举项目文件 + 处理预览图。
  ///
  /// 预览图增量复用：源预览图的 (size+mtime) 指纹与 preview_cache.json 中
  /// 记录一致时，直接复制上次快照里的现成产物（不重新解码编码）；创建成功后
  /// 把本次各预览图的指纹与产物路径回写进索引，并指向本次快照。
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
      final snapDir = _snapshotDir(sourcePath, id);
      final previewsDir = '$snapDir${Platform.pathSeparator}previews';

      final items = root.allItems;

      // 0. 读取上一次快照留下的预览图复用索引（无索引/版本不符为 null）
      final prevCache = await _readPreviewCache(sourcePath);
      final prevSnapDir = prevCache == null
          ? null
          : _snapshotDir(sourcePath, prevCache.snapshotId);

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

      // 2. 处理预览图：源预览图自上次处理后未变（size+mtime 指纹一致）
      //    的项目直接复制上次快照里的现成产物，不再解码重编码；
      //    否则短边360 JPEG q80，失败复制原图。
      await Directory(snapDir).create(recursive: true);
      await Directory(previewsDir).create(recursive: true);
      final previewItems = items.where((i) => i.previewPath != null).toList();
      final previewRefs = <String, String>{};
      final cacheItems = <String, _PreviewCacheEntry>{};
      final total = previewItems.length;
      for (var i = 0; i < previewItems.length; i++) {
        final item = previewItems[i];
        final src = item.previewPath!;
        final hash = hashOf(src);
        final ext = _extOf(src);
        onProgress(i, total, item.info.title);

        // 源预览图指纹：文件缺失/非普通文件/出错时返回 null（不复用）
        final fp = await _statFingerprint(src);

        // 尝试复用：指纹一致且上次快照里的产物文件仍在，则复制过去
        String? rel;
        if (fp != null && prevSnapDir != null) {
          final entry = prevCache!.items[src];
          if (entry != null && entry.size == fp.$1 && entry.mtimeMs == fp.$2) {
            final prevFile = File(
              '$prevSnapDir${Platform.pathSeparator}'
              '${entry.file.replaceAll('/', Platform.pathSeparator)}',
            );
            if (await prevFile.exists()) {
              final destName = entry.file.split('/').last;
              try {
                await prevFile.copy(
                  '$previewsDir${Platform.pathSeparator}$destName',
                );
                rel = entry.file;
              } catch (_) {
                // 复制失败（如磁盘问题）→ 走下方重新处理
              }
            }
          }
        }

        // 未命中复用 → 重新处理（与旧行为一致）
        if (rel == null) {
          final jpgPath = '$previewsDir${Platform.pathSeparator}$hash.jpg';
          final ok = await compute(
            processPreviewSync,
            PreviewJob(src, jpgPath),
          );
          if (ok) {
            rel = 'previews/$hash.jpg';
          } else {
            final fallbackPath =
                '$previewsDir${Platform.pathSeparator}$hash$ext';
            final copied = await compute(
              copyOriginalPreviewSync,
              PreviewJob(src, fallbackPath),
            );
            if (copied) {
              rel = 'previews/$hash$ext';
            }
          }
        }

        if (rel != null) {
          previewRefs[item.path] = rel;
          if (fp != null) {
            cacheItems[src] = _PreviewCacheEntry(
              size: fp.$1,
              mtimeMs: fp.$2,
              file: rel,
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
      await AppDataService.writeText(
        _treePath(sourcePath, id),
        const JsonEncoder.withIndent('  ').convert({
          'version': nestedFiles ? treeVersionWithNested : 1,
          'sourcePath': sourcePath,
          'tree': treeJson,
        }),
      );

      // 4. 统计快照总大小（tree.json + previews）
      final sizeBytes = await _dirSize(snapDir);

      // 5. 更新 index.json（追加到末尾）
      final meta = SnapshotMeta(
        id: id,
        name: name,
        note: note,
        sourcePath: sourcePath,
        createdAt: DateTime.now(),
        sizeBytes: sizeBytes,
      );
      final metas = await listFor(sourcePath);
      metas.add(meta);
      await _writeIndex(sourcePath, metas);

      // 6. 更新预览图复用索引，指向本次快照（失败不影响快照本身）
      try {
        await _writePreviewCache(sourcePath, id, cacheItems);
      } catch (_) {}

      onProgress(total, total, '');
      return meta;
    } catch (_) {
      return null;
    }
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

  static String _previewCachePath(String libraryPath) =>
      '${_libDir(libraryPath)}${Platform.pathSeparator}preview_cache.json';

  /// 读取某资源库的预览图复用索引。文件缺失/损坏/版本不符时返回 null
  /// （null 视为无索引，本次创建全量处理）。
  static Future<_PreviewCache?> _readPreviewCache(String libraryPath) async {
    final file = File(_previewCachePath(libraryPath));
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      if (decoded['version'] != _previewCacheVersion) return null;
      final snapId = decoded['snapshotId'] as String? ?? '';
      if (snapId.isEmpty) return null;
      final items = <String, _PreviewCacheEntry>{};
      final raw = decoded['items'] as Map<String, dynamic>? ?? const {};
      raw.forEach((src, v) {
        final m = v as Map<String, dynamic>?;
        if (m == null) return;
        final size = m['size'] as int?;
        final mtime = m['mtime'] as int?;
        final file = m['file'] as String?;
        if (size != null && mtime != null && file != null && file.isNotEmpty) {
          items[src] = _PreviewCacheEntry(
            size: size,
            mtimeMs: mtime,
            file: file,
          );
        }
      });
      return _PreviewCache(snapshotId: snapId, items: items);
    } catch (_) {
      return null;
    }
  }

  /// 覆写某资源库的预览图复用索引（[snapshotId] 为本次创建的快照 id）。
  static Future<void> _writePreviewCache(
    String libraryPath,
    String snapshotId,
    Map<String, _PreviewCacheEntry> items,
  ) async {
    await AppDataService.writeText(
      _previewCachePath(libraryPath),
      const JsonEncoder.withIndent('  ').convert({
        'version': _previewCacheVersion,
        'snapshotId': snapshotId,
        'items': {for (final e in items.entries) e.key: e.value.toJson()},
      }),
    );
  }

  /// 删除某资源库的预览图复用索引（其指向的快照已删除时调用，
  /// 下次创建会全量重处理一次，保证不复用已不存在的产物）。
  static Future<void> _removePreviewCache(String libraryPath) async {
    try {
      final file = File(_previewCachePath(libraryPath));
      if (await file.exists()) await file.delete();
    } catch (_) {}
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
        result[item.path] = {
          if (bundle != null) ...bundle,
          'attachments': attachments,
        };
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

  static Future<int> _dirSize(String dir) async {
    var total = 0;
    try {
      await for (final e in Directory(dir).list(recursive: true)) {
        if (e is File) {
          try {
            total += await e.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  // ====================== 加载 ======================

  /// 加载快照：反序列化树，并把 previewRef 重写为快照内绝对路径。
  static Future<SnapshotTree?> load(SnapshotMeta meta) async {
    final treePath = _treePath(meta.sourcePath, meta.id);
    final file = File(treePath);
    if (!await file.exists()) return null;
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      final snapDir = _snapshotDir(meta.sourcePath, meta.id);
      return _treeFromJson(
        decoded['tree'] as Map<String, dynamic>,
        snapDir,
        // 旧快照没有 version 字段，按 1 处理（只能浏览项目顶层）
        decoded['version'] as int? ?? 1,
      );
    } catch (_) {
      return null;
    }
  }

  // ====================== 重命名 / 删除 / 排序 ======================

  static Future<bool> rename(
    String libraryPath,
    String id,
    String newName,
    String newNote,
  ) async {
    final metas = await listFor(libraryPath);
    final idx = metas.indexWhere((m) => m.id == id);
    if (idx == -1) return false;
    metas[idx] = metas[idx].copyWith(name: newName, note: newNote);
    await _writeIndex(libraryPath, metas);
    return true;
  }

  static Future<bool> delete(String libraryPath, String id) async {
    final dir = Directory(_snapshotDir(libraryPath, id));
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        return false;
      }
    }
    final metas = await listFor(libraryPath);
    metas.removeWhere((m) => m.id == id);
    await _writeIndex(libraryPath, metas);
    // 若删掉的恰好是预览图复用索引指向的快照，则清空索引
    // （下次创建全量处理一次；指向其他快照时保留，可继续复用）。
    final cache = await _readPreviewCache(libraryPath);
    if (cache != null && cache.snapshotId == id) {
      await _removePreviewCache(libraryPath);
    }
    return true;
  }

  static Future<void> reorder(
    String libraryPath,
    List<String> orderedIds,
  ) async {
    final metas = await listFor(libraryPath);
    final byId = {for (final m in metas) m.id: m};
    final ordered = <SnapshotMeta>[];
    for (final id in orderedIds) {
      final m = byId[id];
      if (m != null) ordered.add(m);
    }
    // 兜底：列表外的快照（理论上不存在）追加到末尾
    for (final m in metas) {
      if (!orderedIds.contains(m.id)) ordered.add(m);
    }
    await _writeIndex(libraryPath, ordered);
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
    String snapDir, [
    int version = 1,
  ]) {
    final itemFiles = <String, List<SnapshotFileEntry>>{};
    final sourceData = <String, Map<String, dynamic>>{};
    final root = _nodeFromJson(json, snapDir, itemFiles, sourceData);
    return SnapshotTree(
      root: root,
      itemFiles: itemFiles,
      sourceData: sourceData,
      version: version,
    );
  }

  static CategoryNode _nodeFromJson(
    Map<String, dynamic> json,
    String snapDir,
    Map<String, List<SnapshotFileEntry>> itemFiles,
    Map<String, Map<String, dynamic>> sourceData,
  ) {
    final infoRaw = json['info'];
    final items = <LibraryItem>[];
    for (final i in (json['items'] as List<dynamic>? ?? [])) {
      final m = i as Map<String, dynamic>;
      final itemPath = m['path'] as String;
      final item = LibraryItem(
        category: m['category'] as String,
        categoryPath: m['categoryPath'] as String,
        folderName: m['folderName'] as String,
        path: itemPath,
        info: ItemInfo.fromJson(
          m['info'] as Map<String, dynamic>,
          ItemInfo.hardcodedDefaults,
        ),
        previewPath: m['previewRef'] == null
            ? null
            : '$snapDir${Platform.pathSeparator}${(m['previewRef'] as String).replaceAll('/', Platform.pathSeparator)}',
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
            snapDir,
            itemFiles,
            sourceData,
          ),
      ],
      items: items,
      files: files,
    );
  }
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

/// preview_cache.json 中单条记录：源预览图在生成 [file] 产物那一刻的
/// (size, mtime) 指纹。指纹一致 ⇒ 源文件内容未变 ⇒ 可复用该产物。
class _PreviewCacheEntry {
  final int size;
  final int mtimeMs;
  final String file; // 快照内相对路径（如 previews/<hash>.jpg，斜杠统一为 /）
  const _PreviewCacheEntry({
    required this.size,
    required this.mtimeMs,
    required this.file,
  });

  Map<String, dynamic> toJson() => {
    'size': size,
    'mtime': mtimeMs,
    'file': file,
  };
}

/// preview_cache.json 的解析结果。
class _PreviewCache {
  final String snapshotId; // 索引指向的快照 id（通常为最近一次创建的那份）
  final Map<String, _PreviewCacheEntry> items; // key = 源预览图绝对路径
  const _PreviewCache({required this.snapshotId, required this.items});
}
