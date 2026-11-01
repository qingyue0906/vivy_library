import 'item_info.dart';
import 'subproject_entry.dart';
import '../services/source_service.dart';

/// 单个项目版本的元数据（对应版本目录里的 version.json）。
class ItemVersionMeta {
  final String id;
  final String name;
  final String note;
  final DateTime createdAt;
  final String projectName;
  final int fileCount;
  final bool hasSource;
  final bool hasPreview;
  final String? previewFile;

  const ItemVersionMeta({
    required this.id,
    required this.name,
    this.note = '',
    required this.createdAt,
    required this.projectName,
    this.fileCount = 0,
    this.hasSource = false,
    this.hasPreview = false,
    this.previewFile,
  });

  factory ItemVersionMeta.fromJson(
    Map<String, dynamic> json, {
    required String fallbackId,
    required DateTime fallbackCreatedAt,
  }) {
    return ItemVersionMeta(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? json['id'] as String
          : fallbackId,
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? json['name'] as String
          : fallbackId,
      note: json['note'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          fallbackCreatedAt,
      projectName: json['projectName'] as String? ?? '',
      fileCount: (json['fileCount'] as num?)?.toInt() ?? 0,
      hasSource: json['hasSource'] == true,
      hasPreview: json['hasPreview'] == true,
      previewFile: json['previewFile'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'name': name,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'projectName': projectName,
        'fileCount': fileCount,
        'hasSource': hasSource,
        'hasPreview': hasPreview,
        'previewFile': previewFile,
      };
}

/// 版本内记录的单个文件/目录（对应 files.json 的 files 数组）。
class VersionFileEntry {
  final String path; // 相对项目根目录，统一使用 / 分隔
  final int sizeInBytes;
  final DateTime modifiedTime;
  final bool isDir;

  const VersionFileEntry({
    required this.path,
    this.sizeInBytes = 0,
    required this.modifiedTime,
    this.isDir = false,
  });

  factory VersionFileEntry.fromJson(Map<String, dynamic> json) {
    return VersionFileEntry(
      path: json['path'] as String? ?? '',
      sizeInBytes: (json['size'] as num?)?.toInt() ?? 0,
      modifiedTime: DateTime.tryParse(json['modified'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isDir: json['dir'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'size': sizeInBytes,
        'modified': modifiedTime.toIso8601String(),
        'dir': isDir,
      };
}

/// 加载后的完整版本内容。
class ItemVersionData {
  final ItemVersionMeta meta;
  final ItemInfo? info;
  final String? previewPath;
  final SourceBundle? source;

  /// 版本记录的项目文件清单（files.json）。
  final List<VersionFileEntry> files;

  /// 版本归档的 `.source/files` 附件（source_files/ 下的文件）。
  final List<VersionFileEntry> sourceFiles;

  /// 保存版本时记录的子项目（懒扫描后写入 version 目录）。
  final List<SubprojectEntry> subprojects;
  final bool subprojectsTruncated;

  const ItemVersionData({
    required this.meta,
    this.info,
    this.previewPath,
    this.source,
    this.files = const [],
    this.sourceFiles = const [],
    this.subprojects = const [],
    this.subprojectsTruncated = false,
  });
}
