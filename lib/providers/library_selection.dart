import '../models/category_node.dart';
import '../models/direct_file.dart';
import '../models/library_item.dart';

/// 卡片/文件夹/底部文件面板的选中状态。
///
/// 纯状态容器：所有方法只修改内部字段，不调用 `notifyListeners`；
/// 由 LibraryState 在调用后统一通知界面。
class LibrarySelection {
  LibraryItem? _item;
  CategoryNode? _folder;
  DirectFile? _file;

  final Set<String> _itemPaths = {};
  String? _itemAnchorPath;

  final Set<String> _folderPaths = {};
  String? _folderAnchorPath;

  final Set<String> _browserPaths = {};
  String? _browserAnchorPath;

  LibraryItem? get item => _item;
  CategoryNode? get folder => _folder;
  DirectFile? get file => _file;
  Set<String> get itemPaths => Set.unmodifiable(_itemPaths);
  Set<String> get folderPaths => Set.unmodifiable(_folderPaths);
  Set<String> get browserPaths => Set.unmodifiable(_browserPaths);

  bool isItemSelected(String path) => _itemPaths.contains(path);
  bool isFolderSelected(String path) => _folderPaths.contains(path);
  bool isBrowserSelected(String path) => _browserPaths.contains(path);

  /// 左侧分类切换：清空项目/文件夹/底部文件的多选，并回退到 [path] 对应节点。
  ///
  /// 与原有行为一致：不清空 [file] 与项目/文件夹锚点。
  void selectCategory(String? path, CategoryNode root) {
    _item = null;
    _folder = path == null ? null : root.findByPath(path);
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _browserAnchorPath = null;
  }

  /// 目录树定位：清空多选并选中目标文件夹节点。
  ///
  /// 与原有行为一致：不清空 [file] 与项目/文件夹锚点。
  void locateFolder(String folderPath, CategoryNode root) {
    _item = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _browserAnchorPath = null;
    _folder = root.findByPath(folderPath);
  }

  /// class 导航切换：清空项目/文件夹/底部文件多选。
  ///
  /// 与原有行为一致：不清空 [file] 与项目/文件夹锚点。
  void clearForClassChange() {
    _item = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _browserAnchorPath = null;
  }

  void selectItem(LibraryItem item) {
    if (_item?.path != item.path) {
      _browserPaths.clear();
      _browserAnchorPath = null;
    }
    _item = item;
    _folder = null;
    _file = null;
    _itemPaths
      ..clear()
      ..add(item.path);
    _itemAnchorPath = item.path;
    _folderPaths.clear();
  }

  void selectFolder(CategoryNode node) {
    _folder = node;
    _item = null;
    _file = null;
    _itemPaths.clear();
    _folderPaths
      ..clear()
      ..add(node.path);
    _folderAnchorPath = node.path;
    _browserPaths.clear();
    _browserAnchorPath = null;
  }

  void selectFile(DirectFile file) {
    _file = file;
    _item = null;
    _folder = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _browserAnchorPath = null;
  }

  /// 点击网格空白处：清空卡片/文件夹/底部文件选择。
  void clearSelection({CategoryNode? fallbackFolder}) {
    _item = null;
    _file = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _itemAnchorPath = null;
    _folderAnchorPath = null;
    _browserPaths.clear();
    _browserAnchorPath = null;
    _folder = fallbackFolder;
  }

  /// 重新扫描/加载库时清空选择。
  ///
  /// 与原有行为一致：保留 [file] 与项目/文件夹锚点。
  void resetForLibraryLoad() {
    _item = null;
    _folder = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _browserAnchorPath = null;
  }

  /// 仅用于测试/彻底重置。
  void resetAll() {
    _item = null;
    _folder = null;
    _file = null;
    _itemPaths.clear();
    _folderPaths.clear();
    _browserPaths.clear();
    _itemAnchorPath = null;
    _folderAnchorPath = null;
    _browserAnchorPath = null;
  }

  void toggleItem(LibraryItem item) {
    if (_itemPaths.contains(item.path)) {
      _itemPaths.remove(item.path);
      if (_item?.path == item.path) _item = null;
    } else {
      _itemPaths.add(item.path);
      _item = item;
      _itemAnchorPath = item.path;
    }
    _folderPaths.clear();
    _folder = null;
  }

  void selectItemRange(LibraryItem item, List<LibraryItem> currentList) {
    if (_itemAnchorPath == null) {
      selectItem(item);
      return;
    }
    final anchorIndex = currentList.indexWhere(
      (e) => e.path == _itemAnchorPath,
    );
    final targetIndex = currentList.indexWhere((e) => e.path == item.path);
    if (anchorIndex == -1 || targetIndex == -1) {
      selectItem(item);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;
    _itemPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1).map((e) => e.path));
    _item = item;
    _folderPaths.clear();
    _folder = null;
  }

  void selectAllItems(List<LibraryItem> currentList) {
    _itemPaths
      ..clear()
      ..addAll(currentList.map((e) => e.path));
    _item = currentList.isNotEmpty ? currentList.last : null;
    _folderPaths.clear();
    _folder = null;
  }

  void selectItemForContextMenu(LibraryItem item) {
    if (!_itemPaths.contains(item.path)) {
      _itemPaths
        ..clear()
        ..add(item.path);
      _item = item;
      _folderPaths.clear();
      _folder = null;
    }
  }

  void toggleFolder(CategoryNode node) {
    if (_folderPaths.contains(node.path)) {
      _folderPaths.remove(node.path);
      if (_folder?.path == node.path) _folder = null;
    } else {
      _folderPaths.add(node.path);
      _folder = node;
      _folderAnchorPath = node.path;
    }
    _item = null;
    _itemPaths.clear();
  }

  void selectFolderRange(CategoryNode node, List<CategoryNode> currentList) {
    if (_folderAnchorPath == null) {
      selectFolder(node);
      return;
    }
    final anchorIndex = currentList.indexWhere(
      (e) => e.path == _folderAnchorPath,
    );
    final targetIndex = currentList.indexWhere((e) => e.path == node.path);
    if (anchorIndex == -1 || targetIndex == -1) {
      selectFolder(node);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;
    _folderPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1).map((e) => e.path));
    _folder = node;
    _item = null;
    _itemPaths.clear();
  }

  void selectAllFolders(List<CategoryNode> currentList) {
    _folderPaths
      ..clear()
      ..addAll(currentList.map((e) => e.path));
    _folder = currentList.isNotEmpty ? currentList.last : null;
    _item = null;
    _itemPaths.clear();
  }

  void selectFolderForContextMenu(CategoryNode node) {
    if (!_folderPaths.contains(node.path)) {
      _folderPaths
        ..clear()
        ..add(node.path);
      _folder = node;
      _item = null;
      _itemPaths.clear();
    }
  }

  void selectBrowserFile(String path) {
    _browserPaths
      ..clear()
      ..add(path);
    _browserAnchorPath = path;
  }

  void toggleBrowserSelection(String path) {
    if (_browserPaths.contains(path)) {
      _browserPaths.remove(path);
    } else {
      _browserPaths.add(path);
      _browserAnchorPath = path;
    }
  }

  void selectBrowserRange(String path, List<String> currentList) {
    if (_browserAnchorPath == null) {
      selectBrowserFile(path);
      return;
    }
    final anchorIndex = currentList.indexOf(_browserAnchorPath!);
    final targetIndex = currentList.indexOf(path);
    if (anchorIndex == -1 || targetIndex == -1) {
      selectBrowserFile(path);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex < targetIndex ? targetIndex : anchorIndex;
    _browserPaths
      ..clear()
      ..addAll(currentList.sublist(start, end + 1));
  }

  void selectAllBrowserFiles(List<String> currentList) {
    _browserPaths
      ..clear()
      ..addAll(currentList);
    _browserAnchorPath = currentList.isNotEmpty ? currentList.last : null;
  }

  void selectBrowserForContextMenu(String path) {
    if (!_browserPaths.contains(path)) {
      _browserPaths
        ..clear()
        ..add(path);
      _browserAnchorPath = path;
    }
  }

  /// 返回是否确实清空了内容（用于避免无意义的 notifyListeners）。
  bool clearBrowserSelection() {
    if (_browserPaths.isEmpty && _browserAnchorPath == null) return false;
    _browserPaths.clear();
    _browserAnchorPath = null;
    return true;
  }

  /// 项目对象被替换（保存 info、补 uuid）时同步选中的项目。
  void replaceSelectedItem(LibraryItem newItem) {
    if (_item?.path == newItem.path) _item = newItem;
  }

  /// 文件夹对象被替换（保存 info、批量编辑）时同步选中的文件夹。
  void replaceSelectedFolder(String path, CategoryNode? node) {
    if (_folder?.path == path) _folder = node;
  }
}
