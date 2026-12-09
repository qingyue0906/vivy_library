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
import '../services/system_shell.dart';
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
import 'window_maximize_state.dart';

part 'source_manager_entries.dart';
part 'source_manager_attachments.dart';
part 'source_manager_actions.dart';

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

class _SourceManagerPageState extends WindowMaximizeState<SourceManagerPage> {
  bool _loading = true;
  SourceBundle _bundle = SourceBundle.empty();
  List<_Attachment> _attachments = [];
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

  void _refresh(VoidCallback fn) => setState(fn);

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
                  icon: isMaximized ? Icons.crop_square : Icons.crop_16_9,
                  tooltip: Strings.t('maximize'),
                  padding: 8,
                  iconSize: 16,
                  onTap: toggleMaximize,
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
