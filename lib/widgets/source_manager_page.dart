import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../models/library_item.dart';
import '../providers/library_state.dart';
import '../services/audio_playlist_service.dart';
import '../services/audio_tag_service.dart';
import '../services/comic_playlist_service.dart';
import '../services/ebook_playlist_service.dart';
import '../services/ebook_service.dart';
import '../services/settings_service.dart';
import '../services/source_service.dart';
import '../services/translations.dart';
import '../services/video_playlist_service.dart';
import 'audio_player_page.dart';
import 'comic_reader_page.dart';
import 'compact_level.dart';
import 'ebook_reader_page.dart';
import 'edge_html_viewer_page.dart';
import 'gif_image.dart';
import 'smooth_scroll.dart';
import 'source_edit_dialog.dart';
import 'video_player_page.dart';

/// 项目来源信息管理页（全屏）。
///
/// 左栏为来源条目列表（可按文件过滤），右栏为 `.source/files/` 附件区
/// （磁盘扫描式：未被任何条目引用的孤儿附件同样可见）。快照模式下整页
/// 只读，附件清单来自快照记录、无法打开。
class SourceManagerPage extends StatefulWidget {
  final LibraryItem item;
  final LibraryState? state;

  /// 初始过滤：只显示标注了这些项目内相对路径（`/` 分隔）的条目；
  /// 右键"来源信息"进入时传入所选文件，从磁贴进入时为空（显示全部）。
  final Set<String> filterPaths;

  const SourceManagerPage({
    super.key,
    required this.item,
    this.state,
    this.filterPaths = const {},
  });

  @override
  State<SourceManagerPage> createState() => _SourceManagerPageState();
}

class _SourceManagerPageState extends State<SourceManagerPage>
    with WindowListener {
  bool _loading = true;
  SourceBundle _bundle = SourceBundle.empty();
  List<_Attachment> _attachments = [];
  bool _isMaximized = false;
  String? _selectedAttachment;
  DateTime? _lastTileTapTime;

  /// 上一次单击的附件（手判双击用，必须与本次同一磁贴才算双击）。
  String? _lastTileTapRel;

  /// 是否有文件正被拖到附件区上方（用于高亮）。
  bool _attachDragOver = false;

  /// 是否有本页弹出的对话框（条目编辑）正开着。
  ///
  /// 开着时必须让本页的投放区退场：`desktop_drop` 把拖拽事件广播给**所有**
  /// 已注册的 DropTarget，对话框和它背后的附件区会**同时**收到同一次 drop，
  /// 于是一批文件被导入两遍。详见 `_attachmentDropZone`。
  bool _dialogOpen = false;

  /// 当前的过滤集合（可被标题栏的"清除过滤"就地重置）。
  ///
  /// 刻意不做成 `pushReplacement` 重建本页：那会让页面销毁重建，
  /// 而本页在 `initState`/`dispose` 里要维护全局的 [LibraryState.modalDropActive]
  /// 标志，重入时新旧页面的 init/dispose 顺序不受保证，标志会被错误地清掉。
  late Set<String> _filterPaths;

  bool get _readOnly => widget.state?.isSnapshotMode ?? false;

  bool get _hasFilter => _filterPaths.isNotEmpty;

  /// 过滤后的条目（快照下同样生效）。
  ///
  /// 命中规则与 [SourceService.entryCovers] 一致：条目可能绑定的是父文件夹，
  /// 而 [_filterPaths] 传入的是具体文件，此时同样应显示出来。
  List<SourceEntry> get _filteredEntries {
    if (!_hasFilter) return _bundle.entries;
    return _bundle.entries
        .where((e) => _filterPaths.any((f) => SourceService.entryCovers(e, f)))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _filterPaths = Set.of(widget.filterPaths);
    windowManager.addListener(this);
    _setModalDropActive(true);
    windowManager.isMaximized().then((v) {
      if (mounted) setState(() => _isMaximized = v);
    });
    _reload();
  }

  @override
  void dispose() {
    _setModalDropActive(false);
    windowManager.removeListener(this);
    super.dispose();
  }

  /// 置位/复位 [LibraryState.modalDropActive]。
  ///
  /// 本页是盖在网格上的整屏路由，但它一开，下层的投放区仍然会收到拖拽事件
  /// （desktop_drop 的已知行为）。置位这个标志让网格/文件面板的投放区提前
  /// 返回，否则在来源页里拖入附件会连带弹出「创建项目」对话框。
  ///
  /// **必须推迟到本帧结束后再通知**，因为两个调用点都处在框架不允许
  /// markNeedsBuild 的阶段：
  /// - `initState` 仍在 **build 阶段** → "setState() or markNeedsBuild()
  ///   called during build"
  /// - `dispose` 在 `BuildOwner.finalizeTree` 的 **lockState 内部** →
  ///   "setState() or markNeedsBuild() called when widget tree was locked"
  ///
  /// 两者的后果一样：框架**拒绝这个标记**，重建不会发生，于是 `grid_area`
  /// 通过 `modalDropActive: state.modalDropActive`（widget 属性）拿到的还是
  /// 旧值 —— 抑制形同虚设，而且只有一条（被允许的）异常，很容易被忽略。
  ///
  /// 用 `addPostFrameCallback` 而不是 `Future.microtask`：post-frame 回调由
  /// `handleDrawFrame` 在 `drawFrame`（含 finalizeTree）之后统一触发，
  /// 此时树已经解锁；而且同一帧内 dispose 期间注册的回调仍会被本帧收集到，
  /// 不会拖到下一帧。
  void _setModalDropActive(bool value) {
    final state = widget.state;
    if (state == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      state.setModalDropActive(value);
    });
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  Future<void> _toggleMaximize() async {
    if (_isMaximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  // ====================== 数据加载 ======================

  Future<void> _reload() async {
    if (_readOnly) {
      // 快照模式：数据来自 tree.json 里内联的来源信息（附件只是清单）。
      final data = widget.state?.snapshotSourceData[widget.item.path];
      final bundle = data == null
          ? SourceBundle.empty()
          : SourceBundle.fromJson(data);
      final raw = (data?['attachments'] as List<dynamic>? ?? const []);
      final list = <_Attachment>[];
      for (final a in raw) {
        if (a is! Map<String, dynamic>) continue;
        final name = (a['name'] as String?) ?? '';
        if (name.isEmpty) continue;
        list.add(
          _Attachment(
            rel: '${SourceService.filesDirName}/$name',
            absPath: null,
            sizeInBytes: (a['size'] as num?)?.toInt() ?? 0,
            modifiedTime:
                DateTime.tryParse(a['modified'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
          ),
        );
      }
      list.sort((a, b) => a.rel.compareTo(b.rel));
      if (!mounted) return;
      setState(() {
        _bundle = bundle;
        _attachments = list;
        _loading = false;
      });
      return;
    }

    final bundle = await SourceService.load(widget.item.path);
    final attachments = await _scanAttachments();
    if (!mounted) return;
    setState(() {
      _bundle = bundle;
      _attachments = attachments;
      _loading = false;
    });
  }

  /// 递归扫描 `.source/files/`，返回全部附件（含未被条目引用的孤儿）。
  Future<List<_Attachment>> _scanAttachments() async {
    final dir = Directory(SourceService.filesDirOf(widget.item.path));
    if (!await dir.exists()) return [];
    final out = <_Attachment>[];
    try {
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        try {
          final stat = await e.stat();
          final rel =
              '${SourceService.filesDirName}/'
                      '${e.path.substring(dir.path.length + 1)}'
                  .replaceAll('\\', '/');
          out.add(
            _Attachment(
              rel: rel,
              absPath: e.path,
              sizeInBytes: stat.size,
              modifiedTime: stat.modified,
            ),
          );
        } catch (_) {}
      }
    } catch (_) {}
    out.sort((a, b) => a.rel.compareTo(b.rel));
    return out;
  }

  // ====================== 保存 ======================

  Future<void> _persist(SourceBundle bundle) async {
    final ok = await SourceService.save(widget.item.path, bundle);
    if (!mounted) return;
    if (!ok) {
      _toast(Strings.t('srcSaveFailed'), error: true);
      return;
    }
    await _reload();
  }

  // ====================== 构建 ======================

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    // Focus 包在 Scaffold 外层（与 settings_page / 各阅读器一致）：
    // 本页没有输入框，autofocus 拿到的焦点不会被抢走，Esc 随时可用。
    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: Column(
          children: [
            _buildToolbar(context, c, cs),
            Expanded(
              // 内容区空白处右键 = 快捷退出（见 [_exitOnBlankRightClick]）。
              // 只包内容区、不包标题栏：标题栏右侧是窗口按钮，
              // 在那里右键退出会让人误以为点错了按钮。
              child: _exitOnBlankRightClick(
                _loading
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 900;
                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: 420,
                                  child: _buildEntriesPane(c, cs),
                                ),
                                VerticalDivider(
                                  width: 1,
                                  color: cs.outlineVariant,
                                ),
                                Expanded(child: _buildAttachmentsPane(c, cs)),
                              ],
                            );
                          }
                          return SmoothScroll(
                            builder: (context, controller, physics) => ListView(
                              controller: controller,
                              physics: physics,
                              children: [
                                // 窄屏没有独立左栏，标题行直接排在条目列表上方
                                // （外层 ListView 无内边距，这里补上与下方附件段
                                //  一致的 12，宽度上与附件区对齐）。
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    12,
                                    12,
                                    0,
                                  ),
                                  child: _buildEntriesHeader(c, cs),
                                ),
                                _buildEntriesList(c, cs, shrink: true),
                                Divider(color: cs.outlineVariant),
                                // 窄屏：附件区只是长列表里的一段，
                                // 因此投放区只包这一段（宽屏那条路径包整个右栏）。
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: _attachmentDropZone(
                                    cs,
                                    // 与宽屏一致：点附件区空白取消选中。
                                    _clearSelectionOnBlankTap(
                                      _buildAttachmentsList(c, cs),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Esc 快捷退出本页。
  ///
  /// 对话框（条目编辑）开着时不处理：那个路由有自己的 FocusScope，正常情况下
  /// 焦点不在本页；这里的判断只是兜底，避免焦点意外回落时把整页也一起关掉。
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_dialogOpen) return KeyEventResult.ignored;
    _exit();
    return KeyEventResult.handled;
  }

  void _exit() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  /// 内容区空白处的右键 = 快捷退出（与阅读器「右键退出」的约定一致）。
  ///
  /// 刻意用 `onSecondaryTapUp` 而非 `onSecondaryTapDown`：单击手势的
  /// `onTapDown` 在手势竞技场分出胜负**之前**就会触发（输了才补一个
  /// `onTapCancel`），用它做退出会导致右键点附件磁贴时「磁贴右键菜单」和
  /// 「退出本页」同时发生。Up 只在真正赢下竞技场后才回调，于是内层的
  /// 磁贴菜单、链接文字选中区都保持优先，未被子级消费的空白处才落到这里。
  ///
  /// `translucent` 是必须的：列表/滚动区的空白处不会有任何子级命中测试，
  /// 默认的 `deferToChild` 会让右键点列表空白处完全落空。
  Widget _exitOnBlankRightClick(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (_) => _exit(),
      child: child,
    );
  }

  // ====================== 顶栏 ======================

  Widget _buildToolbar(BuildContext context, double c, ColorScheme cs) {
    return Container(
      height: 36 * c,
      padding: EdgeInsets.only(left: 8 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      // 与主界面标题栏一致的两层结构：底层全幅拖拽，上层按钮吸收事件。
      child: Stack(
        children: [
          Positioned.fill(
            child: DragToMoveArea(child: const SizedBox.expand()),
          ),
          Positioned.fill(
            child: Row(
              children: [
                _toolbarIconButton(
                  c: c,
                  cs: cs,
                  icon: Icons.arrow_back,
                  tooltip: Strings.t('back'),
                  onTap: () => Navigator.of(context).pop(),
                ),
                SizedBox(width: 6 * c),
                Icon(
                  Icons.source_outlined,
                  size: 14 * c,
                  color: cs.onSurfaceVariant,
                ),
                SizedBox(width: 6 * c),
                Expanded(
                  child: DragToMoveArea(
                    child: Container(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${widget.item.info.title} · ${Strings.t('srcManagerTitle')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12 * c, color: cs.onSurface),
                      ),
                    ),
                  ),
                ),
                if (_readOnly)
                  Padding(
                    padding: EdgeInsets.only(right: 8 * c),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6 * c,
                        vertical: 2 * c,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4 * c),
                      ),
                      child: Text(
                        Strings.t('srcManagerReadOnly'),
                        style: TextStyle(
                          fontSize: 10 * c,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                // 「添加来源」按钮不再放在标题栏：它属于左栏的条目列表，
                // 已移到左栏标题行的右上方（见 [_buildEntriesHeader]）。
                _toolbarIconButton(
                  c: c,
                  cs: cs,
                  icon: Icons.horizontal_rule,
                  tooltip: Strings.t('minimize'),
                  padding: 8,
                  iconSize: 16,
                  onTap: () => windowManager.minimize(),
                ),
                SizedBox(width: 4 * c),
                _toolbarIconButton(
                  c: c,
                  cs: cs,
                  icon: _isMaximized ? Icons.crop_square : Icons.crop_16_9,
                  tooltip: Strings.t('maximize'),
                  padding: 8,
                  iconSize: 16,
                  onTap: _toggleMaximize,
                ),
                SizedBox(width: 4 * c),
                _toolbarIconButton(
                  c: c,
                  cs: cs,
                  icon: Icons.close,
                  tooltip: Strings.t('closePanel'),
                  padding: 8,
                  iconSize: 16,
                  onTap: () => Navigator.of(context).pop(),
                  color: Colors.red.shade400,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbarIconButton({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? color,
    double padding = 5,
    double iconSize = 15,
  }) {
    final iconColor = color ?? cs.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(6 * c),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6 * c),
          hoverColor: cs.onSurface.withValues(alpha: 0.08),
          child: Padding(
            padding: EdgeInsets.all(padding * c),
            child: Icon(icon, size: iconSize * c, color: iconColor),
          ),
        ),
      ),
    );
  }

  // ====================== 条目栏 ======================

  Widget _buildEntriesPane(double c, ColorScheme cs) {
    return SmoothScroll(
      builder: (context, controller, physics) => ListView(
        controller: controller,
        physics: physics,
        padding: const EdgeInsets.all(12),
        children: [
          _buildEntriesHeader(c, cs),
          _buildFilterBanner(c, cs),
          _buildEntriesList(c, cs, shrink: false),
        ],
      ),
    );
  }

  /// 左栏标题行：图标 + 「来源 (n)」+ 右上角的「添加来源」按钮。
  ///
  /// 视觉结构与附件栏的 header 对齐（图标 13 / 标题 12 + w500 / 按钮 11）。
  /// 快照只读模式下不给按钮（与附件栏一致）。
  Widget _buildEntriesHeader(double c, ColorScheme cs) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8 * c),
      child: Row(
        children: [
          Icon(Icons.source_outlined, size: 13 * c, color: cs.onSurfaceVariant),
          SizedBox(width: 6 * c),
          // 用 Expanded 而不是 Text + Spacer：栏宽被拖窄时标题可省略号收缩，
          // 不会把右侧按钮挤到溢出。
          Expanded(
            child: Text(
              '${Strings.t('srcEntriesTitle')} (${_filteredEntries.length})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12 * c,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
          if (!_readOnly)
            OutlinedButton.icon(
              onPressed: _addEntry,
              icon: Icon(Icons.add, size: 14 * c),
              label: Text(
                Strings.t('srcAdd'),
                style: TextStyle(fontSize: 11 * c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEntriesList(double c, ColorScheme cs, {required bool shrink}) {
    final entries = _filteredEntries;
    if (entries.isEmpty) {
      return _buildEntriesEmpty(c, cs);
    }
    final list = Column(
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) SizedBox(height: 8 * c),
          _buildEntryCard(entries[i], c, cs),
        ],
      ],
    );
    if (shrink) return list;
    return list;
  }

  Widget _buildFilterBanner(double c, ColorScheme cs) {
    if (!_hasFilter) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.symmetric(horizontal: 10 * c, vertical: 6 * c),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6 * c),
        border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.filter_alt, size: 13 * c, color: cs.primary),
          SizedBox(width: 6 * c),
          Expanded(
            child: Text(
              Strings.tn('srcFilterOn', {'n': '${_filterPaths.length}'}),
              style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            // 清除过滤：就地重设过滤集合。
            // 不用 pushReplacement 重建本页 —— 那会让页面销毁重建，而本页
            // 在 init/dispose 里维护着全局的 modalDropActive 标志，
            // 新旧页面的 init/dispose 顺序不受保证，标志会被错误清掉。
            onTap: () => setState(() => _filterPaths = {}),
            borderRadius: BorderRadius.circular(4 * c),
            child: Padding(
              padding: EdgeInsets.all(2 * c),
              child: Icon(
                Icons.close,
                size: 13 * c,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntriesEmpty(double c, ColorScheme cs) {
    // 本方法的结果会被放进外层 ListView 的 children 中，故给一个确定高度，
    // 避免依赖 unbounded 约束下的 Center 收缩行为。
    return SizedBox(
      height: 160 * c,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.source_outlined,
              size: 40 * c,
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            SizedBox(height: 10 * c),
            Text(
              Strings.t('srcNoEntries'),
              style: TextStyle(fontSize: 12 * c, color: cs.onSurfaceVariant),
            ),
            if (!_readOnly) ...[
              SizedBox(height: 12 * c),
              FilledButton.tonalIcon(
                onPressed: _addEntry,
                icon: Icon(Icons.add, size: 14 * c),
                label: Text(
                  Strings.t('srcAdd'),
                  style: TextStyle(fontSize: 12 * c),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEntryCard(SourceEntry entry, double c, ColorScheme cs) {
    final referenced = entry.attachments.toSet().intersection(
      _attachments.map((a) => a.rel).toSet(),
    );
    return Container(
      padding: EdgeInsets.all(10 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8 * c),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildEntryFiles(entry, c, cs)),
              if (!_readOnly) ...[
                SizedBox(width: 4 * c),
                _entryAction(
                  c: c,
                  cs: cs,
                  icon: Icons.edit_outlined,
                  tooltip: Strings.t('edit'),
                  onTap: () => _editEntry(entry),
                ),
                _entryAction(
                  c: c,
                  cs: cs,
                  icon: Icons.delete_outline,
                  tooltip: Strings.t('delete'),
                  onTap: () => _deleteEntry(entry),
                  color: Colors.red.shade400,
                ),
              ],
            ],
          ),
          SizedBox(height: 6 * c),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.language,
            label: Strings.t('srcPlatform'),
            value: entry.platformUrl,
            canOpen: true,
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.download,
            label: Strings.t('srcDownload'),
            value: entry.downloadUrl,
            canOpen: entry.downloadUrl.trim().startsWith('http'),
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.build_outlined,
            label: Strings.t('srcProcessing'),
            value: entry.processing,
            canOpen: false,
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.notes,
            label: Strings.t('srcNote'),
            value: entry.note,
            canOpen: false,
          ),
          if (referenced.isNotEmpty) ...[
            SizedBox(height: 4 * c),
            Wrap(
              spacing: 6 * c,
              runSpacing: 4 * c,
              children: [
                for (final rel in referenced)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    avatar: Icon(
                      Icons.attach_file,
                      size: 12 * c,
                      color: cs.onSurfaceVariant,
                    ),
                    label: Text(
                      rel.split('/').last,
                      style: TextStyle(fontSize: 10 * c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _openAttachmentRel(rel),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntryFiles(SourceEntry entry, double c, ColorScheme cs) {
    if (entry.files.isEmpty) {
      return Text(
        Strings.t('srcNoFileChip'),
        style: TextStyle(
          fontSize: 10 * c,
          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      );
    }
    return Wrap(
      spacing: 6 * c,
      runSpacing: 4 * c,
      children: [
        for (final f in entry.files)
          Container(
            padding: EdgeInsets.symmetric(horizontal: 6 * c, vertical: 2 * c),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4 * c),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 关联项可能是文件夹（代表包含其全部子文件），加图标区分。
                if (_bindingIsDir(f)) ...[
                  Icon(
                    Icons.folder,
                    size: 10 * c,
                    color: cs.primary.withValues(alpha: 0.8),
                  ),
                  SizedBox(width: 3 * c),
                ],
                // Wrap 的 chips 宽度无界，Text 不能直接 Flexible
                // （Row 里 Flexible 会去索取无界宽度）。用 ConstrainedBox 限宽。
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 220 * c),
                  child: Text(
                    f,
                    style: TextStyle(
                      fontSize: 10 * c,
                      color: cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 关联项是否指向目录（用文件系统实际判断；路径已失效时按"无扩展名"推断）。
  bool _bindingIsDir(String rel) {
    try {
      final abs = SourceService.resolveAbs(widget.item.path, rel);
      final type = FileSystemEntity.typeSync(abs);
      if (type == FileSystemEntityType.directory) return true;
      if (type == FileSystemEntityType.file) return false;
    } catch (_) {}
    return !rel.split('/').last.contains('.');
  }

  Widget _buildUrlRow({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String label,
    required String value,
    required bool canOpen,
  }) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: 4 * c),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2 * c),
            child: Icon(icon, size: 12 * c, color: cs.onSurfaceVariant),
          ),
          SizedBox(width: 6 * c),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurfaceVariant),
                ),
                SelectionArea(child: _buildUrlText(c, cs, value)),
              ],
            ),
          ),
          _entryAction(
            c: c,
            cs: cs,
            icon: Icons.copy,
            tooltip: Strings.t('srcCopy'),
            onTap: () => _copyText(value),
          ),
          if (canOpen)
            _entryAction(
              c: c,
              cs: cs,
              icon: Icons.open_in_new,
              tooltip: Strings.t('openInSystemBrowser'),
              onTap: () => _openUrl(value.trim()),
            ),
        ],
      ),
    );
  }

  Widget _entryAction({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? color,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4 * c),
        hoverColor: cs.onSurface.withValues(alpha: 0.08),
        child: Padding(
          padding: EdgeInsets.all(3 * c),
          child: Icon(icon, size: 13 * c, color: color ?? cs.onSurfaceVariant),
        ),
      ),
    );
  }

  // ====================== 附件栏 ======================

  /// 附件面板（宽屏右栏）。
  ///
  /// 整个面板都是投放区 —— 面板通常占满右栏，若只把高亮框限制在网格
  /// 内容的高度上，附件很少时"拖到面板空白处"会没反应，体验不一致。
  Widget _buildAttachmentsPane(double c, ColorScheme cs) {
    return _attachmentDropZone(
      cs,
      // 空白处单击取消附件选中（与文件面板一致）。
      _clearSelectionOnBlankTap(
        SmoothScroll(
          builder: (context, controller, physics) => ListView(
            controller: controller,
            physics: physics,
            padding: const EdgeInsets.all(12),
            children: [_buildAttachmentsList(c, cs)],
          ),
        ),
      ),
    );
  }

  /// 单击空白处取消附件选中，对齐文件面板的行为
  /// （`file_browser_panel` 也是在外面包一层 opaque 的 GestureDetector）。
  ///
  /// 用 `opaque` 而不是 `translucent`：这里要的就是"点到了没被子级消费的区域"，
  /// 磁贴自己的 `onTap` 是内层、在手势竞技场里天然优先，这一层抢不走它。
  ///
  /// 无论当前有没有选中都保持这层壳存在（内部再判断）—— 按选中状态增删
  /// widget 会改变树的层级，附件区/滚动位置可能被重挂载。
  Widget _clearSelectionOnBlankTap(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_selectedAttachment == null) return;
        setState(() => _selectedAttachment = null);
      },
      child: child,
    );
  }

  /// 给附件区套上拖入支持：拖入时 primary 描边 + 8% 淡底高亮，
  /// 样式与 `create_item_dialog.dart` 的「导入文件」区一致。
  ///
  /// 快照模式下不装（只读，附件来自快照记录、没有真实文件可写）。
  /// 宽屏与窄屏两条路径各自只包一层，**不要嵌套** —— 嵌套时
  /// `desktop_drop` 的两个 DropTarget 会同时收到 `onDragDone`，
  /// 同一批文件会被导入两次。
  ///
  /// [_dialogOpen] 时用 `enable: false` **摘掉监听**：本页弹出的条目编辑
  /// 对话框自带投放区，而 `desktop_drop` 会把同一次 drop 广播给两者，
  /// 不摘掉就会"对话框里还没点保存，文件已经被背后这层复制了一遍"。
  /// 这里用 `enable` 而不是替换 child —— 换 child 会让附件区子树重挂载。
  Widget _attachmentDropZone(ColorScheme cs, Widget child) {
    if (_readOnly) return child;
    return DropTarget(
      enable: !_dialogOpen,
      onDragEntered: (_) => setState(() => _attachDragOver = true),
      onDragExited: (_) => setState(() => _attachDragOver = false),
      onDragDone: (detail) {
        setState(() => _attachDragOver = false);
        _importPaths(detail.files.map((f) => f.path).toList());
      },
      child: Container(
        decoration: BoxDecoration(
          color: _attachDragOver ? cs.primary.withValues(alpha: 0.08) : null,
          border: _attachDragOver
              ? Border.all(color: cs.primary, width: 2)
              : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      ),
    );
  }

  /// 附件区内容。返回值**始终**被放进外层 ListView 的 children 中，
  /// 因此内部所有子项都必须有确定高度（不能用 double.infinity）。
  Widget _buildAttachmentsList(double c, ColorScheme cs) {
    final header = Padding(
      padding: EdgeInsets.only(bottom: 8 * c),
      child: Row(
        children: [
          Icon(Icons.attach_file, size: 13 * c, color: cs.onSurfaceVariant),
          SizedBox(width: 6 * c),
          Text(
            '${Strings.t('srcAttachmentsTitle')} (${_attachments.length})',
            style: TextStyle(
              fontSize: 12 * c,
              fontWeight: FontWeight.w500,
              color: cs.onSurface,
            ),
          ),
          const Spacer(),
          if (!_readOnly)
            OutlinedButton.icon(
              onPressed: _importAttachments,
              icon: Icon(Icons.add, size: 14 * c),
              label: Text(
                Strings.t('srcAddAttachment'),
                style: TextStyle(fontSize: 11 * c),
              ),
            ),
        ],
      ),
    );
    if (_attachments.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          SizedBox(
            // 注意：这里只能给确定高度。本方法的结果始终被放进外层
            // ListView 的 children 里（宽屏/窄屏两条路径都是），而
            // ListView 要求每个子项有确定高度 —— 一旦用 double.infinity，
            // 父级 RenderSliverList 就无法给子项定尺寸，布局期直接抛
            // "RenderBox was not laid out"，进而污染 MouseTracker 使鼠标失效。
            //
            // 高度取 96 而非更小：空态同时也是最主要的投放区域，太扁了
            // 不容易瞄准；文案里也提示了可以拖入。
            height: 96 * c,
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12 * c),
                child: Text(
                  Strings.t('srcNoAttachments'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12 * c,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final grid = GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 96 * c,
        mainAxisExtent: 100 * c,
        crossAxisSpacing: 8 * c,
        mainAxisSpacing: 8 * c,
      ),
      itemCount: _attachments.length,
      itemBuilder: (context, index) =>
          _buildAttachmentTile(_attachments[index], c, cs),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [header, grid],
    );
  }

  Widget _buildAttachmentTile(_Attachment a, double c, ColorScheme cs) {
    final name = a.rel.split('/').last;
    final isSelected = _selectedAttachment == a.rel;
    final isImage =
        a.absPath != null &&
        const [
          '.jpg',
          '.jpeg',
          '.png',
          '.gif',
          '.webp',
        ].any((ext) => name.toLowerCase().endsWith(ext));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      // 单击与双击都只挂 onTap：一旦注册了 onDoubleTap，Flutter 为区分
      // 单击/双击会把单击回调压后到双击判定超时（300ms）之后，表现为
      // "点了图标要等一下才有反应"。改由 _handleTileTap 手判双击，
      // 与 item_card / file_card / folder_card 同一套做法。
      child: GestureDetector(
        onTap: () => _handleTileTap(a),
        onSecondaryTapUp: (details) =>
            _showAttachmentMenu(a, details.globalPosition),
        child: Tooltip(
          message: name,
          waitDuration: const Duration(milliseconds: 500),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? cs.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              border: isSelected
                  ? Border.all(color: cs.primary, width: 1.5)
                  : null,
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
                  child: isImage
                      ? GifImage(
                          file: File(a.absPath!),
                          gifMode: GifDisplayMode.hover,
                          cacheWidth: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_) => Icon(
                            Icons.attach_file,
                            size: 26 * c,
                            color: cs.onSurfaceVariant,
                          ),
                        )
                      : Icon(
                          Icons.attach_file,
                          size: 26 * c,
                          color: cs.onSurfaceVariant,
                        ),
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
                      color: isSelected ? cs.primary : cs.onSurface,
                      fontWeight: isSelected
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

  /// 单击选中、双击打开（300ms 内二次点击同一磁贴）。
  ///
  /// 双击由这里手判，而不是给 GestureDetector 挂 `onDoubleTap`：注册之后
  /// Flutter 必须先把单击压后到双击判定超时才敢回调 `onTap`，单击会有
  /// 约 300ms 的延迟（item_card / file_card / folder_card 都是为此才手判的）。
  /// 这里额外记住上一次点击的磁贴，避免点完 A 再迅速点 B 被误判成
  /// "双击 B"而直接打开。
  void _handleTileTap(_Attachment a) {
    final now = DateTime.now();
    final isDouble =
        _lastTileTapRel == a.rel &&
        _lastTileTapTime != null &&
        now.difference(_lastTileTapTime!).inMilliseconds < 300;
    _lastTileTapTime = isDouble ? null : now;
    _lastTileTapRel = isDouble ? null : a.rel;
    if (isDouble) {
      _openAttachment(a);
      return;
    }
    setState(() => _selectedAttachment = a.rel);
  }

  void _showAttachmentMenu(_Attachment a, Offset globalPos) {
    if (_readOnly) {
      _toast(Strings.t('srcReadOnlyAttachment'));
      return;
    }
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        PopupMenuItem(
          value: 'open',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.open_in_new, size: 14),
              const SizedBox(width: 8),
              Text(Strings.t('open'), style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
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
          value: 'delete',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 14, color: Colors.red.shade400),
              const SizedBox(width: 8),
              Text(
                Strings.t('srcDeleteAttachment'),
                style: TextStyle(fontSize: 12, color: Colors.red.shade400),
              ),
            ],
          ),
        ),
      ],
    ).then((value) {
      if (value == null) return;
      switch (value) {
        case 'open':
          _openAttachment(a);
        case 'locate':
          _revealInExplorer(a);
        case 'delete':
          _deleteAttachment(a);
      }
    });
  }

  // ====================== 条目操作 ======================

  /// 弹出条目编辑对话框，并在其存续期间摘掉本页附件区的投放监听。
  ///
  /// 对话框自带投放区（拖入文件到附件），而 `desktop_drop` 会把同一次 drop
  /// 广播给**所有**已注册的 DropTarget —— 不摘掉的话，往对话框里拖文件会
  /// 同时被背后这层接管，表现为"还没点保存，文件已经进了 files/"，保存时
  /// 再导入一遍就多出一个 ` (1)` 副本。
  Future<SourceEntry?> _showEditDialog(
    SourceEntry entry, {
    required bool isNew,
  }) async {
    setState(() => _dialogOpen = true);
    try {
      return await showDialog<SourceEntry>(
        context: context,
        builder: (_) => SourceEditDialog(
          itemPath: widget.item.path,
          entry: entry,
          isNew: isNew,
        ),
      );
    } finally {
      if (mounted) setState(() => _dialogOpen = false);
    }
  }

  Future<void> _addEntry() async {
    final edited = await _showEditDialog(
      SourceEntry.create(files: _filterPaths.toList()),
      isNew: true,
    );
    if (edited == null || !mounted) return;
    if (edited.files.isEmpty && edited.attachments.isEmpty && edited.isEmpty) {
      _toast(Strings.t('srcEmptySkipped'));
      return;
    }
    await _persist(_bundle.copyWith(entries: [..._bundle.entries, edited]));
  }

  Future<void> _editEntry(SourceEntry entry) async {
    final edited = await _showEditDialog(entry, isNew: false);
    if (edited == null || !mounted) return;
    final index = _bundle.entries.indexWhere((e) => e.id == entry.id);
    if (index == -1) return;
    final entries = List.of(_bundle.entries);
    entries[index] = edited;
    await _persist(_bundle.copyWith(entries: entries));
  }

  Future<void> _deleteEntry(SourceEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          Strings.t('srcDeleteConfirmTitle'),
          style: const TextStyle(fontSize: 14),
        ),
        content: Text(
          Strings.t('srcDeleteConfirm'),
          style: const TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              Strings.t('cancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              Strings.t('delete'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _persist(
      _bundle.copyWith(
        entries: _bundle.entries.where((e) => e.id != entry.id).toList(),
      ),
    );
  }

  // ====================== 附件操作 ======================

  Future<void> _importAttachments() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    await _importPaths(result.paths.whereType<String>().toList());
  }

  /// 把一批外部路径导入为附件。
  ///
  /// 「点击按钮选择」与「拖入文件」共用这一条路径。目录会在
  /// [SourceService.filterImportableFiles] 里被过滤掉（附件以单文件为
  /// 语义，不做目录展开）。列表刷新走 [_reload]，与手动点"添加附件"
  /// 完全一致 —— 附件区是按磁盘扫描的，孤儿附件同样可见。
  Future<void> _importPaths(List<String> paths) async {
    final files = SourceService.filterImportableFiles(paths);
    if (files.isEmpty) return;
    await SourceService.importAttachments(widget.item.path, files);
    if (!mounted) return;
    await _reload();
  }

  Future<void> _deleteAttachment(_Attachment a) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          Strings.t('srcDeleteAttachmentConfirmTitle'),
          style: const TextStyle(fontSize: 14),
        ),
        content: Text(
          Strings.tn('srcDeleteAttachmentConfirm', {
            'name': a.rel.split('/').last,
          }),
          style: const TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              Strings.t('cancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              Strings.t('delete'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await SourceService.deleteAttachment(widget.item.path, a.rel);
    if (!ok) {
      if (mounted) _toast(Strings.t('srcDeleteAttachmentFailed'), error: true);
      return;
    }
    // 同步移除所有条目对该附件的引用。
    final entries = _bundle.entries
        .map(
          (e) => e.copyWith(
            attachments: e.attachments.where((r) => r != a.rel).toList(),
          ),
        )
        .toList();
    await SourceService.save(
      widget.item.path,
      _bundle.copyWith(entries: entries),
    );
    await _reload();
  }

  void _revealInExplorer(_Attachment a) {
    final abs = a.absPath;
    if (abs == null) return;
    // explorer 对含 '/' 的参数按命令行开关解析，必须全反斜杠。
    final normalized = abs.replaceAll('/', Platform.pathSeparator);
    Process.run('explorer.exe', ['/select,', normalized]);
  }

  // ====================== 附件预览路由 ======================

  Future<void> _openAttachment(_Attachment a) async {
    if (a.absPath == null) {
      _toast(Strings.t('srcReadOnlyAttachment'));
      return;
    }
    final abs = a.absPath!;
    final name = a.rel.split('/').last.toLowerCase();
    try {
      // 网页附件：html 走本地 HTTP 服务、mhtml 走 file:// 直开，
      // 一次收集 files/ 下全部网页附件，顶栏下拉可切换。
      if (name.endsWith('.html') ||
          name.endsWith('.htm') ||
          name.endsWith('.mhtml') ||
          name.endsWith('.mht')) {
        final files = await _collectWebFiles();
        if (files.isEmpty) return;
        var index = files.indexWhere(
          (f) => f.toLowerCase().endsWith(abs.toLowerCase()),
        );
        if (index < 0) index = 0;
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => EdgeHtmlViewerPage(
              title: widget.item.info.title,
              rootPath: SourceService.filesDirOf(widget.item.path),
              htmlFiles: files,
              initialIndex: index,
            ),
          ),
        );
        return;
      }
      // 图片 / 压缩包 → 内置漫画阅读器（仅索引附件目录）
      if (ComicPlaylistService.isReadableFile(abs)) {
        final playlist = await ComicPlaylistService.buildFromPath(
          SourceService.filesDirOf(widget.item.path),
        );
        if (!mounted) return;
        if (playlist.entries.isEmpty) return;
        final norm = abs.replaceAll('\\', '/').toLowerCase();
        var index = playlist.entries.indexWhere((e) {
          if (e.isArchived) {
            return e.archivePath != null &&
                e.archivePath!.replaceAll('\\', '/').toLowerCase() == norm;
          }
          return e.sourcePath != null &&
              e.sourcePath!.replaceAll('\\', '/').toLowerCase() == norm;
        });
        if (index < 0) index = 0;
        final thumbWidth = await SettingsService.loadReaderThumbnailWidth();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => ComicReaderPage(
              playlist: playlist,
              initialIndex: index,
              title: widget.item.info.title,
              initialThumbnailWidth: thumbWidth,
            ),
          ),
        );
        return;
      }
      // 视频 → 内置播放器
      if (_isVideoFile(abs)) {
        final playlist = await VideoPlaylistService.buildFromPath(
          SourceService.filesDirOf(widget.item.path),
        );
        if (!mounted) return;
        if (playlist.entries.isEmpty) return;
        var index = playlist.entries.indexWhere((e) => e.path == abs);
        if (index < 0) index = 0;
        final width = await SettingsService.loadPlayerPlaylistWidth();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => VideoPlayerPage(
              playlist: playlist,
              initialIndex: index,
              title: widget.item.info.title,
              initialPlaylistWidth: width,
            ),
          ),
        );
        return;
      }
      // 音频 → 内置播放器
      if (AudioTagService.isAudioFile(abs)) {
        final playlist = await AudioPlaylistService.buildFromPath(
          SourceService.filesDirOf(widget.item.path),
        );
        if (!mounted) return;
        if (playlist.entries.isEmpty) return;
        var index = playlist.entries.indexWhere((e) => e.path == abs);
        if (index < 0) index = 0;
        final width = await SettingsService.loadAudioPlaylistWidth();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => AudioPlayerPage(
              playlist: playlist,
              initialIndex: index,
              title: widget.item.info.title,
              initialPlaylistWidth: width,
            ),
          ),
        );
        return;
      }
      // txt/epub/pdf/md → 内置电子书阅读器
      if (EbookService.isReadableFile(abs)) {
        final playlist = await EbookPlaylistService.buildFromPath(
          SourceService.filesDirOf(widget.item.path),
        );
        if (!mounted) return;
        if (playlist.entries.isEmpty) return;
        final norm = abs.replaceAll('\\', '/').toLowerCase();
        var index = playlist.entries.indexWhere(
          (e) => e.replaceAll('\\', '/').toLowerCase() == norm,
        );
        if (index < 0) index = 0;
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => EbookReaderPage(
              playlist: playlist,
              initialIndex: index,
              title: widget.item.info.title,
            ),
          ),
        );
        return;
      }
      // 其余交给系统默认程序
      Process.run('cmd', ['/c', 'start', '', abs]);
    } catch (_) {
      if (mounted) _toast(Strings.t('srcOpenFailed'), error: true);
    }
  }

  /// 从条目附件 chips 打开：rel → 附件记录。
  Future<void> _openAttachmentRel(String rel) async {
    final match = _attachments.where((a) => a.rel == rel).firstOrNull;
    if (match == null) {
      _toast(Strings.t('srcAttachmentMissing'));
      return;
    }
    await _openAttachment(match);
  }

  /// 收集 `.source/files/` 下全部网页附件（html/htm/mhtml/mht，排序）。
  Future<List<String>> _collectWebFiles() async {
    final dir = Directory(SourceService.filesDirOf(widget.item.path));
    final out = <String>[];
    if (!await dir.exists()) return out;
    try {
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final lower = e.path.toLowerCase();
        if (lower.endsWith('.html') ||
            lower.endsWith('.htm') ||
            lower.endsWith('.mhtml') ||
            lower.endsWith('.mht')) {
          out.add(e.path);
        }
      }
    } catch (_) {}
    out.sort();
    return out;
  }

  static bool _isVideoFile(String path) {
    final ext = path.toLowerCase().split('.').last;
    return const {
      'mp4',
      'mkv',
      'avi',
      'mov',
      'wmv',
      'flv',
      'webm',
      'm4v',
    }.contains(ext);
  }

  // ====================== 小工具 ======================

  /// 把文本中出现的 URL 渲染成蓝色下划线并可点击打开（对齐项目描述样式）。
  ///
  /// 自由格式的下载链接说明里可能混着提取码、中文备注等，因此按
  /// `https?://` 逐段切分，只给真正的 URL 挂手势。
  Widget _buildUrlText(double c, ColorScheme cs, String text) {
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
            decorationColor: cs.primary.withValues(alpha: 0.5),
          ),
          recognizer: TapGestureRecognizer()..onTap = () => _openUrl(url),
        ),
      );
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
        children: spans,
      ),
    );
  }

  void _copyText(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _toast(Strings.t('srcCopied'));
  }

  void _openUrl(String url) {
    // rundll32 直调 URL 协议处理器，避免 cmd start 对 URL 中
    // & 等字符的转义问题。
    Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.orange.shade700 : null,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

class _Attachment {
  /// `.source/` 内相对路径（`files/` 开头，`/` 分隔）。
  final String rel;

  /// 绝对路径；快照模式下为 null（文件不在快照内，不可打开）。
  final String? absPath;
  final int sizeInBytes;
  final DateTime modifiedTime;

  const _Attachment({
    required this.rel,
    required this.absPath,
    this.sizeInBytes = 0,
    required this.modifiedTime,
  });
}
