import 'dart:io';

import 'package:flutter/foundation.dart';

/// 文件/文件夹导入复制。
///
/// 与 UI 进度条解耦：复制过程通过 [onProgress] 汇报“已完成文件数 / 总文件数”，
/// 由调用方决定是否显示进度条。同名目标自动追加 `_1`、`_2` 后缀。
class FileImportService {
  FileImportService._();

  /// 复制 [srcPaths] 下的全部内容到 [destDir]，按文件粒度汇报进度。
  static Future<void> copyAll(
    List<String> srcPaths,
    String destDir, {
    void Function(double progress, String message)? onProgress,
  }) async {
    var total = 0;
    for (final src in srcPaths) {
      total += await countFiles(src);
    }
    if (total <= 0) total = 1;
    var done = 0;
    for (final src in srcPaths) {
      final srcName = baseName(src);
      final dest = uniqueName(destDir, srcName);
      try {
        await _copySingle(
          src,
          dest,
          onFileDone: () {
            done++;
            onProgress?.call(done / total, 'Copying $srcName ($done/$total)');
          },
        );
      } catch (e) {
        debugPrint('copy error for $src: $e');
      }
    }
  }

  /// 统计路径下的文件总数（目录递归统计；单文件计 1）。
  static Future<int> countFiles(String path) async {
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.directory) {
      return 1;
    }
    var count = 0;
    try {
      await for (final entity in Directory(path).list()) {
        if (entity is File) {
          count++;
        } else if (entity is Directory) {
          count += await countFiles(entity.path);
        }
      }
    } catch (_) {}
    return count;
  }

  /// 目标目录下不冲突的文件名（同名时追加 `_1`、`_2`…，保留扩展名）。
  static String uniqueName(String destDir, String name) {
    final dest = '$destDir${Platform.pathSeparator}$name';
    if (!Directory(dest).existsSync() && !File(dest).existsSync()) return dest;
    final dotIndex = name.lastIndexOf('.');
    final base = dotIndex > 0 ? name.substring(0, dotIndex) : name;
    final ext = dotIndex > 0 ? name.substring(dotIndex) : '';
    var counter = 1;
    while (true) {
      final alt = '$destDir${Platform.pathSeparator}${base}_$counter$ext';
      if (!Directory(alt).existsSync() && !File(alt).existsSync()) return alt;
      counter++;
    }
  }

  static String baseName(String path) =>
      path.replaceAll('\\', '/').split('/').last;

  static Future<void> _copySingle(
    String src,
    String dest, {
    void Function()? onFileDone,
  }) async {
    final entity = FileSystemEntity.typeSync(src);
    if (entity == FileSystemEntityType.directory) {
      await _copyDirectory(
        Directory(src),
        Directory(dest),
        onFileDone: onFileDone,
      );
    } else {
      // 目标父目录可能不存在（如拖入已被删除的项目文件夹），先创建再复制。
      await File(dest).parent.create(recursive: true);
      await File(src).copy(dest);
      onFileDone?.call();
    }
  }

  static Future<void> _copyDirectory(
    Directory src,
    Directory dest, {
    void Function()? onFileDone,
  }) async {
    await dest.create(recursive: true);
    await for (final entity in src.list()) {
      if (entity is File) {
        final relative = entity.path.substring(src.path.length + 1);
        await entity.copy('${dest.path}${Platform.pathSeparator}$relative');
        onFileDone?.call();
      } else if (entity is Directory) {
        final relative = entity.path.substring(src.path.length + 1);
        await _copyDirectory(
          entity,
          Directory('${dest.path}${Platform.pathSeparator}$relative'),
          onFileDone: onFileDone,
        );
      }
    }
  }
}
