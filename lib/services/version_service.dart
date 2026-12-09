import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../models/item_info.dart';
import '../models/item_version.dart';
import '../models/library_item.dart';
import '../models/subproject_entry.dart';
import '../utils/win_hidden.dart';
import 'source_service.dart';
import 'subproject_service.dart';

/// 项目过往版本服务。
///
/// 结构：
/// ```
/// 项目/
/// └── .version_history/
///     └── <versionId>/
///         ├── version.json   版本元数据
///         ├── info.json      当时的 info
///         ├── preview.<ext>  当时的预览图（可选）
///         ├── source.json    当时的来源信息（可选）
///         ├── source_files/  来源附件本体（可选）
///         └── files.json     当时的文件清单
/// ```
class VersionService {
  static const String versionDirName = '.version_history';
  static const String metaFileName = 'version.json';
  static const String infoFileName = 'info.json';
  static const String sourceFileName = 'source.json';
  static const String sourceFilesDirName = 'source_files';
  static const String filesFileName = 'files.json';
  static const String subprojectsFileName = 'subprojects.json';
  static const String previewBaseName = 'preview';
  static const int maxNestedDepth = 8;

  static const List<String> _previewExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
  ];

  static final Random _random = Random();

  static String versionsRootOf(String itemPath) =>
      p.join(itemPath, versionDirName);

  static String versionDirOf(String itemPath, String id) =>
      p.join(versionsRootOf(itemPath), id);

  /// 是否存在至少一个有效版本（有 version.json 的目录）。
  static bool hasVersions(String itemPath) {
    final root = Directory(versionsRootOf(itemPath));
    if (!root.existsSync()) return false;
    try {
      for (final e in root.listSync(followLinks: false)) {
        if (e is! Directory) continue;
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        if (File(p.join(e.path, metaFileName)).existsSync()) return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<List<ItemVersionMeta>> list(String itemPath) async {
    final root = Directory(versionsRootOf(itemPath));
    if (!await root.exists()) return const [];
    final result = <ItemVersionMeta>[];
    try {
      await for (final e in root.list(followLinks: false)) {
        if (e is! Directory) continue;
        final id = p.basename(e.path);
        if (id.startsWith('.')) continue;
        final metaFile = File(p.join(e.path, metaFileName));
        if (!await metaFile.exists()) continue;
        try {
          final decoded = jsonDecode(
            await metaFile.readAsString(encoding: utf8),
          );
          if (decoded is! Map<String, dynamic>) continue;
          final stat = await e.stat();
          result.add(
            ItemVersionMeta.fromJson(
              decoded,
              fallbackId: id,
              fallbackCreatedAt: stat.modified,
            ),
          );
        } catch (_) {
          // 单个版本损坏不影响其它版本。
        }
      }
    } catch (_) {}
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  static Future<ItemVersionData?> load(String itemPath, String id) async {
    final dir = Directory(versionDirOf(itemPath, id));
    if (!await dir.exists()) return null;

    ItemVersionMeta? meta;
    try {
      final metaFile = File(p.join(dir.path, metaFileName));
      if (!await metaFile.exists()) return null;
      final decoded = jsonDecode(await metaFile.readAsString(encoding: utf8));
      if (decoded is! Map<String, dynamic>) return null;
      final stat = await dir.stat();
      meta = ItemVersionMeta.fromJson(
        decoded,
        fallbackId: id,
        fallbackCreatedAt: stat.modified,
      );
    } catch (_) {
      return null;
    }

    ItemInfo? info;
    try {
      final infoFile = File(p.join(dir.path, infoFileName));
      if (await infoFile.exists()) {
        final decoded = jsonDecode(await infoFile.readAsString(encoding: utf8));
        if (decoded is Map<String, dynamic>) {
          info = ItemInfo.fromJson(decoded, ItemInfo.hardcodedDefaults);
        }
      }
    } catch (_) {}

    SourceBundle? source;
    try {
      final sourceFile = File(p.join(dir.path, sourceFileName));
      if (await sourceFile.exists()) {
        final decoded = jsonDecode(
          await sourceFile.readAsString(encoding: utf8),
        );
        if (decoded is Map<String, dynamic>) {
          source = SourceBundle.fromJson(decoded);
        }
      }
    } catch (_) {}

    final files = <VersionFileEntry>[];
    try {
      final filesFile = File(p.join(dir.path, filesFileName));
      if (await filesFile.exists()) {
        final decoded = jsonDecode(
          await filesFile.readAsString(encoding: utf8),
        );
        final raw = decoded is Map<String, dynamic> ? decoded['files'] : null;
        for (final f in (raw as List<dynamic>? ?? const [])) {
          if (f is Map<String, dynamic>) {
            files.add(VersionFileEntry.fromJson(f));
          }
        }
      }
    } catch (_) {}

    final subprojects = <SubprojectEntry>[];
    var subprojectsTruncated = false;
    try {
      final subFile = File(p.join(dir.path, subprojectsFileName));
      if (await subFile.exists()) {
        final decoded = jsonDecode(await subFile.readAsString(encoding: utf8));
        if (decoded is Map<String, dynamic>) {
          for (final raw
              in (decoded['subprojects'] as List<dynamic>? ?? const [])) {
            if (raw is Map<String, dynamic>) {
              subprojects.add(SubprojectEntry.fromJson(raw));
            }
          }
          subprojectsTruncated = decoded['truncated'] == true;
        }
      }
    } catch (_) {}

    final sourceFiles = <VersionFileEntry>[];
    final sourceFilesDir = Directory(p.join(dir.path, sourceFilesDirName));
    if (await sourceFilesDir.exists()) {
      sourceFiles.addAll(await _scanSourceFiles(sourceFilesDir));
      sourceFiles.sort(
        (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
      );
    }

    String? previewPath;
    final previewName = meta.previewFile;
    if (previewName != null && previewName.trim().isNotEmpty) {
      final candidate = File(
        p.join(dir.path, previewName.replaceAll('/', p.separator)),
      );
      if (await candidate.exists()) previewPath = candidate.path;
    }
    previewPath ??= await _findPreview(dir);

    return ItemVersionData(
      meta: meta,
      info: info,
      previewPath: previewPath,
      source: source,
      files: files,
      sourceFiles: sourceFiles,
      subprojects: subprojects,
      subprojectsTruncated: subprojectsTruncated,
    );
  }

  /// 把当前项目保存为一个过往版本。
  static Future<ItemVersionMeta> create({
    required LibraryItem item,
    required ItemInfo effectiveInfo,
    required String name,
    required String note,
  }) async {
    final root = Directory(versionsRootOf(item.path));
    await root.create(recursive: true);
    setHiddenDirectory(root.path);

    final id = await _uniqueVersionId(item.path);
    final tempDir = Directory(p.join(root.path, '.tmp-$id'));
    final finalDir = Directory(versionDirOf(item.path, id));

    try {
      await tempDir.create(recursive: true);

      // 预览图：复制原图，保留扩展名。
      String? previewFile;
      final previewSrc = item.previewPath;
      if (previewSrc != null) {
        final srcFile = File(previewSrc);
        if (await srcFile.exists()) {
          var ext = p.extension(previewSrc);
          if (ext.isEmpty) ext = '.png';
          previewFile = '$previewBaseName$ext';
          await srcFile.copy(p.join(tempDir.path, previewFile));
        }
      }

      // info.json：记录当时生效后的信息，并把 preview 指到版本内的副本。
      final infoJson = effectiveInfo.toJson();
      infoJson['preview'] = previewFile;
      await _writeJson(File(p.join(tempDir.path, infoFileName)), infoJson);

      // 子项目是懒加载数据；保存版本时显式扫描并记录当时的结果。
      // 扫描失败不应阻止版本创建，记录空列表即可。
      SubprojectScanResult subprojects = SubprojectScanResult.empty;
      try {
        subprojects = await SubprojectService.scan(item.path);
      } catch (_) {}
      await _writeJson(File(p.join(tempDir.path, subprojectsFileName)), {
        'subprojects': [for (final s in subprojects.entries) s.toJson()],
        'truncated': subprojects.truncated,
      });

      // 来源信息 + 附件本体。
      final hasSource = await Directory(
        SourceService.sourceDirOf(item.path),
      ).exists();
      if (hasSource) {
        final bundle = await SourceService.load(item.path);
        final sourceFilesSrc = Directory(SourceService.filesDirOf(item.path));
        if (await sourceFilesSrc.exists()) {
          final destRoot = Directory(p.join(tempDir.path, sourceFilesDirName));
          await _copyDirectory(sourceFilesSrc, destRoot);
        }
        final rewritten = bundle.copyWith(
          entries: [
            for (final e in bundle.entries)
              e.copyWith(
                attachments: [
                  for (final a in e.attachments)
                    if (a.startsWith('${SourceService.filesDirName}/'))
                      '$sourceFilesDirName/'
                          '${a.substring(SourceService.filesDirName.length + 1)}'
                    else
                      a,
                ],
              ),
          ],
        );
        await _writeJson(
          File(p.join(tempDir.path, sourceFileName)),
          rewritten.toJson(),
        );
      }

      // 项目文件清单（多层级、扁平相对路径）。
      final files = <VersionFileEntry>[];
      await _collectFiles(Directory(item.path), '', files, 0);
      files.sort(
        (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
      );
      final fileCount = files.where((e) => !e.isDir).length;
      await _writeJson(File(p.join(tempDir.path, filesFileName)), {
        'version': 1,
        'createdAt': DateTime.now().toIso8601String(),
        'files': [for (final f in files) f.toJson()],
      });

      final meta = ItemVersionMeta(
        id: id,
        name: name.trim().isEmpty ? id : name.trim(),
        note: note.trim(),
        createdAt: DateTime.now(),
        projectName: item.folderName,
        fileCount: fileCount,
        hasSource: hasSource,
        hasPreview: previewFile != null,
        previewFile: previewFile,
      );
      await _writeJson(File(p.join(tempDir.path, metaFileName)), meta.toJson());

      await tempDir.rename(finalDir.path);
      setHiddenDirectory(root.path);
      return meta;
    } catch (_) {
      try {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<String> _uniqueVersionId(String itemPath) async {
    while (true) {
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final base =
          '${now.year}${two(now.month)}${two(now.day)}-'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final candidate = '$base-${_randomHex(4)}';
      if (!await Directory(versionDirOf(itemPath, candidate)).exists()) {
        return candidate;
      }
    }
  }

  static String _randomHex(int length) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  static Future<void> _collectFiles(
    Directory dir,
    String rel,
    List<VersionFileEntry> out,
    int depth,
  ) async {
    if (depth > maxNestedDepth) return;
    final List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue; // .source / .version_history 等
      final childRel = rel.isEmpty ? name : '$rel/$name';
      if (e is Directory) {
        DateTime modified;
        try {
          modified = (await e.stat()).modified;
        } catch (_) {
          modified = DateTime.now();
        }
        out.add(
          VersionFileEntry(path: childRel, modifiedTime: modified, isDir: true),
        );
        if (depth < maxNestedDepth) {
          await _collectFiles(e, childRel, out, depth + 1);
        }
      } else if (e is File) {
        // 项目根部的 info/preview 由版本页单独展示，不重复计入文件清单。
        if (rel.isEmpty && _isMetadataFile(name)) continue;
        try {
          final stat = await e.stat();
          out.add(
            VersionFileEntry(
              path: childRel,
              sizeInBytes: stat.size,
              modifiedTime: stat.modified,
            ),
          );
        } catch (_) {}
      }
    }
  }

  static bool _isMetadataFile(String name) {
    final lower = name.toLowerCase();
    if (lower == infoFileName) return true;
    for (final ext in _previewExtensions) {
      if (lower == '$previewBaseName$ext') return true;
    }
    return false;
  }

  static Future<int> _copyDirectory(Directory src, Directory dest) async {
    final files = <File>[];
    await for (final e in src.list(recursive: true, followLinks: false)) {
      if (e is File) files.add(e);
    }
    if (files.isEmpty) return 0;
    await dest.create(recursive: true);
    var copied = 0;
    for (final e in files) {
      final rel = p.relative(e.path, from: src.path);
      final target = p.join(dest.path, rel);
      await Directory(p.dirname(target)).create(recursive: true);
      await e.copy(target);
      copied++;
    }
    return copied;
  }

  static Future<List<VersionFileEntry>> _scanSourceFiles(Directory dir) async {
    final out = <VersionFileEntry>[];
    try {
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = p.relative(e.path, from: dir.path).replaceAll('\\', '/');
        try {
          final stat = await e.stat();
          out.add(
            VersionFileEntry(
              path: '$sourceFilesDirName/$rel',
              sizeInBytes: stat.size,
              modifiedTime: stat.modified,
            ),
          );
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  static Future<String?> _findPreview(Directory dir) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path).toLowerCase();
        if (!name.startsWith(previewBaseName)) continue;
        for (final ext in _previewExtensions) {
          if (name.endsWith(ext)) return e.path;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> _writeJson(File file, Map<String, dynamic> json) async {
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(json),
      encoding: utf8,
      flush: true,
    );
  }
}
