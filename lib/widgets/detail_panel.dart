import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../models/item_info.dart';
import '../models/library_item.dart';
import '../models/category_node.dart';
import '../models/direct_file.dart';
import '../models/subproject_entry.dart';
import '../providers/library_state.dart';
import '../services/library_scanner.dart' show previewExtensions;
import '../services/script_service.dart';
import '../services/subproject_service.dart';
import '../services/settings_service.dart';
import '../services/system_shell.dart';
import '../services/translations.dart';
import '../utils/formatters.dart';
import 'compact_level.dart';
import 'drag_select.dart';
import 'file_browser_panel.dart';
import 'smooth_scroll.dart';

part 'detail_panel_overview.dart';
part 'detail_panel_metadata.dart';
part 'detail_panel_files.dart';
part 'detail_panel_related.dart';
part 'detail_panel_cards.dart';

/// 详情面板的四个标签页。
enum _DetailTab { overview, metadata, files, related }

class DetailPanel extends StatefulWidget {
  final LibraryItem? item;
  final ItemInfo? effectiveInfo; // 有效 info（含父文件夹继承 + 硬编码保底）
  final CategoryNode? folder;
  final DirectFile? file;
  final double backgroundOpacity;
  final void Function(String uuid)? onReferenceTap;
  final void Function(SubprojectEntry entry)? onSubprojectTap;
  final void Function(String query)? onSearchByQuery;
  final bool showBottomFilePanel; // 关闭时文件浏览区嵌入"文件"标签页底部
  final bool keepDetailTabOnSelection; // 切换选中时保持当前标签页
  final ValueListenable<bool>? dragSelect; // 全局拖选会话（设置开启时传入）
  final LibraryState? state;
  final ScriptService? scriptService;
  final GifDisplayMode gifMode;
  final void Function(LibraryItem item, {String? startPath})? onOpenVideoPlayer;
  final void Function(LibraryItem item, {String? startPath})? onOpenAudioPlayer;
  final void Function(LibraryItem item, {String? startPath})? onOpenComicReader;
  final void Function(LibraryItem item, {String? startPath})? onOpenEbookReader;
  final void Function(LibraryItem item, {String? startPath})? onOpenEdgeHtml;
  final void Function(LibraryItem item, {String? startPath})? onOpenMarkdown;

  const DetailPanel({
    super.key,
    this.item,
    this.effectiveInfo,
    this.folder,
    this.file,
    this.backgroundOpacity = 1.0,
    this.onReferenceTap,
    this.onSubprojectTap,
    this.onSearchByQuery,
    this.showBottomFilePanel = true,
    this.keepDetailTabOnSelection = false,
    this.dragSelect,
    this.state,
    this.scriptService,
    this.gifMode = GifDisplayMode.hover,
    this.onOpenVideoPlayer,
    this.onOpenAudioPlayer,
    this.onOpenComicReader,
    this.onOpenEbookReader,
    this.onOpenEdgeHtml,
    this.onOpenMarkdown,
  });

  @override
  State<DetailPanel> createState() => _DetailPanelState();
}

class _DetailPanelState extends State<DetailPanel> {
  /// 跨选中切换保留的标签页（按枚举存储，跨类型切换自动兜底）。
  _DetailTab? _lastTab;

  void _onTabSelected(_DetailTab tab) {
    _lastTab = tab;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 以选择对象身份作为 key，切换选中项时重建内部 TabController，
    // 避免标签页数量变化导致的断言错误。
    // showBottomFilePanel 也纳入 key：设置切换该开关后标签页数量变化，
    // 需要重建以匹配新的 TabController 长度。
    final selectionKey = Object.hash(
      widget.item?.path,
      widget.folder?.path,
      widget.file?.path,
      widget.showBottomFilePanel,
    );
    return Container(
      color: cs.surfaceContainerLow.withValues(alpha: widget.backgroundOpacity),
      child: _DetailPanelBody(
        key: ValueKey(selectionKey),
        item: widget.item,
        effectiveInfo: widget.effectiveInfo,
        folder: widget.folder,
        file: widget.file,
        onReferenceTap: widget.onReferenceTap,
        onSubprojectTap: widget.onSubprojectTap,
        onSearchByQuery: widget.onSearchByQuery,
        keepDetailTab: widget.keepDetailTabOnSelection,
        lastTab: _lastTab,
        onTabSelected: _onTabSelected,
        dragSelect: widget.dragSelect,
        showBottomFilePanel: widget.showBottomFilePanel,
        backgroundOpacity: widget.backgroundOpacity,
        state: widget.state,
        scriptService: widget.scriptService,
        gifMode: widget.gifMode,
        onOpenVideoPlayer: widget.onOpenVideoPlayer,
        onOpenAudioPlayer: widget.onOpenAudioPlayer,
        onOpenComicReader: widget.onOpenComicReader,
        onOpenEbookReader: widget.onOpenEbookReader,
        onOpenEdgeHtml: widget.onOpenEdgeHtml,
        onOpenMarkdown: widget.onOpenMarkdown,
      ),
    );
  }
}

class _DetailPanelBody extends StatefulWidget {
  final LibraryItem? item;
  final ItemInfo? effectiveInfo;
  final CategoryNode? folder;
  final DirectFile? file;
  final void Function(String uuid)? onReferenceTap;
  final void Function(SubprojectEntry entry)? onSubprojectTap;
  final void Function(String query)? onSearchByQuery;
  final bool keepDetailTab;
  final _DetailTab? lastTab;
  final void Function(_DetailTab tab)? onTabSelected;
  final ValueListenable<bool>? dragSelect;
  final bool showBottomFilePanel;
  final double backgroundOpacity;
  final LibraryState? state;
  final ScriptService? scriptService;
  final GifDisplayMode gifMode;
  final void Function(LibraryItem item, {String? startPath})? onOpenVideoPlayer;
  final void Function(LibraryItem item, {String? startPath})? onOpenAudioPlayer;
  final void Function(LibraryItem item, {String? startPath})? onOpenComicReader;
  final void Function(LibraryItem item, {String? startPath})? onOpenEbookReader;
  final void Function(LibraryItem item, {String? startPath})? onOpenEdgeHtml;
  final void Function(LibraryItem item, {String? startPath})? onOpenMarkdown;

  const _DetailPanelBody({
    super.key,
    this.item,
    this.effectiveInfo,
    this.folder,
    this.file,
    this.onReferenceTap,
    this.onSubprojectTap,
    this.onSearchByQuery,
    this.keepDetailTab = false,
    this.lastTab,
    this.onTabSelected,
    this.dragSelect,
    this.showBottomFilePanel = true,
    this.backgroundOpacity = 1.0,
    this.state,
    this.scriptService,
    this.gifMode = GifDisplayMode.hover,
    this.onOpenVideoPlayer,
    this.onOpenAudioPlayer,
    this.onOpenComicReader,
    this.onOpenEbookReader,
    this.onOpenEdgeHtml,
    this.onOpenMarkdown,
  });

  @override
  State<_DetailPanelBody> createState() => _DetailPanelBodyState();
}

class _DetailPanelBodyState extends State<_DetailPanelBody>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  /// 嵌入文件浏览器的稳定 key：空态→非空态切换时结构会从 SliverFillRemaining
  /// 变为 SliverToBoxAdapter+Column，导致 FileBrowserPanel 在元素树中的位置
  /// 改变。若无 key，其 State（含 DropTarget 全局监听）会被销毁重建，desktop_drop
  /// 的全局监听器在 dispose→re-register 时序下会破坏后续拖入；用 GlobalKey
  /// 保持元素复用即可让拖入持续可用（与底部文件面板的 _panelKey 同理）。
  final GlobalKey _embeddedBrowserKey = GlobalKey();

  bool get _isItem => widget.item != null;
  bool get _isFolder => widget.folder != null;
  bool get _isFile => widget.file != null;

  /// 空态判断缓存：文件标签页在项目为空时用 SliverFillRemaining 铺满剩余空间。
  /// 与 FileBrowserPanel 的读盘缓存一样，按当前目录 + showSystemFiles 缓存，
  /// 避免面板每帧重建时反复 listSync 读盘。
  String? _filesEmptyKey;
  bool _filesTabEmpty = false;

  /// 嵌入文件浏览器当前浏览的目录（由面板 onDirectoryChanged 上报）。
  /// 用户在标签页内下钻子目录后，空态必须按该目录判断，
  /// 否则"根目录非空、当前子目录为空"时会退化成一小块拖放区。
  String? _embeddedCurrentDir;

  bool _isFilesTabEmpty() {
    final it = widget.item;
    if (it == null) return false;
    if (widget.showBottomFilePanel) return false;
    final st = widget.state;
    if (st == null || widget.scriptService == null) return false;
    final dir = _embeddedCurrentDir ?? it.path;
    final key = '$dir|${st.showSystemFiles}|${st.isSnapshotMode}';
    if (key != _filesEmptyKey) {
      _filesEmptyKey = key;
      // 快照模式：原目录不存在，空态由快照内记录的文件清单决定
      _filesTabEmpty = st.isSnapshotMode
          ? (st.snapshotItemFiles[dir]?.isEmpty ?? true)
          : browserShowsEmptyState(dir, st.showSystemFiles);
    }
    return _filesTabEmpty;
  }

  /// 嵌入文件浏览器切换目录后回调：失效空态缓存并重建，让空态铺满判断
  /// 跟随当前目录。
  void _onEmbeddedDirectoryChanged(String dir) {
    _embeddedCurrentDir = dir;
    _filesEmptyKey = null;
    if (mounted) setState(() {});
  }

  /// 嵌入文件浏览器拖入文件后回调：失效空态缓存并重建，
  /// 让目录由空转非空时立刻从拖放区切回文件网格。
  void _onEmbeddedFilesImported() {
    _filesEmptyKey = null;
    if (mounted) setState(() {});
  }

  /// 依据当前选中对象的类型决定要展示哪些标签页。
  /// 底部文件面板开启时 item 无"文件"标签页（文件在底部面板查看）；
  /// 文件夹的"文件"标签页始终移除（信息与元数据重复，无文件浏览区）。
  List<_TabSpec> _tabSpecs() {
    if (_isItem) {
      if (widget.showBottomFilePanel) {
        return const [
          _TabSpec(
            _DetailTab.overview,
            'tabOverview',
            Icons.dashboard_outlined,
          ),
          _TabSpec(
            _DetailTab.metadata,
            'tabMetadata',
            Icons.data_object_outlined,
          ),
          _TabSpec(_DetailTab.related, 'tabRelated', Icons.link_outlined),
        ];
      }
      return const [
        _TabSpec(_DetailTab.overview, 'tabOverview', Icons.dashboard_outlined),
        _TabSpec(
          _DetailTab.metadata,
          'tabMetadata',
          Icons.data_object_outlined,
        ),
        _TabSpec(_DetailTab.files, 'tabFiles', Icons.folder_outlined),
        _TabSpec(_DetailTab.related, 'tabRelated', Icons.link_outlined),
      ];
    }
    if (_isFolder) {
      return const [
        _TabSpec(_DetailTab.overview, 'tabOverview', Icons.dashboard_outlined),
        _TabSpec(
          _DetailTab.metadata,
          'tabMetadata',
          Icons.data_object_outlined,
        ),
      ];
    }
    if (_isFile) {
      return const [
        _TabSpec(_DetailTab.overview, 'tabOverview', Icons.dashboard_outlined),
        _TabSpec(
          _DetailTab.metadata,
          'tabMetadata',
          Icons.data_object_outlined,
        ),
      ];
    }
    return const [];
  }

  @override
  void initState() {
    super.initState();
    final specs = _tabSpecs();
    // 设置开启时按上次标签页恢复（枚举方式存储，跨类型自动兜底到 0）。
    var initialIndex = 0;
    if (widget.keepDetailTab && widget.lastTab != null) {
      final idx = specs.indexWhere((s) => s.key == widget.lastTab);
      if (idx >= 0) initialIndex = idx;
    }
    _tabController = TabController(
      length: specs.length,
      initialIndex: initialIndex,
      vsync: this,
      animationDuration: const Duration(milliseconds: 180),
    )..addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeLoadSubprojects(),
    );
  }

  @override
  void didUpdateWidget(covariant _DetailPanelBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item?.path != widget.item?.path) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _maybeLoadSubprojects(),
      );
    }
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeLoadSubprojects(),
    );
  }

  /// 只在“引用”标签页真正可见时懒加载子项目。
  void _maybeLoadSubprojects() {
    if (!mounted) return;
    final st = widget.state;
    final it = widget.item;
    if (st == null || it == null || st.isSnapshotMode) return;
    final specs = _tabSpecs();
    if (specs.isEmpty || _tabController.index >= specs.length) return;
    if (specs[_tabController.index].key != _DetailTab.related) return;
    st.ensureSubprojects(it.path);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;

    if (!_isItem && !_isFolder && !_isFile) {
      return _buildEmpty(context, c);
    }

    final specs = _tabSpecs();
    final filesTabIndex = specs.indexWhere((s) => s.key == _DetailTab.files);
    final fabVisible =
        _isItem &&
        !widget.showBottomFilePanel &&
        widget.state != null &&
        widget.scriptService != null &&
        filesTabIndex >= 0 &&
        _tabController.index == filesTabIndex;
    // 整页一体滚动：头部、TabBar、当前标签内容共用一个滚动视图，
    // 滚轮滚动整个预览面板，而非只有标签下方的内容滚动。
    final activeTab = specs[_tabController.index].key;
    final tabContent = _tabContent(context, c, cs, activeTab);
    // 文件标签页处于空状态时用 SliverFillRemaining 铺满 tab 下方剩余空间，
    // 让拖放区至少占满剩余高度，并随窗口拉高/缩小自动伸缩。
    //
    // ⚠️ 约束：SliverFillRemaining(hasScrollBody: false) 会对子节点索取固有尺寸
    // （performLayout 里调 getMaxIntrinsicHeight），因此 tabContent（尤其是
    // FileBrowserPanel 的空目录分支）**不得包含 LayoutBuilder 或任何 viewport**
    // （shrinkWrap 的 GridView/ListView 也不行）——它们不支持 intrinsic，会在布局期
    // 直接抛错，进而使后续鼠标设备更新异常、MouseTracker 标志位卡死、鼠标整体失效。
    final filesTabEmpty = activeTab == _DetailTab.files && _isFilesTabEmpty();
    final body = SmoothScroll(
      builder: (context, controller, physics) {
        return CustomScrollView(
          controller: controller,
          physics: physics,
          slivers: [
            SliverToBoxAdapter(child: _buildHeader(c, cs)),
            SliverToBoxAdapter(child: _buildTabBar(c, cs, specs)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                12 * c,
                4 * c,
                12 * c,
                fabVisible ? 16 * c + 52 : 16 * c,
              ),
              sliver: filesTabEmpty
                  ? SliverFillRemaining(hasScrollBody: false, child: tabContent)
                  : SliverToBoxAdapter(child: tabContent),
            ),
          ],
        );
      },
    );
    // 文件标签页的悬浮操作按钮组，固定在面板右下角，不随内容滚动。
    // 始终包裹 Stack：若按 fabVisible 分支切换返回根节点类型
    // （SmoothScroll <-> Stack），会导致 SmoothScroll 子树整体重建、
    // 滚动位置重置，因此保持根结构恒定。
    return Stack(
      children: [
        body,
        if (fabVisible)
          Positioned(
            right: 16 * c,
            bottom: 16 * c,
            child: _buildFloatingButtons(context, c),
          ),
      ],
    );
  }

  Widget _buildTabBar(double c, ColorScheme cs, List<_TabSpec> specs) {
    return TabBar(
      controller: _tabController,
      isScrollable: false,
      dividerHeight: 1,
      dividerColor: cs.outlineVariant.withValues(alpha: 0.6),
      indicatorSize: TabBarIndicatorSize.label,
      indicatorColor: cs.primary,
      labelColor: cs.primary,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: TextStyle(fontSize: 11 * c, fontWeight: FontWeight.w600),
      unselectedLabelStyle: TextStyle(fontSize: 11 * c),
      onTap: (i) => _selectTab(specs, i),
      tabs: [
        for (var i = 0; i < specs.length; i++)
          DragSelectItem(
            active: widget.dragSelect,
            onSelect: () => _selectTab(specs, i),
            child: Tab(
              text: Strings.t(specs[i].labelKey),
              height: 38 * c,
              icon: Icon(specs[i].icon, size: 16 * c),
            ),
          ),
      ],
    );
  }

  /// 切换到指定标签页：更新记忆；切换时保持当前滚动位置
  /// （不再跳回顶部，滚动位置随整页滚动视图自然延续）。
  /// 点击与拖选共用同一入口。
  void _selectTab(List<_TabSpec> specs, int i) {
    _tabController.animateTo(i);
    widget.onTabSelected?.call(specs[i].key);
  }

  // ===== 头部：原比例预览图 + 标题 + 类型/评分/分级 =====

  Widget _buildHeader(double c, ColorScheme cs) {
    final imagePath = _headerImagePath();
    final title = _headerTitle();
    final tint = _headerTint();
    final icon = _headerIcon();
    final hasImage = imagePath != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(12 * c, 12 * c, 12 * c, 6 * c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 预览图按原比例显示：宽 100%、高随宽等比（无高度上限），
          // 图上不叠加任何内容；加载期以最小高度占位避免塌陷
          if (hasImage)
            Container(
              constraints: BoxConstraints(minHeight: 120 * c),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4 * c),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.file(
                File(imagePath),
                width: double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    _tintedPlaceholder(c, cs, tint, icon),
              ),
            )
          else
            Container(
              height: 132 * c,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    tint.withValues(alpha: 0.22),
                    tint.withValues(alpha: 0.07),
                  ],
                ),
                borderRadius: BorderRadius.circular(4 * c),
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: 52 * c,
                  color: tint.withValues(alpha: 0.75),
                ),
              ),
            ),
          SizedBox(height: 10 * c),
          Center(
            child: SelectableText(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13 * c, fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(height: 6 * c),
          Center(child: _buildInfoChips(c, cs)),
        ],
      ),
    );
  }

  // ===== 标签页内容（并入整页滚动，不再各自内滚）=====

  Widget _tabContent(
    BuildContext context,
    double c,
    ColorScheme cs,
    _DetailTab key,
  ) {
    switch (key) {
      case _DetailTab.overview:
        return _overviewContent(context, c, cs);
      case _DetailTab.metadata:
        return _metadataContent(context, c, cs);
      case _DetailTab.files:
        return _filesContent(context, c);
      case _DetailTab.related:
        return _relatedContent(context, c, cs);
    }
  }

  // ===== 头部派生数据 =====

  String _headerTitle() {
    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      return info.title;
    }
    if (_isFolder) {
      final info = widget.folder!.info;
      return info != null ? info.title : widget.folder!.name;
    }
    return widget.file!.name;
  }

  String? _headerImagePath() {
    if (_isItem) return widget.item!.previewPath;
    if (_isFile) {
      final ext = widget.file!.extension;
      final isImage = previewExtensions.any((e) => e == '.$ext');
      return isImage ? widget.file!.path : null;
    }
    return null;
  }

  Color _headerTint() {
    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      return _typeColor(info.type);
    }
    if (_isFolder) return Colors.amber.shade400;
    return _fileColor(widget.file!.extension);
  }

  IconData _headerIcon() {
    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      return _typeIcon(info.type);
    }
    if (_isFolder) return Icons.folder;
    return _fileIcon(widget.file!.extension);
  }

  // ===== 类型/文件图标与配色（与卡片徽章一致）=====

  IconData _typeIcon(String type) {
    switch (type) {
      case 'video':
        return Icons.movie;
      case 'anime':
        return Icons.live_tv;
      case 'novel':
        return Icons.menu_book;
      case 'book':
        return Icons.book;
      case 'application':
        return Icons.apps;
      case 'zip':
        return Icons.archive;
      case 'picture':
        return Icons.photo;
      case 'comic':
        return Icons.auto_stories;
      case 'voice':
        return Icons.mic;
      case 'music':
        return Icons.music_note;
      case 'edgehtml':
        return Icons.html;
      case 'markdown':
        return Icons.article;
      default:
        return Icons.label;
    }
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'video':
        return Colors.redAccent;
      case 'anime':
        return Colors.pinkAccent;
      case 'novel':
        return Colors.tealAccent;
      case 'book':
        return Colors.brown.shade300;
      case 'application':
        return Colors.lightBlueAccent;
      case 'zip':
        return Colors.amber;
      case 'picture':
        return Colors.greenAccent;
      case 'comic':
        return Colors.purpleAccent;
      case 'voice':
        return Colors.orangeAccent;
      case 'music':
        return Colors.cyanAccent;
      case 'edgehtml':
        return Colors.orange;
      case 'markdown':
        return Colors.lightGreen;
      default:
        return Colors.grey;
    }
  }

  IconData _fileIcon(String ext) {
    switch (ext) {
      case 'mp4' || 'mkv' || 'avi' || 'mov' || 'wmv':
        return Icons.video_file;
      case 'mp3' || 'flac' || 'wav' || 'aac' || 'ogg':
        return Icons.audio_file;
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'zip' || 'rar' || '7z' || 'tar' || 'gz':
        return Icons.folder_zip;
      case 'exe' || 'msi' || 'bat' || 'sh':
        return Icons.terminal;
      case 'txt' || 'md' || 'log':
        return Icons.article;
      case 'json' || 'xml' || 'yaml' || 'toml':
        return Icons.data_object;
      default:
        return Icons.insert_drive_file;
    }
  }

  Color _fileColor(String ext) {
    switch (ext) {
      case 'mp4' || 'mkv' || 'avi' || 'mov' || 'wmv':
        return Colors.blue.shade400;
      case 'mp3' || 'flac' || 'wav' || 'aac' || 'ogg':
        return Colors.purple.shade400;
      case 'pdf':
        return Colors.red.shade400;
      case 'zip' || 'rar' || '7z' || 'tar' || 'gz':
        return Colors.orange.shade400;
      case 'exe' || 'msi' || 'bat' || 'sh':
        return Colors.green.shade400;
      case 'txt' || 'md' || 'log':
        return Colors.grey.shade600;
      case 'json' || 'xml' || 'yaml' || 'toml':
        return Colors.teal.shade400;
      default:
        return Colors.grey.shade500;
    }
  }

  /// 由字符串哈希出稳定的色相，保证同一标签颜色稳定。
  Color _chipColor(String s) {
    final hue = (s.codeUnits.fold(0, (a, b) => a + b) * 37) % 360;
    return HSLColor.fromAHSL(1.0, hue.toDouble(), 0.55, 0.55).toColor();
  }

  Widget _buildUrlText(
    BuildContext context,
    double c,
    ColorScheme cs,
    String text,
  ) {
    final urlRegex = RegExp(r'https?://[^\s]+');
    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in urlRegex.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      final url = match.group(0)!;
      spans.add(
        TextSpan(
          text: url,
          style: TextStyle(
            color: cs.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: TapGestureRecognizer()..onTap = () => _openUrl(url),
        ),
      );
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }

    return SelectableText.rich(
      TextSpan(
        style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
        children: spans,
      ),
    );
  }

  void _openUrl(String url) {
    SystemShell.openUrl(url);
  }
}

class _TabSpec {
  final _DetailTab key;
  final String labelKey;
  final IconData icon;
  const _TabSpec(this.key, this.labelKey, this.icon);
}
