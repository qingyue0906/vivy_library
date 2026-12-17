import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../models/library_item.dart';
import '../models/exe_record.dart';
import '../providers/library_state.dart';
import '../services/library_scanner.dart';
import '../services/scripts/script_service.dart';
import '../services/scripts/script_context_builder.dart';
import '../services/settings_service.dart';
import '../services/translations.dart';
import '../services/comic_playlist_service.dart';
import '../services/ebook_service.dart';
import '../services/audio_tag_service.dart';
import '../services/source_service.dart';
import '../services/system_shell.dart';
import '../services/version_service.dart';
import 'exe_picker_dialog.dart';
import 'file_properties_dialog.dart';
import 'compact_level.dart';
import 'app_context_menu.dart';
import 'script_context_menu.dart';
import 'gif_image.dart';
import 'scripts/script_launcher.dart';
import 'smooth_scroll.dart';
import 'source_manager_page.dart';
import 'version_history_page.dart';

part 'file_browser_panel_actions.dart';
part 'file_browser_panel_items.dart';

/// 判断目录在文件浏览器当前设置下是否显示"空状态"（目录不存在 / 为空 /
/// 仅含 Info/Preview/.source 等隐藏系统项）。供父面板决定是否让内容铺满
/// 剩余空间。`.source/` 是来源信息入口，不算业务内容。
bool browserShowsEmptyState(String itemPath, bool showSystemFiles) {
  final dir = Directory(itemPath);
  if (!dir.existsSync()) return true;
  final entries = dir
      .listSync()
      .where((e) => e is File || e is Directory)
      .toList();
  if (entries.isEmpty) return true;
  if (showSystemFiles) return false;
  for (final e in entries) {
    final name = e.path.replaceAll('\\', '/').split('/').last.toLowerCase();
    final isInfo = name == 'info.json';
    final isPreview = previewExtensions.any((ext) => name == 'preview$ext');
    final isSource = name == SourceService.sourceDirName && e is Directory;
    final isVersion = name == VersionService.versionDirName && e is Directory;
    if (!isInfo && !isPreview && !isSource && !isVersion) return false;
  }
  return true;
}

/// 文件面板展示用的轻量条目（磁盘实体或快照虚拟条目的统一抽象）。
class _FileEntry {
  final String path;
  final String name;
  final bool isDir;
  final int sizeInBytes;
  final DateTime modifiedTime;

  const _FileEntry({
    required this.path,
    required this.name,
    required this.isDir,
    this.sizeInBytes = 0,
    required this.modifiedTime,
  });
}

class FileBrowserPanel extends StatefulWidget {
  final LibraryItem item;
  final LibraryState state;
  final ScriptService scriptService;
  final double height;
  final double backgroundOpacity;
  final GifDisplayMode gifMode;
  final VoidCallback? onPlayProject;
  final void Function(String path)? onPlayVideoFile;
  final VoidCallback? onPlayAudioProject;
  final void Function(String path)? onPlayAudioFile;
  final VoidCallback? onReadProject;
  final void Function(String path)? onReadImageFile;
  final VoidCallback? onReadEbookProject;
  final void Function(String path)? onReadEbookFile;
  final VoidCallback? onBrowseHtmlProject;
  final void Function(String path)? onBrowseHtmlFile;
  final VoidCallback? onBrowseMarkdownProject;
  final void Function(String path)? onBrowseMarkdownFile;
  final bool embedded; // 嵌入右侧面板时隐藏无意义的 ✕ 关闭按钮
  final VoidCallback? onFilesImported; // 拖入文件复制完成后回调（用于失效外层空态缓存）
  /// 当前浏览目录变化回调：嵌入右侧面板时外层据此判断"文件"标签页空态。
  final ValueChanged<String>? onDirectoryChanged;

  const FileBrowserPanel({
    super.key,
    required this.item,
    required this.state,
    required this.scriptService,
    this.height = 260,
    this.backgroundOpacity = 1.0,
    this.gifMode = GifDisplayMode.hover,
    this.onPlayProject,
    this.onPlayVideoFile,
    this.onPlayAudioProject,
    this.onPlayAudioFile,
    this.onReadProject,
    this.onReadImageFile,
    this.onReadEbookProject,
    this.onReadEbookFile,
    this.onBrowseHtmlProject,
    this.onBrowseHtmlFile,
    this.onBrowseMarkdownProject,
    this.onBrowseMarkdownFile,
    this.embedded = false,
    this.onFilesImported,
    this.onDirectoryChanged,
  });

  @override
  State<FileBrowserPanel> createState() => _FileBrowserPanelState();
}

class _FileBrowserPanelState extends State<FileBrowserPanel> {
  final FocusNode _focusNode = FocusNode();
  bool _isDragOver = false;

  /// 目录列举结果缓存：拖动底部分隔条时本面板每帧重建，但当前目录
  /// 与 showSystemFiles 不变，故缓存一次即可，避免每帧同步 listSync 读盘造成卡顿。
  /// 缓存键即 [_currentDir]，切换目录后自然失效，无需额外清理。
  String? _rawListPath;
  List<_FileEntry>? _rawListCache;

  /// 目录导航栈：首元素恒为项目根目录，末元素为当前浏览目录。
  /// 用栈而非单一路径，是为了让面包屑与"返回上一级"天然成立，
  /// 同时结构上保证永远不会越出项目根目录。
  final List<String> _dirNavStack = [];

  /// 当前浏览目录。快照模式下恒为项目根目录（快照未记录嵌套目录内容）。
  String get _currentDir =>
      _dirNavStack.isEmpty ? widget.item.path : _dirNavStack.last;

  /// 是否可返回上一级（已在项目根目录时不可返回）。
  bool get _canGoUp => _dirNavStack.length > 1;

  /// 路径归一化：统一分隔符、去尾部斜杠、转小写，用于比较。
  String _normPath(String path) =>
      path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '').toLowerCase();

  /// 目标目录是否位于当前项目子树内（防止导航越出项目根目录）。
  bool _isWithinRoot(String path) {
    final root = _normPath(widget.item.path);
    final target = _normPath(path);
    return target == root || target.startsWith('$root/');
  }

  /// 重置导航栈回项目根目录。
  void _resetNavigation() {
    _dirNavStack
      ..clear()
      ..add(widget.item.path);
    _invalidateRawCache();
  }

  /// 进入子目录。
  ///
  /// 快照模式同样允许下钻（数据来自快照内记录的子目录清单）；但旧格式快照
  /// 只记录了项目顶层，进入任何子目录都只会看到空目录，故直接提示重新创建。
  void _enterDir(String path) {
    if (widget.state.isSnapshotMode &&
        !widget.state.snapshotSupportsNestedBrowsing) {
      _snapshotToast('snapshotNoNestedData');
      return;
    }
    if (!_isWithinRoot(path)) return;
    if (_normPath(path) == _normPath(_currentDir)) return;
    setState(() => _dirNavStack.add(path));
    _afterNavChanged();
  }

  /// 返回上一级（已在根目录时无操作）。
  void _goUp() {
    if (!_canGoUp) return;
    setState(() => _dirNavStack.removeLast());
    _afterNavChanged();
  }

  /// 跳转到导航栈第 [index] 层（点击面包屑）。末层即当前目录，忽略。
  void _navigateToLevel(int index) {
    if (index < 0 || index >= _dirNavStack.length - 1) return;
    setState(() => _dirNavStack.removeRange(index + 1, _dirNavStack.length));
    _afterNavChanged();
  }

  /// 目录切换后的统一善后：失效列举缓存、清空多选（避免残留在旧目录路径上）、
  /// 保持键盘焦点、通知外层当前目录已变化。
  void _afterNavChanged() {
    _invalidateRawCache();
    widget.state.clearBrowserSelection();
    _focusNode.requestFocus();
    widget.onDirectoryChanged?.call(_currentDir);
  }

  /// 快照模式下受限操作统一 toast 提示。
  /// [messageKey] 默认是通用的"不支持此操作"；进入旧格式快照的子目录时
  /// 换成更具体的说明（文案较长，停留久一点）。
  void _snapshotToast([String messageKey = 'snapshotNotSupported']) {
    final isGeneric = messageKey == 'snapshotNotSupported';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(Strings.t(messageKey)),
        duration: Duration(seconds: isGeneric ? 1 : 3),
      ),
    );
  }

  /// 取文件清单：快照模式用快照内记录的只读虚拟列表（仅项目根目录）；
  /// 正常模式按 [_currentDir] 读盘。
  List<_FileEntry> _getRawList() {
    final path = _currentDir;
    if (widget.state.isSnapshotMode) {
      final entries = widget.state.snapshotItemFiles[path] ?? const [];
      return [
          for (final e in entries)
            _FileEntry(
              path: '$path${Platform.pathSeparator}${e.name}',
              name: e.name,
              isDir: e.isDir,
              sizeInBytes: e.sizeInBytes,
              modifiedTime: e.modifiedTime,
            ),
        ]
        // 与正常模式保持一致的排序：文件夹优先，各组内按名称升序。
        ..sort((a, b) {
          if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
          return a.name.compareTo(b.name);
        });
    }
    if (path == _rawListPath && _rawListCache != null) return _rawListCache!;
    final dir = Directory(path);
    if (!dir.existsSync()) {
      _rawListCache = const [];
    } else {
      _rawListCache =
          dir.listSync().where((e) => e is File || e is Directory).map((e) {
              final name = _baseName(e.path);
              final isDir = e is Directory;
              var size = 0;
              DateTime modified = DateTime.now();
              try {
                final stat = e.statSync();
                size = isDir ? 0 : stat.size;
                modified = stat.modified;
              } catch (_) {}
              return _FileEntry(
                path: e.path,
                name: name,
                isDir: isDir,
                sizeInBytes: size,
                modifiedTime: modified,
              );
            }).toList()
            // 文件夹优先（对齐 Windows 资源管理器），各组内按名称升序。
            ..sort((a, b) {
              if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
              return a.name.compareTo(b.name);
            });
    }
    _rawListPath = path;
    return _rawListCache!;
  }

  @override
  void initState() {
    super.initState();
    _resetNavigation();
  }

  /// 两个调用点（底部文件面板 / 右侧"文件"标签页）都用 GlobalKey 持有本面板，
  /// State 会跨选中项目复用，因此切换项目或进出快照模式时必须重置导航栈，
  /// 否则会停留在上一个项目的子目录里。
  @override
  void didUpdateWidget(covariant FileBrowserPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.path != widget.item.path ||
        oldWidget.state.isSnapshotMode != widget.state.isSnapshotMode) {
      _resetNavigation();
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(8);
    if (widget.embedded) {
      // 嵌入右侧面板：无固定高度、无头部栏，高度由内容决定，滚动交给外层。
      return Stack(
        children: [
          _buildFileGrid(context, c, shrinkWrap: true),
          if (_isDragOver)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: cs.primary, width: 2),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Container(
      height: widget.height,
      clipBehavior: _isDragOver ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: widget.backgroundOpacity),
        borderRadius: _isDragOver ? radius : null,
      ),
      child: Stack(
        children: [
          Column(
            children: [
              _buildHeader(context, c),
              Expanded(child: _buildFileGrid(context, c)),
            ],
          ),
          if (_isDragOver)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: cs.primary, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    final selectedCount = widget.state.selectedBrowserPaths.length;
    final itemType = widget.state.effectiveInfo(widget.item).type.toLowerCase();
    return Container(
      height: 30 * c,
      padding: EdgeInsets.symmetric(horizontal: 8 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          if (_canGoUp)
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.arrow_back,
              tooltip: Strings.t('goUpOneLevel'),
              onTap: _goUp,
            )
          else
            Padding(
              padding: EdgeInsets.only(right: 4 * c),
              child: Icon(
                Icons.folder_open,
                size: 12 * c,
                color: cs.onSurfaceVariant,
              ),
            ),
          SizedBox(width: 4 * c),
          Expanded(child: _buildBreadcrumb(c, cs, selectedCount)),
          if (selectedCount > 0)
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.deselect,
              tooltip: Strings.t('deselectAll'),
              onTap: widget.state.clearBrowserSelection,
            ),
          _headerIconButton(
            c: c,
            cs: cs,
            icon: widget.state.showSystemFiles
                ? Icons.visibility_off
                : Icons.visibility,
            tooltip: widget.state.showSystemFiles
                ? Strings.t('hideInfo')
                : Strings.t('showInfo'),
            onTap: widget.state.toggleSystemFiles,
          ),
          if (itemType == 'video' || itemType == 'anime')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.play_arrow,
              tooltip: Strings.t('openProjectVideos'),
              onTap: widget.onPlayProject ?? () {},
            ),
          if (itemType == 'comic' || itemType == 'picture')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.auto_stories,
              tooltip: Strings.t('openProjectComic'),
              onTap: widget.onReadProject ?? () {},
            ),
          if (itemType == 'novel' || itemType == 'book')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.menu_book,
              tooltip: Strings.t('openProjectEbook'),
              onTap: widget.onReadEbookProject ?? () {},
            ),
          if (itemType == 'voice' || itemType == 'music')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.audiotrack,
              tooltip: Strings.t('openProjectAudio'),
              onTap: widget.onPlayAudioProject ?? () {},
            ),
          if (itemType == 'edgehtml')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.html,
              tooltip: Strings.t('openProjectHtml'),
              onTap: widget.onBrowseHtmlProject ?? () {},
            ),
          if (itemType == 'markdown')
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.article,
              tooltip: Strings.t('openProjectMarkdown'),
              onTap: widget.onBrowseMarkdownProject ?? () {},
            ),
          if (!widget.embedded)
            _headerIconButton(
              c: c,
              cs: cs,
              icon: Icons.close,
              tooltip: Strings.t('closePanel'),
              onTap: widget.state.hideFileBrowser,
              iconColor: Colors.red.shade400,
            ),
        ],
      ),
    );
  }

  /// 头部标题：仍在项目根目录时保持原有"「标题」的内容"文案；
  /// 深入子目录后改为"标题 / 子目录 / 子目录"面包屑，点击任一段即回到该层。
  Widget _buildBreadcrumb(double c, ColorScheme cs, int selectedCount) {
    final title = widget.item.info.title;
    final suffix = selectedCount > 0 ? '  ·  $selectedCount' : '';

    if (!_canGoUp) {
      return Text(
        '${Strings.tn('fileContent', {'title': title})}$suffix',
        style: TextStyle(
          fontSize: 11 * c,
          fontWeight: FontWeight.w500,
          color: cs.onSurface,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final children = <Widget>[_crumb(c, cs, title, 0, isLast: false)];
    for (var i = 1; i < _dirNavStack.length; i++) {
      children.add(
        Text(
          ' / ',
          style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
        ),
      );
      children.add(
        _crumb(
          c,
          cs,
          _baseName(_dirNavStack[i]),
          i,
          isLast: i == _dirNavStack.length - 1,
        ),
      );
    }
    if (suffix.isNotEmpty) {
      children.add(
        Text(
          suffix,
          style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
        ),
      );
    }
    // 路径过长时横向可滚动，避免窄面板下溢出。
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _crumb(
    double c,
    ColorScheme cs,
    String text,
    int level, {
    required bool isLast,
  }) {
    final style = TextStyle(
      fontSize: 11 * c,
      fontWeight: isLast ? FontWeight.w500 : FontWeight.normal,
      color: isLast ? cs.onSurface : cs.onSurfaceVariant,
    );
    if (isLast) {
      return Text(text, style: style, maxLines: 1);
    }
    // 与 _headerIconButton 一致：外层包一层透明 Material，保证水波纹有落点
    // （也避免依赖距离很远的祖先 Material）。
    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(4 * c),
      child: InkWell(
        onTap: () => _navigateToLevel(level),
        borderRadius: BorderRadius.circular(4 * c),
        hoverColor: cs.onSurface.withValues(alpha: 0.08),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * c),
          child: Text(text, style: style, maxLines: 1),
        ),
      ),
    );
  }

  Widget _headerIconButton({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(8 * c),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8 * c),
          hoverColor: cs.onSurface.withValues(alpha: 0.08),
          child: Padding(
            padding: EdgeInsets.all(6 * c),
            child: Icon(
              icon,
              size: 16 * c,
              color: iconColor ?? cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  /// 当前浏览目录是否显示"来源信息"入口磁贴：仅项目根目录、且存在
  /// `.source/`（正常模式看磁盘；快照模式看快照是否记录了来源数据）。
  bool _showSourceTile(List<_FileEntry> raw) {
    if (_canGoUp) return false; // .source 只存在于项目根
    if (widget.state.isSnapshotMode) {
      return widget.state.snapshotSourceData.containsKey(widget.item.path);
    }
    return raw.any(
      (e) => e.isDir && e.name.toLowerCase() == SourceService.sourceDirName,
    );
  }

  /// 当前项目是否存在过往版本入口。
  bool _showVersionTile() {
    if (_canGoUp) return false;
    if (widget.state.isSnapshotMode) return false;
    return VersionService.hasVersions(widget.item.path);
  }

  /// 打开项目的来源信息管理页。[filterPaths] 为项目内相对路径过滤
  /// （右键文件进入时传所选文件，磁贴进入时为空显示全部）。
  ///
  /// 注意：本方法会被右键菜单的 `showMenu().then(...)` 异步回调调用，
  /// 那时 `context` 已跨越 async gap，且菜单关闭后组件可能已卸载 ——
  /// 因此进入前先做 mounted 检查，避免对已卸载 State 用 context 抛
  /// "Null check operator used on a null value"（会连带污染 MouseTracker）。
  Future<void> _openSourceManager({Set<String> filterPaths = const {}}) async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await navigator.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SourceManagerPage(
          item: widget.item,
          state: widget.state,
          filterPaths: filterPaths,
        ),
      ),
    );
    // 管理页里可能首次创建了 .source/（或删除了条目），返回后刷新磁贴。
    if (!mounted) return;
    _invalidateRawCache();
    // 同时丢弃「有来源项目」内存缓存：刚创建的 .source/ 不必等下一次整库
    // 重扫就能参与内容筛选、source: 搜索与卡片来源徽章。
    widget.state.invalidateSourceCache();
    setState(() {});
  }

  Future<void> _openVersionHistory() async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => VersionHistoryPage(item: widget.item),
      ),
    );
    if (!mounted) return;
    _invalidateRawCache();
    setState(() {});
  }

  Widget _buildFileGrid(
    BuildContext context,
    double c, {
    bool shrinkWrap = false,
  }) {
    final raw = _getRawList();
    final showSourceTile = _showSourceTile(raw);
    final showVersionTile = _showVersionTile();
    final visible = raw.where((f) {
      final name = _baseName(f.path).toLowerCase();
      // .source/ 与 .version_history/ 不作为普通目录显示：它们被专属磁贴替代
      //（与 showSystemFiles 开关无关）。
      if (f.isDir &&
          (name == SourceService.sourceDirName ||
              name == VersionService.versionDirName)) {
        return false;
      }
      if (widget.state.showSystemFiles) return true;
      final isInfo = name == 'info.json';
      final isPreview = previewExtensions.any((ext) => name == 'preview$ext');
      return !isInfo && !isPreview;
    }).toList();

    // 只有真实文件路径参与全选 / 连选；"返回上一级"与来源磁贴是伪条目，不参与。
    final visiblePaths = visible.map((e) => e.path).toList();
    final canGoUp = _canGoUp;
    final isEmpty = visible.isEmpty;

    final total =
        visible.length +
        (canGoUp ? 1 : 0) +
        (showSourceTile ? 1 : 0) +
        (showVersionTile ? 1 : 0);

    Widget itemBuilder(BuildContext context, int index) {
      var idx = index;
      if (canGoUp) {
        if (idx == 0) {
          return _UpGridItem(
            compactLevel: c,
            label: Strings.t('goUpOneLevel'),
            onTap: _goUp,
          );
        }
        idx--;
      }
      if (showSourceTile) {
        if (idx == 0) {
          return _MetadataGridItem(
            compactLevel: c,
            icon: Icons.source_outlined,
            label: Strings.t('sourceInfo'),
            // 包一层：_openSourceManager 返回 Future，直接当 VoidCallback 传
            // 会让其内部异常变成"未捕获的异步错误"（表现为 Another exception
            // was thrown，且污染后续手势派发）。这里显式捕获并记录。
            onTap: () {
              _openSourceManager().catchError((Object e, StackTrace st) {
                debugPrint('openSourceManager failed: $e\n$st');
              });
            },
          );
        }
        idx--;
      }
      if (showVersionTile) {
        if (idx == 0) {
          return _MetadataGridItem(
            compactLevel: c,
            icon: Icons.history,
            label: Strings.t('versionEntriesTitle'),
            onTap: () {
              _openVersionHistory().catchError((Object e, StackTrace st) {
                debugPrint('openVersionHistory failed: $e\n$st');
              });
            },
          );
        }
        idx--;
      }
      return _buildFileItem(context, visible[idx], c);
    }

    // 按当前目录重建滚动视图：进入/返回目录后滚动位置回到顶部。
    final gridKey = ValueKey('browserGrid:$_currentDir');
    final gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 82 * c,
      mainAxisExtent: 96 * c,
      crossAxisSpacing: 4 * c,
      mainAxisSpacing: 4 * c,
    );
    final gridPadding = EdgeInsets.symmetric(
      horizontal: 8 * c,
      vertical: 6 * c,
    );

    final grid = shrinkWrap
        ? GridView.builder(
            key: gridKey,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: gridPadding,
            gridDelegate: gridDelegate,
            itemCount: total,
            itemBuilder: itemBuilder,
          )
        : SmoothScroll(
            builder: (context, controller, physics) => GridView.builder(
              key: gridKey,
              controller: controller,
              physics: physics,
              padding: gridPadding,
              gridDelegate: gridDelegate,
              itemCount: total,
              itemBuilder: itemBuilder,
            ),
          );

    // 空态与非空态的内容必须不同：空态【绝不能】出现 viewport 或 LayoutBuilder，
    // 详见 [_buildEmptyContent] 的说明。
    final content = isEmpty
        ? _buildEmptyContent(c, canGoUp, showSourceTile, showVersionTile)
        : grid;

    // 点击空白处清除选中；键盘见 [_onBrowserKey]。
    // Focus 在空态下同样保留：既让 _focusNode 始终挂载，也保证空目录里
    // 仍可用 Backspace/Esc 返回上一级。
    final interactive = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _focusNode.requestFocus();
        widget.state.clearBrowserSelection();
      },
      child: content,
    );

    return _buildDropTarget(
      c,
      Focus(
        focusNode: _focusNode,
        onKeyEvent: (node, event) => _onBrowserKey(event, visiblePaths),
        child: interactive,
      ),
      visiblePaths,
    );
  }

  /// 空目录内容（目录为空 / 不存在 / 仅含 Info·Preview 等隐藏文件）。
  ///
  /// 这里【不能】使用 viewport（GridView/ListView/SingleChildScrollView）或
  /// [LayoutBuilder]，两者都必须支持返回固有尺寸（intrinsic）：
  /// - 详情面板「文件」标签页在空态时用 `SliverFillRemaining(hasScrollBody: false)`
  ///   包住本面板，该 sliver 的 performLayout 会对子节点调用
  ///   `getMaxIntrinsicHeight()`；
  /// - 而 `RenderShrinkWrappingViewport`（shrinkWrap 的网格）与 `LayoutBuilder`
  ///   都不支持 intrinsic，会直接抛 FlutterError（"…does not support returning
  ///   intrinsic dimensions."）。
  ///
  /// 一旦布局期抛错，渲染树会处于不一致状态，紧随其后的 post-frame
  /// `MouseTracker.updateAllDevices()` 命中该树时再次抛异常，使
  /// `_debugDuringDeviceUpdate` 永久卡在 true —— 之后每个鼠标事件都在派发手势前
  /// 抛断言，表现为鼠标整体失效、界面"卡死"。
  ///
  /// 因此空态只用 Align / Padding / Column(mainAxisSize.min) 这类
  /// 支持 intrinsic 且不依赖父级约束的布局。
  Widget _buildEmptyContent(
    double c,
    bool canGoUp,
    bool showSourceTile,
    bool showVersionTile,
  ) {
    // 快照模式下原目录必然不存在，统一显示"无文件"而非"文件夹不存在"。
    final dirMissing =
        !widget.state.isSnapshotMode && !Directory(_currentDir).existsSync();
    final hint = Text(
      dirMissing ? Strings.t('folderNotExist') : Strings.t('noFiles'),
      style: TextStyle(color: Colors.grey.shade500, fontSize: 12 * c),
    );
    final metadataTiles = <Widget>[
      if (showSourceTile)
        _MetadataGridItem(
          compactLevel: c,
          icon: Icons.source_outlined,
          label: Strings.t('sourceInfo'),
          onTap: () {
            _openSourceManager().catchError((Object e, StackTrace st) {
              debugPrint('openSourceManager failed: $e\n$st');
            });
          },
        ),
      if (showVersionTile)
        _MetadataGridItem(
          compactLevel: c,
          icon: Icons.history,
          label: Strings.t('versionEntriesTitle'),
          onTap: () {
            _openVersionHistory().catchError((Object e, StackTrace st) {
              debugPrint('openVersionHistory failed: $e\n$st');
            });
          },
        ),
    ];
    // 项目根目录空但有来源/版本数据：仍给出对应磁贴入口。
    // 磁贴用 Align/Padding/Column(min) 摆放——空态布局必须支持固有尺寸，
    // 不能出现 viewport / LayoutBuilder（详见上方注释）。
    if (!canGoUp && metadataTiles.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 4 * c,
              runSpacing: 4 * c,
              alignment: WrapAlignment.center,
              children: [
                for (final tile in metadataTiles)
                  SizedBox(width: 82 * c, height: 96 * c, child: tile),
              ],
            ),
            SizedBox(height: 8 * c),
            hint,
          ],
        ),
      );
    }
    if (!canGoUp) return Center(child: hint);
    // 子目录为空时仍要给出返回入口，否则用户被困在该层级。
    // 磁贴按网格单元尺寸摆放，与网格态视觉一致。
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: EdgeInsets.all(8 * c),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 82 * c,
              height: 96 * c,
              child: _UpGridItem(
                compactLevel: c,
                label: Strings.t('goUpOneLevel'),
                onTap: _goUp,
              ),
            ),
            SizedBox(height: 8 * c),
            hint,
          ],
        ),
      ),
    );
  }

  /// 文件浏览区键盘：
  /// - Ctrl+A 全选；
  /// - Backspace / Esc / Alt+← 返回上一级；
  /// - Enter 打开选中项（文件夹则进入下一级）。
  KeyEventResult _onBrowserKey(KeyEvent event, List<String> visiblePaths) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final kb = HardwareKeyboard.instance;

    if (key == LogicalKeyboardKey.keyA && kb.isControlPressed) {
      widget.state.selectAllBrowserFiles(visiblePaths);
      return KeyEventResult.handled;
    }

    final wantsUp =
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.escape ||
        (key == LogicalKeyboardKey.arrowLeft && kb.isAltPressed);
    if (wantsUp) {
      if (!_canGoUp) return KeyEventResult.ignored;
      _goUp();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final selected = widget.state.selectedBrowserPaths;
      if (selected.length != 1) return KeyEventResult.ignored;
      _FileEntry? entry;
      for (final e in _getRawList()) {
        if (e.path == selected.first) {
          entry = e;
          break;
        }
      }
      if (entry == null) return KeyEventResult.ignored;
      _activateFile(entry);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  /// 拖入文件后清空目录列举缓存，让下一次 build 重新读盘。
  void _invalidateRawCache() {
    _rawListPath = null;
    _rawListCache = null;
  }

  /// 用 DropTarget 包裹：拖入文件即复制到 item.path。
  Widget _buildDropTarget(double c, Widget child, List<String> visiblePaths) {
    // 快照模式只读：不接收拖放
    if (widget.state.isSnapshotMode) return child;
    return DropTarget(
      onDragEntered: (_) {
        if (widget.state.modalDropActive) return;
        setState(() => _isDragOver = true);
      },
      onDragExited: (_) => setState(() => _isDragOver = false),
      onDragDone: (detail) async {
        setState(() => _isDragOver = false);
        if (widget.state.modalDropActive) return;
        final paths = detail.files.map((f) => f.path).toList();
        if (paths.isNotEmpty) {
          // 等待复制真正完成、文件落盘后再失效目录列举缓存并强制重建。
          // 不能在复制前失效：复制期间的中间重建会把仍为空的目录重新写回
          // 缓存，导致复制完成后 listSync 命中陈旧空缓存、新文件不显示。
          // 目标是当前浏览目录（可能位于子目录内），而非项目根目录。
          await widget.state.copyFilesToDirectory(paths, _currentDir);
          _invalidateRawCache();
          if (mounted) setState(() {});
          widget.onFilesImported?.call();
        }
      },
      child: child,
    );
  }

  Widget _buildFileItem(BuildContext context, _FileEntry file, double c) {
    return _FileGridItem(
      // 按路径取 key：切换目录时同名文件不会复用上一层的悬停/双击计时状态。
      key: ValueKey('browserFile:${file.path}'),
      file: file,
      compactLevel: c,
      gifMode: widget.gifMode,
      virtualMode: widget.state.isSnapshotMode,
      isSelected: widget.state.isBrowserSelected(file.path),
      selectedPaths: widget.state.selectedBrowserPaths,
      onTap: () {
        _focusNode.requestFocus();
        widget.state.setSelectedBrowserFile(file.path);
      },
      onCtrlTap: () {
        _focusNode.requestFocus();
        widget.state.toggleBrowserSelection(file.path);
      },
      onShiftTap: () {
        _focusNode.requestFocus();
        final list = _getRawList().map((e) => e.path).toList();
        widget.state.selectBrowserRange(file.path, list);
      },
      onDoubleTap: () => _activateFile(file),
      onRightClick: (globalPos) {
        // 快照模式只读：右键不弹操作菜单，统一 toast 提示
        if (widget.state.isSnapshotMode) {
          _snapshotToast();
          return;
        }
        _showContextMenu(context, file, globalPos);
      },
    );
  }

  /// 双击 / Enter 的激活逻辑：文件夹进入下一级，文件按项目类型路由到内置查看器，
  /// 其余交给系统默认程序。
  void _activateFile(_FileEntry file) {
    // 目录：面板内下钻（快照模式下也允许，能否下钻见 _enterDir）
    if (file.isDir) {
      _enterDir(file.path);
      return;
    }
    // 快照模式只读：不打开文件
    if (widget.state.isSnapshotMode) {
      _snapshotToast();
      return;
    }
    final ext = file.path.toLowerCase().split('.').last;
    final isVid = const {
      'mp4',
      'mkv',
      'avi',
      'mov',
      'wmv',
      'flv',
      'webm',
      'm4v',
    }.contains(ext);
    final isAud = AudioTagService.isAudioFile(file.path);
    final itemType = widget.state.effectiveInfo(widget.item).type.toLowerCase();
    if (itemType == 'markdown' && isMarkdownFile(file.path)) {
      // markdown 类型下的文档文件双击用内置浏览器打开（优先于电子书阅读器）
      widget.onBrowseMarkdownFile?.call(file.path);
    } else if (EbookService.isReadableFile(file.path)) {
      // 电子书文件（txt/epub/pdf/md）双击直接用内置阅读器打开。
      widget.onReadEbookFile?.call(file.path);
    } else if ((itemType == 'video' || itemType == 'anime') && isVid) {
      widget.onPlayVideoFile?.call(file.path);
    } else if ((itemType == 'voice' || itemType == 'music') && isAud) {
      widget.onPlayAudioFile?.call(file.path);
    } else if ((itemType == 'comic' || itemType == 'picture') &&
        ComicPlaylistService.isReadableFile(file.path)) {
      widget.onReadImageFile?.call(file.path);
    } else if (itemType == 'edgehtml' && isHtmlFile(file.path)) {
      widget.onBrowseHtmlFile?.call(file.path);
    } else {
      _openFile(file.path);
    }
  }
}
