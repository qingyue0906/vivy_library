import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/category_node.dart';
import '../../models/direct_file.dart';
import '../../models/library_item.dart';
import '../../models/script_manifest.dart';
import '../../providers/library_state.dart';
import '../app_data_service.dart';

/// 一次菜单触发所携带的目标数据；由各入口先用静态 helper 构造。
class ScriptTargetData {
  final ScriptTargetKind? kind;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> folders;
  final List<Map<String, dynamic>> files;

  /// 文件面板触发时的当前浏览目录与选中条目。
  final String? panelDir;
  final List<Map<String, dynamic>>? panelEntries;

  /// 显式指定 library.currentDir（文件面板使用）。
  final String? currentDirOverride;

  const ScriptTargetData({
    this.kind,
    this.items = const [],
    this.folders = const [],
    this.files = const [],
    this.panelDir,
    this.panelEntries,
    this.currentDirOverride,
  });
}

class ScriptContextBuilder {
  static String _rel(String root, String path) {
    if (root.isEmpty) return path;
    try {
      return p.relative(path, from: root).replaceAll('\\', '/');
    } catch (_) {
      return path;
    }
  }

  static Map<String, dynamic> itemPayload(
    LibraryState state,
    LibraryItem item,
  ) {
    final root = state.currentRootPath;
    final info = state.effectiveInfo(item).toJson();
    return {
      'uuid': '${info['uuid'] ?? item.info.uuid}',
      'path': item.path,
      'name': item.folderName,
      'title': '${info['title'] ?? ''}',
      'type': '${info['type'] ?? item.info.type}'.toLowerCase(),
      'relativePath': _rel(root, item.path),
      'category': item.category,
      'categoryPath': item.categoryPath,
      'info': info,
    };
  }

  static Map<String, dynamic> folderPayload(
    LibraryState state,
    CategoryNode folder,
  ) {
    return {
      'path': folder.path,
      'name': folder.name,
      'relativePath': _rel(state.currentRootPath, folder.path),
    };
  }

  static Map<String, dynamic> directFilePayload(
    LibraryState state,
    DirectFile file,
  ) {
    final dir = p.dirname(file.path);
    return {
      'path': file.path,
      'name': file.name,
      'dir': dir,
      'relativePath': _rel(state.currentRootPath, file.path),
      'extension': file.extension,
      'isDir': false,
      'size': file.sizeInBytes,
    };
  }

  static Map<String, dynamic> filePayloadFromPath(
    LibraryState state,
    String path, {
    String? nameOverride,
    bool? isDirOverride,
    int? sizeOverride,
  }) {
    var isDir = isDirOverride ?? false;
    int? size = sizeOverride;
    if (isDirOverride == null) {
      try {
        isDir = FileSystemEntity.isDirectorySync(path);
      } catch (_) {}
    }
    if (size == null && !isDir) {
      try {
        size = File(path).statSync().size;
      } catch (_) {}
    }
    final name = nameOverride ?? p.basename(path);
    final dot = name.lastIndexOf('.');
    final ext = !isDir && dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    return {
      'path': path,
      'name': name,
      'dir': p.dirname(path),
      'relativePath': _rel(state.currentRootPath, path),
      'extension': ext,
      'isDir': isDir,
      'size': isDir ? null : size,
    };
  }

  /// 打开菜单/启动脚本时的上下文 JSON 结构。
  static Map<String, dynamic> build({
    required LibraryState state,
    required ScriptManifest manifest,
    required ScriptMenuLocation location,
    required ScriptTargetData target,
    required Map<String, dynamic> params,
    required String dataDir,
    required String language,
    required String appVersion,
    required String invocationId,
    String actionId = 'default',
  }) {
    final root = state.currentRootPath;
    final isFilePanel = location == ScriptMenuLocation.filePanel;
    final currentDir = isFilePanel
        ? (target.currentDirOverride ?? target.panelDir ?? root)
        : (state.selectedCategoryPath ?? root);

    // 菜单触发时 selection.grid 就是本次目标快照（避免携带右键文件时残留的
    // 旧网格选择）；工具栏触发时读取当前实际选择。
    final isMenuTrigger = location != ScriptMenuLocation.toolbar;
    final groupItems = isMenuTrigger
        ? target.items
        : state.selectedItems.map((i) => itemPayload(state, i)).toList();
    final groupFolders = isMenuTrigger
        ? target.folders
        : state.selectedFolders.map((f) => folderPayload(state, f)).toList();
    final groupFiles = isMenuTrigger
        ? target.files
        : (state.selectedFile != null
              ? [directFilePayload(state, state.selectedFile!)]
              : const <Map<String, dynamic>>[]);

    final panelEntries =
        target.panelEntries ??
        state.selectedBrowserPaths
            .map((path) => filePayloadFromPath(state, path))
            .toList();

    final targetPaths = <String>[];
    for (final list in [target.items, target.folders, target.files]) {
      for (final m in list) {
        final path = m['path'];
        if (path is String && !targetPaths.contains(path)) {
          targetPaths.add(path);
        }
      }
    }

    return {
      'protocolVersion': 1,
      'invocationId': invocationId,
      'language': language,
      'app': {'name': 'Vivy Library', 'version': appVersion},
      'script': {
        'id': manifest.id,
        'version': manifest.version,
        'dir': manifest.packageDir ?? '',
        'dataDir': dataDir,
      },
      'trigger': {'location': location.name, 'action': actionId},
      'library': {
        'root': root,
        'currentDir': currentDir,
        'isSnapshot': state.isSnapshotMode,
      },
      'target': {
        'kind': target.kind?.name ?? 'none',
        'paths': targetPaths,
        'items': target.items,
        'folders': target.folders,
        'files': target.files,
      },
      'selection': {
        'grid': {
          'items': groupItems,
          'folders': groupFolders,
          'files': groupFiles,
        },
        'filePanel': {
          'currentDir': target.panelDir ?? '',
          'entries': panelEntries,
        },
      },
      'params': params,
    };
  }

  static String? currentAppDataDir() => AppDataService.baseDir;
}
