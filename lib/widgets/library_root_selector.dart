import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/library_root.dart';
import '../providers/library_state.dart';
import '../services/library_root_service.dart';
import 'dart:io';
import '../services/translations.dart';
import 'compact_level.dart';
import 'smooth_scroll.dart';
import 'snapshot_panel.dart';

/// 顶部"资源库选择"按钮 + 浮层。
/// 按钮本身用 CompositedTransformTarget 包裹作为锚点,
/// 点击后通过 Overlay 插入一个紧贴按钮下方的浮层(搜索 + 列表 + 打开其他)。
/// 左键弹出资源库列表；右键弹出快照面板（创建快照 / 选择快照 / 管理所有快照）。
class LibraryRootSelector extends StatefulWidget {
  final LibraryState state;
  final void Function(String path) onRootSelected;

  const LibraryRootSelector({
    super.key,
    required this.state,
    required this.onRootSelected,
  });

  @override
  State<LibraryRootSelector> createState() => _LibraryRootSelectorState();
}

class _LibraryRootSelectorState extends State<LibraryRootSelector> {
  final LibraryRootService _service = LibraryRootService();
  List<LibraryRoot> _allRoots = [];

  String get _currentPath => widget.state.currentRootPath;

  @override
  void initState() {
    super.initState();
    _loadRoots();
  }

  Future<void> _loadRoots() async {
    final roots = await _service.loadAll();
    if (mounted) setState(() => _allRoots = roots);
  }

  void _showPanel() {
    showGeneralDialog(
      context: context,
      barrierLabel: Strings.t('librarySelector'),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.05),
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 65, left: 8),
            child: _LibraryRootPanel(
              currentPath: _currentPath,
              onSelect: (path) {
                widget.onRootSelected(path);
                Navigator.of(context).pop();
              },
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    ).then((_) => _loadRoots());
  }

  /// 右键弹出快照面板。
  void _showSnapshotPanel() {
    showGeneralDialog(
      context: context,
      barrierLabel: Strings.t('snapshotManagement'),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.05),
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 65, left: 8),
            child: SnapshotPanel(state: widget.state),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(4 * c),
      child: GestureDetector(
        // 右键打开快照面板；左键由 InkWell 处理（不同按键，手势不冲突）
        onSecondaryTap: _showSnapshotPanel,
        child: InkWell(
          onTap: _showPanel,
          borderRadius: BorderRadius.circular(4 * c),
          hoverColor: cs.onSurface.withValues(alpha: 0.08),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 8 * c, vertical: 4 * c),
            child: Row(
              children: [
                Icon(
                  widget.state.isSnapshotMode
                      ? Icons.photo_camera
                      : Icons.video_library,
                  size: 12 * c,
                  color: widget.state.isSnapshotMode
                      ? Colors.amber.shade700
                      : cs.onSurfaceVariant,
                ),
                SizedBox(width: 4 * c),
                Expanded(
                  child: Text(
                    _displayLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
                  ),
                ),
                SizedBox(width: 2 * c),
                Icon(
                  Icons.arrow_drop_down,
                  size: 14 * c,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _displayLabel() {
    // 快照模式下显示快照名（带标记），让用户一眼区分当前查看的是快照
    if (widget.state.isSnapshotMode && widget.state.activeSnapshot != null) {
      return '[${Strings.t('snapshot')}] ${widget.state.activeSnapshot!.name}';
    }
    if (_currentPath.isEmpty) return Strings.t('selectLibrary');
    final match = _allRoots.where((r) => r.path == _currentPath).toList();
    if (match.isNotEmpty && match.first.name.isNotEmpty)
      return match.first.name;
    final segments = _currentPath.replaceAll('\\', '/').split('/');
    return segments.last;
  }
}

/// 浮层内部的实际内容:搜索框 + 已添加资源库列表 + 打开其他资源库按钮
class _LibraryRootPanel extends StatefulWidget {
  final String currentPath;
  final void Function(String path) onSelect;
  final VoidCallback onClose;

  const _LibraryRootPanel({
    required this.currentPath,
    required this.onSelect,
    required this.onClose,
  });

  @override
  State<_LibraryRootPanel> createState() => _LibraryRootPanelState();
}

class _LibraryRootPanelState extends State<_LibraryRootPanel> {
  final LibraryRootService _service = LibraryRootService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<LibraryRoot> _allRoots = [];
  bool _isLoading = true;
  String? _expandedPath;
  String? _renamingPath; // 当前正在原地重命名的项,null 表示没有
  final TextEditingController _renameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRoots();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _renameCtrl.dispose(); // 新增
    super.dispose();
  }

  Future<void> _loadRoots() async {
    final roots = await _service.loadAll();
    setState(() {
      _allRoots = roots;
      _isLoading = false;
    });
  }

  List<LibraryRoot> get _filteredRoots {
    final query = _searchCtrl.text.trim().toLowerCase();
    if (query.isEmpty) return _allRoots;
    return _allRoots
        .where(
          (r) =>
              r.name.toLowerCase().contains(query) ||
              r.path.toLowerCase().contains(query),
        )
        .toList();
  }

  Future<void> _openOtherLibrary() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: Strings.t('selectLibraryDir'),
    );
    if (path == null) return;

    final name = path.replaceAll('\\', '/').split('/').last;
    final newRoot = LibraryRoot(name: name, path: path);
    final updated = await _service.addRoot(newRoot);

    setState(() => _allRoots = updated);
    widget.onSelect(path);
  }

  Future<void> _removeRoot(LibraryRoot root) async {
    setState(() => _expandedPath = null);
    final updated = await _service.removeRoot(root.path);
    setState(() => _allRoots = updated);
  }

  void _startRename(LibraryRoot root) {
    setState(() {
      _expandedPath = null; // 进入重命名时,收起菜单
      _renamingPath = root.path;
      _renameCtrl.text = root.name;
    });
  }

  void _cancelRename() {
    setState(() => _renamingPath = null);
  }

  Future<void> _confirmRename(LibraryRoot root) async {
    final newName = _renameCtrl.text.trim();
    setState(() => _renamingPath = null);

    if (newName.isEmpty || newName == root.name) return;

    final updated = await _service.renameRoot(root.path, newName);
    setState(() => _allRoots = updated);
  }

  void _toggleExpanded(String path) {
    setState(() {
      _expandedPath = _expandedPath == path ? null : path;
    });
  }

  /// 搜索过滤生效时禁止拖拽（过滤后索引与底层列表不对应，避免误排）。
  bool get _draggingEnabled => _searchCtrl.text.trim().isEmpty;

  /// 拖拽重排：移动底层列表后立即持久化（saveAll 按数组顺序写入）。
  Future<void> _onReorder(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    final item = _allRoots.removeAt(oldIndex);
    _allRoots.insert(newIndex, item);
    await _service.saveAll(_allRoots);
    if (mounted) setState(() {});
  }

  Widget _buildTile(LibraryRoot root, {Widget? dragHandle}) {
    return _RootListTile(
      key: ValueKey(root.path),
      root: root,
      isCurrent: root.path == widget.currentPath,
      isExpanded: _expandedPath == root.path,
      isRenaming: _renamingPath == root.path,
      renameController: _renameCtrl,
      dragHandle: dragHandle,
      onSelect: () => widget.onSelect(root.path),
      onToggleExpanded: () => _toggleExpanded(root.path),
      onStartRename: () => _startRename(root),
      onConfirmRename: () => _confirmRename(root),
      onCancelRename: _cancelRename,
      onRemove: () => _removeRoot(root),
      onOpenExplorer: () => Process.run('explorer', [root.path]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 320,
        constraints: const BoxConstraints(maxHeight: 360),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: _isLoading
            ? const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: Strings.t('searchLibrary'),
                        prefixIcon: const Icon(Icons.search, size: 16),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Flexible(
                    child: _filteredRoots.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              _allRoots.isEmpty
                                  ? Strings.t('noLibraries')
                                  : Strings.t('noMatch'),
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          )
                        // 搜索过滤时用普通 ListView（禁拖拽）；否则用
                        // ReorderableListView.builder 支持拖拽手柄重排
                        : SmoothScroll(
                            builder: (context, controller, physics) =>
                                _draggingEnabled
                                ? ReorderableListView.builder(
                                    scrollController: controller,
                                    physics: physics,
                                    buildDefaultDragHandles: false,
                                    onReorder: _onReorder,
                                    proxyDecorator: (child, index, animation) {
                                      final cs = Theme.of(context).colorScheme;
                                      return Material(
                                        color: cs.surfaceContainerHigh,
                                        elevation: 4,
                                        borderRadius: BorderRadius.circular(8),
                                        child: child,
                                      );
                                    },
                                    itemCount: _filteredRoots.length,
                                    itemBuilder: (context, i) => _buildTile(
                                      _filteredRoots[i],
                                      dragHandle: ReorderableDragStartListener(
                                        index: i,
                                        child: Icon(
                                          Icons.folder,
                                          size: 16,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  )
                                : ListView(
                                    controller: controller,
                                    physics: physics,
                                    shrinkWrap: true,
                                    children: [
                                      for (final root in _filteredRoots)
                                        _buildTile(root),
                                    ],
                                  ),
                          ),
                  ),
                  const Divider(height: 1),
                  InkWell(
                    onTap: _openOtherLibrary,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.create_new_folder_outlined,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            Strings.t('openOtherLibrary'),
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// 单个资源库列表项。点击 more 按钮时,在这一项下方原地展开菜单选项,
/// 不依赖 Overlay/LayerLink,彻底规避列表项被回收导致的渲染崩溃问题。
/// [dragHandle] 为拖拽重排手柄（搜索过滤时为空，该项不可拖）。
class _RootListTile extends StatelessWidget {
  final LibraryRoot root;
  final bool isCurrent;
  final bool isExpanded;
  final bool isRenaming;
  final TextEditingController renameController;
  final Widget? dragHandle;
  final VoidCallback onSelect;
  final VoidCallback onToggleExpanded;
  final VoidCallback onStartRename;
  final VoidCallback onConfirmRename;
  final VoidCallback onCancelRename;
  final VoidCallback onRemove;
  final VoidCallback onOpenExplorer;

  const _RootListTile({
    super.key,
    required this.root,
    required this.isCurrent,
    required this.isExpanded,
    required this.isRenaming,
    required this.renameController,
    this.dragHandle,
    required this.onSelect,
    required this.onToggleExpanded,
    required this.onStartRename,
    required this.onConfirmRename,
    required this.onCancelRename,
    required this.onRemove,
    required this.onOpenExplorer,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        ListTile(
          dense: true,
          selected: isCurrent,
          selectedTileColor: cs.primaryContainer.withValues(alpha: 0.4),
          // 有拖拽手柄时文件夹图标即手柄（仅按住可拖），无手柄时恢复普通图标
          leading:
              dragHandle ??
              Icon(Icons.folder, size: 16, color: cs.onSurfaceVariant),
          title: Text(root.name, style: const TextStyle(fontSize: 12.5)),
          subtitle: Text(
            root.path,
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: onSelect,
          trailing: InkWell(
            onTap: onToggleExpanded,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                isExpanded ? Icons.expand_less : Icons.expand_more,
                size: 16,
              ),
            ),
          ),
        ),

        AnimatedSize(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          child: isRenaming
              ? _buildRenameRow(context)
              : (isExpanded
                    ? _buildMenu(context)
                    : const SizedBox(width: double.infinity)),
        ),
      ],
    );
  }

  Widget _buildRenameRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: renameController,
                autofocus: true,
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: Strings.t('libraryDisplayName'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onSubmitted: (_) => onConfirmRename(),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.check, size: 16, color: Colors.green),
              onPressed: onConfirmRename,
              tooltip: Strings.t('save'),
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16, color: Colors.grey),
              onPressed: onCancelRename,
              tooltip: Strings.t('cancel'),
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      child: Column(
        children: [
          _menuItem(
            context,
            icon: Icons.drive_file_rename_outline,
            label: Strings.t('renameLibrary'),
            onTap: onStartRename,
          ),
          Divider(height: 1, color: cs.outlineVariant),
          _menuItem(
            context,
            icon: Icons.folder_open,
            label: Strings.t('openInExplorer'),
            onTap: onOpenExplorer,
          ),
          _menuItem(
            context,
            icon: Icons.delete_outline,
            label: Strings.t('removeFromList'),
            onTap: onRemove,
            isDestructive: true,
          ),
        ],
      ),
    );
  }

  Widget _menuItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final color = isDestructive ? Colors.red : cs.onSurface;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 32, right: 12, top: 9, bottom: 9),
        child: Row(
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontSize: 12.5, color: color)),
          ],
        ),
      ),
    );
  }
}
