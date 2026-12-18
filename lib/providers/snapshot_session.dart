import '../models/snapshot_meta.dart';
import '../services/snapshot_service.dart';

/// 快照预览会话。
///
/// 只保存“当前是否在快照模式、快照元数据、文件清单、来源数据、格式版本”，
/// 不负责加载/退出流程本身；加载后的树仍由 LibraryState 持有。
class SnapshotSession {
  bool _active = false;
  SnapshotMeta? _meta;
  Map<String, List<SnapshotFileEntry>> _itemFiles = const {};
  Map<String, Map<String, dynamic>> _sourceData = const {};
  int _treeVersion = 1;

  bool get isActive => _active;

  SnapshotMeta? get meta => _meta;

  Map<String, List<SnapshotFileEntry>> get itemFiles => _itemFiles;

  Map<String, Map<String, dynamic>> get sourceData => _sourceData;

  /// 当前快照是否记录了子目录内容（支持逐层下钻）。
  bool get supportsNestedBrowsing =>
      _active && _treeVersion >= SnapshotService.treeVersionWithNested;

  /// 快照是否内联了指定项目的来源数据。
  bool hasSourceFor(String itemPath) => _sourceData.containsKey(itemPath);

  void enter(SnapshotMeta meta, SnapshotTree tree) {
    _active = true;
    _meta = meta;
    _itemFiles = tree.itemFiles;
    _sourceData = tree.sourceData;
    _treeVersion = tree.version;
  }

  /// 资源库组路径被编辑后同步当前快照的 sourcePath。
  void updateMetaSourcePath(String groupId, String newPath) {
    final meta = _meta;
    if (meta == null || meta.groupId != groupId) return;
    _meta = meta.copyWith(sourcePath: newPath);
  }

  void reset() {
    _active = false;
    _meta = null;
    _itemFiles = const {};
    _sourceData = const {};
    _treeVersion = 1;
  }
}
