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
import '../services/script_service.dart';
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
import 'gif_image.dart';
import 'script_result_dialog.dart';
import 'smooth_scroll.dart';
import 'source_manager_page.dart';
import 'version_history_page.dart';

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

  void _showContextMenu(
    BuildContext context,
    _FileEntry file,
    Offset globalPos,
  ) {
    widget.state.selectBrowserForContextMenu(file.path);
    final selected = widget.state.selectedBrowserPaths.toList();
    final isBatch = selected.length > 1;
    final paths = isBatch ? selected : [file.path];

    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        // 文件夹：菜单首项改为"进入文件夹"（在面板内下钻，而不是丢给资源管理器）
        if (!isBatch && file.isDir)
          PopupMenuItem(
            value: 'enter_dir',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.subdirectory_arrow_right, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('enterFolder'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          )
        else
          PopupMenuItem(
            value: 'open',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.open_in_new, size: 14),
                const SizedBox(width: 8),
                Text(
                  isBatch ? Strings.t('open') : Strings.t('defaultOpen'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        if (!isBatch && !file.isDir)
          PopupMenuItem(
            value: 'open_as',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.apps, size: 14),
                const SizedBox(width: 8),
                Text(Strings.t('openAs'), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        const PopupMenuDivider(),
        if (!isBatch)
          PopupMenuItem(
            value: 'rename',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.drive_file_rename_outline, size: 14),
                const SizedBox(width: 8),
                Text(Strings.t('rename'), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        if (!isBatch) const PopupMenuDivider(),
        PopupMenuItem(
          value: 'locate',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.folder_open, size: 14),
              const SizedBox(width: 8),
              Text(
                Strings.t('showInExplorer'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'export',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.file_upload, size: 14),
              const SizedBox(width: 8),
              Text(Strings.t('export'), style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        if (!isBatch)
          PopupMenuItem(
            value: 'properties',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('properties'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        // 来源信息：单选=查看该文件的来源（无条目时可新建）；多选=过滤到
        // 所选文件集合。管理页内始终可"添加来源"。
        PopupMenuItem(
          value: 'source',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.source_outlined, size: 14),
              const SizedBox(width: 8),
              Text(
                Strings.t('sourceInfo'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        ..._buildScriptMenuItems(context),
        if (isBatch) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'deselect',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.deselect, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('deselectAll'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ],
    ).then((value) async {
      if (value == null) return;
      if (!context.mounted) return;
      if (value.startsWith('script:')) {
        final scriptId = value.substring(7);
        final script = widget.scriptService.scripts
            .where((s) => s.id == scriptId)
            .firstOrNull;
        if (script != null) {
          _runScript(context, script, paths);
        }
        return;
      }
      switch (value) {
        case 'enter_dir':
          _enterDir(file.path);
        case 'open':
          {
            // 单个文件夹的"打开"也走面板内下钻（菜单项已替换为"进入文件夹"，
            // 这里保留兜底，避免旧交互路径把文件夹丢给资源管理器）。
            if (!isBatch && file.isDir) {
              _enterDir(file.path);
              break;
            }
            final type = widget.state
                .effectiveInfo(widget.item)
                .type
                .toLowerCase();
            for (final p in paths) {
              if (type == 'edgehtml' && isHtmlFile(p)) {
                widget.onBrowseHtmlFile?.call(p);
              } else if (type == 'markdown' && isMarkdownFile(p)) {
                widget.onBrowseMarkdownFile?.call(p);
              } else {
                _openFile(p);
              }
            }
          }
        case 'open_as':
          final record = await showDialog<ExeRecord>(
            context: context,
            builder: (_) => const ExePickerDialog(),
          );
          if (record != null) {
            SystemShell.openWith(record.path, file.path);
          }
        case 'source':
          await _openSourceManager(
            filterPaths: {
              for (final path in paths)
                SourceService.toRelPath(widget.item.path, path),
            },
          );
        case 'rename':
          _showRenameDialog(context, file);
        case 'locate':
          if (isBatch) {
            // 批量定位到当前浏览目录（可能在子目录内），而非项目根目录
            SystemShell.openDirectory(_currentDir);
          } else {
            SystemShell.revealInExplorer(file.path);
          }
        case 'export':
          await _exportPaths(context, paths);
        case 'properties':
          showDialog(
            context: context,
            builder: (_) => FilePropertiesDialog(file: File(file.path)),
          );
        case 'deselect':
          widget.state.clearBrowserSelection();
      }
    });
  }

  List<PopupMenuEntry<String>> _buildScriptMenuItems(BuildContext context) {
    final scripts = widget.scriptService.scripts
        .where((s) => s.enabled)
        .toList();
    if (scripts.isEmpty) return const [];
    return [
      const PopupMenuDivider(),
      for (final script in scripts)
        PopupMenuItem<String>(
          value: 'script:${script.id}',
          height: 32,
          child: Tooltip(
            waitDuration: Duration.zero,
            message: widget.scriptService.readDescriptionSync(script),
            child: Row(
              children: [
                const Icon(Icons.code, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    script.name,
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  void _runScript(
    BuildContext context,
    ScriptEntry script,
    List<String> paths,
  ) {
    if (script.execMode == ScriptExecMode.terminal) {
      widget.scriptService.executeScriptTerminal(script, paths);
    } else {
      final future = script.execMode == ScriptExecMode.silent
          ? widget.scriptService.executeScriptSilent(script, paths)
          : widget.scriptService.executeScript(script, paths);
      future.then((result) {
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (_) => ScriptResultDialog(result: result),
          );
        }
      });
    }
  }

  void _showRenameDialog(BuildContext context, _FileEntry file) {
    final currentName = _baseName(file.path);
    final dotIndex = currentName.lastIndexOf('.');
    final nameWithoutExt = dotIndex > 0
        ? currentName.substring(0, dotIndex)
        : currentName;

    final ctrl = TextEditingController(text: currentName);
    ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: nameWithoutExt.length,
    );

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(Strings.t('rename'), style: const TextStyle(fontSize: 15)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: Strings.t('newFileName'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onSubmitted: (_) => _doRename(dialogContext, file, ctrl.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(Strings.t('cancel')),
          ),
          FilledButton(
            onPressed: () => _doRename(dialogContext, file, ctrl.text.trim()),
            child: Text(Strings.t('rename')),
          ),
        ],
      ),
    );
  }

  Future<void> _doRename(
    BuildContext dialogContext,
    _FileEntry file,
    String newName,
  ) async {
    if (newName.isEmpty) return;
    Navigator.pop(dialogContext);

    final error = await widget.state.renameFile(file.path, newName);
    if (error != null && dialogContext.mounted) {
      ScaffoldMessenger.of(dialogContext).showSnackBar(
        SnackBar(
          content: Text(
            Strings.tn('renameFailed', {'error': error.toString()}),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _openFile(String path) {
    SystemShell.openPath(path);
  }

  /// 判断是否为网页文件（.html/.htm/.mhtml/.mht），供 edgehtml 类型的
  /// 双击与"打开"路由到内置浏览器。
  bool isHtmlFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.html') ||
        lower.endsWith('.htm') ||
        lower.endsWith('.mhtml') ||
        lower.endsWith('.mht');
  }

  /// 判断是否为 markdown 文档（.md/.markdown），供 markdown 类型的
  /// 双击与"打开"路由到内置浏览器。
  bool isMarkdownFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  /// 导出选中项到用户选择的目录（替代原"拖出"能力）。
  /// 文件直接复制；目录递归复制；遇到同名项跳过以避免覆盖。
  Future<void> _exportPaths(BuildContext context, List<String> paths) async {
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;

    int exported = 0;
    final errors = <String>[];
    for (final src in paths) {
      final dest = p.join(dir, _baseName(src));
      try {
        _copyPath(src, dest);
        exported++;
      } catch (e) {
        errors.add('${_baseName(src)}: $e');
      }
    }

    if (context.mounted) {
      final msg = errors.isEmpty
          ? Strings.tn('exportedToDir', {'n': '$exported', 'dir': dir})
          : Strings.tn('exportedPartial', {
              'ok': '$exported',
              'fail': '${errors.length}',
              'dir': dir,
            });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: errors.isEmpty ? null : Colors.orange.shade700,
        ),
      );
    }
  }

  /// 复制文件或目录到 dest；dest 已存在则跳过。
  void _copyPath(String src, String dest) {
    if (FileSystemEntity.typeSync(src) == FileSystemEntityType.directory) {
      if (Directory(dest).existsSync()) return; // 同名目录跳过
      Directory(dest).createSync(recursive: true);
      for (final entity in Directory(src).listSync()) {
        _copyPath(entity.path, p.join(dest, _baseName(entity.path)));
      }
    } else {
      if (File(dest).existsSync()) return; // 同名文件跳过
      File(src).copySync(dest);
    }
  }

  String _baseName(String fullPath) {
    return fullPath.replaceAll('\\', '/').split('/').last;
  }
}

class _FileGridItem extends StatefulWidget {
  final _FileEntry file;
  final double compactLevel;
  final GifDisplayMode gifMode;

  /// 快照虚拟模式：文件内容不存在，不渲染图片缩略图（只显示图标）。
  final bool virtualMode;
  final bool isSelected;
  final Set<String> selectedPaths;
  final VoidCallback onTap;
  final VoidCallback onCtrlTap;
  final VoidCallback onShiftTap;
  final VoidCallback onDoubleTap;
  final void Function(Offset globalPosition) onRightClick;

  const _FileGridItem({
    super.key,
    required this.file,
    required this.compactLevel,
    required this.gifMode,
    required this.virtualMode,
    required this.isSelected,
    required this.selectedPaths,
    required this.onTap,
    required this.onCtrlTap,
    required this.onShiftTap,
    required this.onDoubleTap,
    required this.onRightClick,
  });

  @override
  State<_FileGridItem> createState() => _FileGridItemState();
}

class _FileGridItemState extends State<_FileGridItem> {
  bool _isHovering = false;
  DateTime? _lastTapTime;

  /// 手动双击判定：300ms 内二次点击触发双击，单击立即响应无延迟。
  void _handleTap() {
    final now = DateTime.now();
    if (_lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 300) {
      _lastTapTime = null;
      widget.onDoubleTap();
      return;
    }
    _lastTapTime = now;
    if (HardwareKeyboard.instance.isControlPressed) {
      widget.onCtrlTap();
    } else if (HardwareKeyboard.instance.isShiftPressed) {
      widget.onShiftTap();
    } else {
      widget.onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    final name = _baseName(widget.file.path);
    final isDir = widget.file.isDir;
    final isImage =
        !isDir &&
        !widget.virtualMode &&
        previewExtensions.any((ext) => name.toLowerCase().endsWith(ext));

    final selectedBorder = widget.isSelected
        ? Border.all(color: cs.primary, width: 1.5)
        : null;
    final selectedBg = widget.isSelected
        ? cs.primary.withValues(alpha: 0.12)
        : (_isHovering
              ? cs.onSurface.withValues(alpha: 0.08)
              : Colors.transparent);

    return MouseRegion(
      // mounted 保护：这些回调运行在 Flutter 的设备更新阶段内，
      // 对已卸载的 State 调 setState 会抛异常，并污染 MouseTracker 的重入
      // 标志位（!_debugDuringDeviceUpdate），使之后的鼠标事件全部失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: _handleTap,
        onSecondaryTapUp: (details) =>
            widget.onRightClick(details.globalPosition),
        child: Tooltip(
          message: name,
          waitDuration: const Duration(milliseconds: 500),
          child: Container(
            decoration: BoxDecoration(
              color: selectedBg,
              border: selectedBorder,
              borderRadius: BorderRadius.circular(6 * c),
            ),
            padding: EdgeInsets.symmetric(vertical: 4 * c),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56 * c,
                  height: 56 * c,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6 * c),
                    color: cs.surfaceContainerHighest,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: isDir
                      ? _buildFileIcon(name, c, isDir: true)
                      : (isImage
                            ? GifImage(
                                file: File(widget.file.path),
                                gifMode: widget.gifMode,
                                cacheWidth: 120,
                                fit: BoxFit.cover,
                                errorBuilder: (_) => _buildFileIcon(name, c),
                              )
                            : _buildFileIcon(name, c)),
                ),
                SizedBox(height: 4 * c),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9 * c,
                      color: widget.isSelected ? cs.primary : cs.onSurface,
                      fontWeight: widget.isSelected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFileIcon(String fileName, double c, {bool isDir = false}) {
    if (isDir) {
      return Icon(Icons.folder, size: 28 * c, color: Colors.amber.shade400);
    }
    final ext = fileName.toLowerCase().split('.').last;
    IconData icon;
    Color color;

    switch (ext) {
      case 'mp4' || 'mkv' || 'avi' || 'mov' || 'wmv':
        icon = Icons.video_file;
        color = Colors.blue.shade400;
      case 'mp3' || 'flac' || 'wav' || 'aac' || 'ogg':
        icon = Icons.audio_file;
        color = Colors.purple.shade400;
      case 'pdf':
        icon = Icons.picture_as_pdf;
        color = Colors.red.shade400;
      case 'zip' || 'rar' || '7z' || 'tar' || 'gz':
        icon = Icons.folder_zip;
        color = Colors.orange.shade400;
      case 'exe' || 'msi' || 'bat' || 'sh':
        icon = Icons.terminal;
        color = Colors.green.shade400;
      case 'txt' || 'md' || 'log':
        icon = Icons.article;
        color = Colors.grey.shade600;
      case 'json' || 'xml' || 'yaml' || 'toml':
        icon = Icons.data_object;
        color = Colors.teal.shade400;
      default:
        icon = Icons.insert_drive_file;
        color = Colors.grey.shade500;
    }

    return Icon(icon, size: 28 * c, color: color);
  }

  String _baseName(String fullPath) {
    return fullPath.replaceAll('\\', '/').split('/').last;
  }
}

/// "返回上一级"磁贴：固定占据网格第一格。
/// 单击即返回，因此嵌入模式（无头部栏）下也有稳定的返回入口。
///
/// 刻意不加 Tooltip / cursor：磁贴自身已有可见文字说明，去掉一层
/// 悬停监听与浮层，缩小切换目录时需要重建的子树。
class _UpGridItem extends StatefulWidget {
  final double compactLevel;
  final String label;
  final VoidCallback onTap;

  const _UpGridItem({
    required this.compactLevel,
    required this.label,
    required this.onTap,
  });

  @override
  State<_UpGridItem> createState() => _UpGridItemState();
}

class _UpGridItemState extends State<_UpGridItem> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      // mounted 保护：鼠标回调运行在 Flutter 的设备更新阶段内，
      // 若对已卸载的 State 调 setState 会抛异常，进而污染 MouseTracker
      // 的重入标志位、导致鼠标整体失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: _isHovering
                ? cs.onSurface.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6 * c),
          ),
          padding: EdgeInsets.symmetric(vertical: 4 * c),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56 * c,
                height: 56 * c,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6 * c),
                  color: cs.surfaceContainerHighest,
                ),
                child: Icon(
                  Icons.arrow_upward,
                  size: 26 * c,
                  color: cs.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 4 * c),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 项目元数据磁贴：替代 `.source/`、`.version_history/` 等隐藏目录出现在
/// 项目根目录的网格中（这些目录本身从普通列表剔除）。
class _MetadataGridItem extends StatefulWidget {
  final double compactLevel;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MetadataGridItem({
    required this.compactLevel,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_MetadataGridItem> createState() => _MetadataGridItemState();
}

class _MetadataGridItemState extends State<_MetadataGridItem> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      // mounted 保护：鼠标回调运行在 Flutter 的设备更新阶段内，
      // 若对已卸载的 State 调 setState 会抛异常，进而污染 MouseTracker
      // 的重入标志位、导致鼠标整体失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: _isHovering
                ? cs.onSurface.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6 * c),
          ),
          padding: EdgeInsets.symmetric(vertical: 4 * c),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56 * c,
                height: 56 * c,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6 * c),
                  color: cs.surfaceContainerHighest,
                ),
                child: Icon(widget.icon, size: 26 * c, color: cs.primary),
              ),
              SizedBox(height: 4 * c),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
