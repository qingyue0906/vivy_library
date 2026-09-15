import 'dart:convert';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:win32/win32.dart' show FILE_ATTRIBUTE_HIDDEN, SetFileAttributes;

/// 项目来源标注服务：所有数据落在项目文件夹下的 `.source/` 内。
///
/// ```
/// 项目文件夹/
/// └── .source/            （创建时设置 Windows 隐藏属性）
///     ├── source.json     全部来源条目（SourceBundle）
///     └── files/          外挂附件（html/mhtml/png/任意文件，导入即复制）
/// ```
///
/// 条目与文件是多对多关系：一个条目的 [SourceEntry.files] 可覆盖多个
/// 项目内文件；同一文件也可被多个条目引用（按文件反查时全部列出）。
/// [SourceEntry.attachments] 记录 `.source/` 内的相对路径（以 `files/` 开头），
/// 仅用于把附件关联到条目；附件浏览以磁盘扫描为准，孤儿文件同样可见。
class SourceService {
  static const String sourceDirName = '.source';
  static const String fileName = 'source.json';
  static const String filesDirName = 'files';

  /// `.source/` 目录的绝对路径。
  static String sourceDirOf(String itemPath) =>
      p.join(itemPath, sourceDirName);

  /// `.source/files/` 目录的绝对路径。
  static String filesDirOf(String itemPath) =>
      p.join(itemPath, sourceDirName, filesDirName);

  /// source.json 的绝对路径。
  static String jsonPathOf(String itemPath) =>
      p.join(itemPath, sourceDirName, fileName);

  /// 项目是否已有 `.source/` 目录（正常模式下的入口磁贴判定依据）。
  static bool hasSourceDir(String itemPath) =>
      Directory(sourceDirOf(itemPath)).existsSync();

  /// 项目内文件绝对路径 → 相对项目的路径（`/` 分隔，用于 source.json）。
  static String toRelPath(String itemPath, String absPath) {
    var rel = p.relative(absPath, from: itemPath);
    return rel.replaceAll('\\', '/');
  }

  /// 相对项目路径 → 绝对路径。
  static String resolveAbs(String itemPath, String rel) =>
      p.joinAll([itemPath, ...rel.split('/')]);

  /// 读取项目的来源数据。`.source/` 或 source.json 不存在时返回空 bundle
  /// （entries 为空列表）；JSON 解析失败同样返回空 bundle，避免脏数据
  /// 阻塞整个入口。
  static Future<SourceBundle> load(String itemPath) async {
    final file = File(jsonPathOf(itemPath));
    if (!await file.exists()) return SourceBundle.empty();
    try {
      final decoded =
          jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
      return SourceBundle.fromJson(decoded);
    } catch (e) {
      debugPrint('SourceService.load: 解析失败 $itemPath: $e');
      return SourceBundle.empty();
    }
  }

  /// 保存来源数据：确保 `.source/` 存在（创建时同步设置 Windows 隐藏属性），
  /// 再写 source.json（缩进两空格，与 info.json 写法一致）。
  static Future<bool> save(String itemPath, SourceBundle bundle) async {
    try {
      final dir = Directory(sourceDirOf(itemPath));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
        _setHidden(dir.path);
      }
      final filesDir = Directory(filesDirOf(itemPath));
      if (!await filesDir.exists()) {
        await filesDir.create(recursive: true);
      }
      final file = File(jsonPathOf(itemPath));
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(bundle.toJson()),
        encoding: utf8,
        flush: true,
      );
      return true;
    } catch (e) {
      debugPrint('SourceService.save: 保存失败 $itemPath: $e');
      return false;
    }
  }

  /// 从"选择/拖入得到的一批路径"里挑出可直接导入为附件的文件。
  ///
  /// 附件只收**文件**：拖入文件夹时操作系统的拖拽事件同样会给出目录路径，
  /// 而 [importAttachments] 内部用的是 `File(...)`，目录会被静默跳过
  /// （`File.exists()` 对目录返回 false），用户看到的就是"拖了没反应"。
  /// 因此这里先按类型过滤一遍，让"拖入目录"与"拖入 0 个文件"这两种情况
  /// 都能被调用方明确识别，而不是静默失败。
  ///
  /// 用 `typeSync` 而非 `await type(...)`：与项目里其它一次性目录操作
  /// （`FileBrowserPanel._getRawList`、来源选择器 `_scan`）保持一致，
  /// 避免在 widget 测试的假时钟环境里 Future 永不推进。
  static List<String> filterImportableFiles(Iterable<String> paths) {
    final out = <String>[];
    for (final src in paths) {
      if (src.isEmpty) continue;
      try {
        if (FileSystemEntity.typeSync(src) == FileSystemEntityType.file) {
          out.add(src);
        }
      } catch (_) {}
    }
    return out;
  }

  /// 把外部文件复制进 `.source/files/`，返回新增的 `.source/` 相对路径列表
  /// （形如 `files/页面.mhtml`）。目标已存在同名文件时自动追加 ` (n)` 序号。
  static Future<List<String>> importAttachments(
    String itemPath,
    List<String> srcPaths,
  ) async {
    final imported = <String>[];
    for (final src in srcPaths) {
      final srcFile = File(src);
      if (!await srcFile.exists()) continue;
      final dir = Directory(filesDirOf(itemPath));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
        // .source 可能是只读导入前的裸目录，补一次隐藏属性
        final parent = Directory(sourceDirOf(itemPath));
        if (await parent.exists()) _setHidden(parent.path);
      }
      final base = p.basename(src);
      var destName = base;
      var counter = 1;
      while (await File(p.join(dir.path, destName)).exists()) {
        final ext = p.extension(base);
        final stem = p.basenameWithoutExtension(base);
        destName = '$stem ($counter)$ext';
        counter++;
      }
      try {
        await srcFile.copy(p.join(dir.path, destName));
        imported.add('$filesDirName/$destName');
      } catch (e) {
        debugPrint('SourceService.importAttachments: 复制失败 $src: $e');
      }
    }
    return imported;
  }

  /// 列出 `.source/files/` 下**已有**附件的相对路径（形如 `files/页面.mhtml`），
  /// 按路径升序。目录不存在时返回空列表。
  ///
  /// 用途：编辑来源时可以直接引用仓库里已存在的附件，而不是再从磁盘复制一份
  /// （同一份说明/截图被多个条目共用时，避免出现 ` (1)` 这样的重复副本）。
  ///
  /// **同步实现**（`existsSync` / `listSync`），与项目里其它一次性目录操作
  /// （`FileBrowserPanel._getRawList`、`SourceBindingPickerDialog._scan`）一致：
  /// 异步版 `await for (dir.list())` 依赖真实事件循环，在 widget 测试的假时钟
  /// 环境下 Future 永不推进，会把"点开对话框"变成"永远转圈"。
  static List<String> listAttachmentRels(String itemPath) {
    final dir = Directory(filesDirOf(itemPath));
    if (!dir.existsSync()) return const [];
    final out = <String>[];
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final sub = p.relative(e.path, from: dir.path).replaceAll('\\', '/');
        out.add('$filesDirName/$sub');
      }
    } catch (e) {
      debugPrint('SourceService.listAttachmentRels: 扫描失败 $itemPath: $e');
    }
    out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return out;
  }

  /// 附件文件是否可删除成功（用于编辑前的最终落盘，删除逻辑见 UI 层）。
  static Future<bool> deleteAttachment(String itemPath, String rel) async {
    try {
      final abs = p.join(sourceDirOf(itemPath), rel.replaceAll('/', p.separator));
      final f = File(abs);
      if (await f.exists()) await f.delete();
      return true;
    } catch (e) {
      debugPrint('SourceService.deleteAttachment: 删除失败 $rel: $e');
      return false;
    }
  }

  /// 设置 Windows 隐藏属性（仅 Windows；已隐藏时重复设置无副作用）。
  static void _setHidden(String dirPath) {
    if (!Platform.isWindows) return;
    // win32 路径参数用原生分隔符最稳；路径含 '/' 时 SetFileAttributes
    // 通常也能解析，但统一规范化避免边角问题。
    final normalized = dirPath.replaceAll('/', r'\');
    final native = normalized.toNativeUtf16();
    try {
      final ok = SetFileAttributes(native, FILE_ATTRIBUTE_HIDDEN);
      if (ok == 0) {
        debugPrint('SourceService._setHidden: SetFileAttributes 失败: '
            '$normalized');
      }
    } finally {
      malloc.free(native);
    }
  }

  // ====================== 关联路径匹配（文件 / 文件夹通用） ======================

  /// 关联项 [binding] 是否覆盖项目内路径 [relPath]。
  ///
  /// [SourceEntry.files] 里既可以放文件（`a.mp4`）也可以放文件夹（`sub`），
  /// 二者共用同一条规则：
  /// - 完全相等 → 命中（文件对文件、文件夹对文件夹本身）；
  /// - [relPath] 位于 [binding] 目录之下（`binding/…`）→ 命中，
  ///   即"绑定文件夹 = 包含它的全部子文件"。
  ///
  /// 两侧都按 `/` 分隔传入（见 [toRelPath]），大小写不敏感（Windows 语义）。
  static bool bindingCovers(String binding, String relPath) {
    final b = binding.replaceAll('\\', '/').toLowerCase();
    final r = relPath.replaceAll('\\', '/').toLowerCase();
    if (b.isEmpty || r.isEmpty) return false;
    if (b == r) return true;
    return r.startsWith('$b/');
  }

  /// 条目 [entry] 是否覆盖项目内路径 [relPath]。
  static bool entryCovers(SourceEntry entry, String relPath) =>
      entry.files.any((b) => bindingCovers(b, relPath));
}

/// 一个项目的全部来源数据（对应 source.json 根对象）。
@immutable
class SourceBundle {
  /// 数据格式版本，留升级余地。
  final int version;
  final List<SourceEntry> entries;

  const SourceBundle({required this.version, required this.entries});

  factory SourceBundle.empty() => const SourceBundle(version: 1, entries: []);

  factory SourceBundle.fromJson(Map<String, dynamic> json) {
    final entries = <SourceEntry>[];
    for (final e in (json['entries'] as List<dynamic>? ?? const [])) {
      if (e is Map<String, dynamic>) {
        entries.add(SourceEntry.fromJson(e));
      }
    }
    return SourceBundle(
      version: (json['version'] as num?)?.toInt() ?? 1,
      entries: entries,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'entries': [for (final e in entries) e.toJson()],
      };

  SourceBundle copyWith({List<SourceEntry>? entries}) =>
      SourceBundle(version: version, entries: entries ?? this.entries);

  /// 反查：覆盖了项目内相对路径 [relPath] 的全部条目（多对多的一侧）。
  ///
  /// 用 [entryCovers] 而非精确相等 —— 绑定文件夹的条目同样算覆盖其子文件。
  List<SourceEntry> entriesForFile(String relPath) =>
      entries.where((e) => SourceService.entryCovers(e, relPath)).toList();
}

/// 单条来源记录：平台网址、直接下载链接、处理说明、备注与外挂附件，
/// 以及它标注的项目内文件（相对路径，`/` 分隔）。
@immutable
class SourceEntry {
  final String id;
  final List<String> files;
  final String platformUrl;
  final String downloadUrl;
  final String processing;
  final String note;
  final List<String> attachments;

  const SourceEntry({
    required this.id,
    this.files = const [],
    this.platformUrl = '',
    this.downloadUrl = '',
    this.processing = '',
    this.note = '',
    this.attachments = const [],
  });

  factory SourceEntry.create({List<String> files = const []}) => SourceEntry(
        id: const Uuid().v4(),
        files: files,
      );

  factory SourceEntry.fromJson(Map<String, dynamic> json) {
    List<String> strList(dynamic raw) => [
          for (final v in (raw as List<dynamic>? ?? const []))
            if (v is String && v.isNotEmpty) v,
        ];
    return SourceEntry(
      id: (json['id'] as String?) ?? const Uuid().v4(),
      files: strList(json['files']),
      platformUrl: (json['platformUrl'] as String?) ?? '',
      downloadUrl: (json['downloadUrl'] as String?) ?? '',
      processing: (json['processing'] as String?) ?? '',
      note: (json['note'] as String?) ?? '',
      attachments: strList(json['attachments']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'files': files,
        'platformUrl': platformUrl,
        'downloadUrl': downloadUrl,
        'processing': processing,
        'note': note,
        'attachments': attachments,
      };

  SourceEntry copyWith({
    List<String>? files,
    String? platformUrl,
    String? downloadUrl,
    String? processing,
    String? note,
    List<String>? attachments,
  }) =>
      SourceEntry(
        id: id,
        files: files ?? this.files,
        platformUrl: platformUrl ?? this.platformUrl,
        downloadUrl: downloadUrl ?? this.downloadUrl,
        processing: processing ?? this.processing,
        note: note ?? this.note,
        attachments: attachments ?? this.attachments,
      );

  /// 该条目是否全是空白（用于过滤掉用户没填任何内容的空条目）。
  bool get isEmpty =>
      platformUrl.trim().isEmpty &&
      downloadUrl.trim().isEmpty &&
      processing.trim().isEmpty &&
      note.trim().isEmpty &&
      attachments.isEmpty;
}
