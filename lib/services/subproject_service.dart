import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/subproject_entry.dart';

/// 最近的后代项目扫描结果。
class SubprojectScanResult {
  final List<SubprojectEntry> entries;
  final bool truncated;

  const SubprojectScanResult({this.entries = const [], this.truncated = false});

  static const empty = SubprojectScanResult();
}

/// 懒扫描项目内部的子项目。
///
/// 规则：从项目根目录向下查找“最近的后代项目”——带 info.json 且
/// define 不是 dir/hide 的文件夹。找到项目后不再向下扫描，它自己的
/// 子项目归它自己；普通文件夹和 define=dir 的容器继续向下找。
class SubprojectService {
  static const int defaultLimit = 16;

  static const Set<String> _systemFolderNames = {
    '\$recycle.bin',
    'system volume information',
    '\$winreagent',
    'config.msi',
    'msocache',
    'recovery',
  };

  static Future<SubprojectScanResult> scan(
    String itemPath, {
    int limit = defaultLimit,
  }) async {
    final root = Directory(itemPath);
    if (!await root.exists()) return SubprojectScanResult.empty;

    final queue = Queue<Directory>()..add(root);
    final entries = <SubprojectEntry>[];
    var truncated = false;

    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final List<Directory> children;
      try {
        children =
            (await current
                  .list(followLinks: false)
                  .where((e) => e is Directory)
                  .cast<Directory>()
                  .toList())
              ..sort(
                (a, b) => p
                    .basename(a.path)
                    .toLowerCase()
                    .compareTo(p.basename(b.path).toLowerCase()),
              );
      } catch (_) {
        continue;
      }

      for (final child in children) {
        final name = p.basename(child.path);
        final lower = name.toLowerCase();
        if (name.startsWith('.')) continue;
        if (lower == 'tools') continue;
        if (_systemFolderNames.contains(lower)) continue;

        final infoFile = File(p.join(child.path, 'info.json'));
        if (!await infoFile.exists()) {
          // 普通容器目录：继续向下找，不把媒体子文件夹误当项目。
          queue.add(child);
          continue;
        }

        Map<String, dynamic>? json;
        try {
          final decoded = jsonDecode(
            await infoFile.readAsString(encoding: utf8),
          );
          if (decoded is Map<String, dynamic>) json = decoded;
        } catch (_) {
          // info.json 损坏时按项目处理，和主扫描器的默认 define=item 一致。
        }

        final define = ((json?['define'] as String?) ?? 'item')
            .trim()
            .toLowerCase();
        if (define == 'hide') continue;
        if (define == 'dir') {
          // 项目内部的分类容器：继续向下找其中的项目。
          queue.add(child);
          continue;
        }

        if (limit > 0 && entries.length >= limit) {
          truncated = true;
          return SubprojectScanResult(entries: entries, truncated: true);
        }

        final title = (json?['title'] as String?)?.trim();
        entries.add(
          SubprojectEntry(
            parentPath: itemPath,
            path: child.path,
            relativePath: p
                .relative(child.path, from: itemPath)
                .replaceAll('\\', '/'),
            title: title != null && title.isNotEmpty ? title : name,
            type: (json?['type'] as String?) ?? '',
            uuid: json?['uuid'] as String?,
          ),
        );
      }
    }

    return SubprojectScanResult(entries: entries, truncated: truncated);
  }
}
