import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import '../providers/library_state.dart';
import '../models/library_item.dart';
import '../models/audio_track.dart';
import '../widgets/video_player_page.dart';
import '../services/video_playlist_service.dart';
import '../widgets/audio_player_page.dart';
import '../services/audio_playlist_service.dart';
import '../widgets/comic_reader_page.dart';
import '../services/comic_playlist_service.dart';
import '../widgets/ebook_reader_page.dart';
import '../services/ebook_playlist_service.dart';
import '../widgets/edge_html_viewer_page.dart';
import 'category_panel.dart';
import 'detail_panel.dart';
import 'grid_area.dart';
import 'top_bar.dart';
import 'grid_display_settings_panel.dart';
import 'filter_panel.dart';
import 'edit_dialog.dart';
import 'create_item_dialog.dart';
import '../services/library_root_service.dart';
import '../services/settings_service.dart';
import '../services/translations.dart';
import 'library_root_selector.dart';
import 'settings_page.dart';
import 'dart:io';
import 'dart:math';
import 'compact_level.dart';
import '../services/script_service.dart';
import '../utils/app_quit.dart';

class ShellPage extends StatefulWidget {
  final ScriptService scriptService;
  final void Function(ThemeMode mode) onThemeChanged;
  final void Function(Color? color) onAccentChanged;
  final void Function(GridSettings settings) onGridSettingsChanged;
  final GridSettings gridSettings;
  final BackgroundSettings backgroundSettings;
  final void Function(BackgroundSettings settings) onBackgroundChanged;
  final void Function(AppLocale locale) onLocaleChanged;

  const ShellPage({
    super.key,
    required this.scriptService,
    required this.onThemeChanged,
    required this.onAccentChanged,
    required this.onGridSettingsChanged,
    required this.gridSettings,
    required this.backgroundSettings,
    required this.onBackgroundChanged,
    required this.onLocaleChanged,
  });

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> with WindowListener {
  final ValueNotifier<double> _leftPanelWidth = ValueNotifier(200);
  final ValueNotifier<double> _rightPanelWidth = ValueNotifier(280);
  static const double _minPanelWidth = 120;
  static const double _maxPanelWidth = 400;

  /// 主区域分隔手柄宽度，标题栏三段需各自加上它才能与下方栏边界对齐。
  static const double _dragHandleWidth = 5;

  final ValueNotifier<double> _filePanelHeight = ValueNotifier(165);
  static const double _minFilePanelHeight = 80;
  static const double _maxFilePanelHeight = 400;

  final LibraryState _state = LibraryState();

  final TextEditingController _searchController = TextEditingController();

  final LibraryRootService _rootService = LibraryRootService();

  /// 全局按住滑动拖选会话：任意位置按下即激活，抬起/取消结束。
  /// 各支持区域（左侧树/分类/标签页/网格卡片）据此在指针划入时切换选中。
  final ValueNotifier<bool> _dragSession = ValueNotifier(false);

  bool _isMaximized = false;
  bool _createDialogShowing = false;

  /// 最近一次"正常窗口"的尺寸与位置（最大化期间不更新，用于退出全屏/重启后恢复）。
  WindowState _lastNormal = const WindowState(
    dx: 10,
    dy: 10,
    width: 1280,
    height: 720,
  );

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    SettingsService.loadWindowState().then((s) {
      _lastNormal = s.copyWith(isMaximized: false);
      // 启动时若上次为全屏，使内存状态与实际窗口一致
      if (s.isMaximized) {
        setState(() => _isMaximized = true);
        // 以正常窗口打开后，首帧再切换为全屏，绕过 window_manager 在启动期
        // maximize 会被原生 runner 的 ShowWindow(SW_SHOWNORMAL) 还原的问题。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Future.delayed(const Duration(milliseconds: 60), () {
            if (mounted) windowManager.maximize();
          });
        });
      }
    });
    _initLibrary();
    _state.init();
    _initLayout();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _ensureWindowOnScreen(),
    );
  }

  @override
  void didUpdateWidget(covariant ShellPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 切换解锁方式时清空旧的解锁记录，避免换回点击/悬浮模式后仍显示原图。
    if (oldWidget.gridSettings.r18UnlockMode !=
        widget.gridSettings.r18UnlockMode) {
      _state.clearR18Reveals();
    }
  }

  /// 启动后检查窗口是否在可见屏幕范围内。
  /// 防止换显示器后（如 4K→1080p）窗口位置在屏幕外导致看不见。
  Future<void> _ensureWindowOnScreen() async {
    try {
      // 全屏（最大化）时不 reposition，避免 setPosition 使窗口退回窗口化
      if (await windowManager.isMaximized()) return;
      if (!mounted) return;
      final display = View.of(context).display;
      final screenW = display.size.width / display.devicePixelRatio;
      final screenH = display.size.height / display.devicePixelRatio;
      final pos = await windowManager.getPosition();
      final size = await windowManager.getSize();
      // 窗口与主屏完全无交集 → 移到默认位置
      if (pos.dx >= screenW ||
          pos.dy >= screenH ||
          pos.dx + size.width <= 0 ||
          pos.dy + size.height <= 0) {
        await windowManager.setPosition(const Offset(10, 10));
      }
    } catch (_) {}
  }

  Future<void> _initLibrary() async {
    final lastPath = await _rootService.getCurrentRootPath();
    if (lastPath != null && Directory(lastPath).existsSync()) {
      await _state.scan(lastPath);
    } else {
      _state.markNoLibrarySelected();
    }
  }

  Future<void> _initLayout() async {
    final layout = await SettingsService.loadLayout();
    _leftPanelWidth.value = layout.leftPanelWidth;
    _rightPanelWidth.value = layout.rightPanelWidth;
    _filePanelHeight.value = layout.filePanelHeight;
  }

  Future<void> _onRootSelected(String path) async {
    await _rootService.setCurrentRootPath(path);
    await _state.scan(path);
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          libraryRootPath: _state.currentRootPath,
          scriptService: widget.scriptService,
          onThemeChanged: widget.onThemeChanged,
          onAccentChanged: widget.onAccentChanged,
          onGridSettingsChanged: widget.onGridSettingsChanged,
          backgroundSettings: widget.backgroundSettings,
          onBackgroundChanged: widget.onBackgroundChanged,
          onLocaleChanged: widget.onLocaleChanged,
          onSearchScopeChanged: _state.setSearchScope,
          searchScope: _state.searchScope,
        ),
      ),
    );
  }

  void _openGridDisplaySettings() {
    showDialog(
      context: context,
      builder: (_) => GridDisplaySettingsPanel(
        initial: widget.gridSettings,
        onChanged: widget.onGridSettingsChanged,
      ),
    );
  }

  void _openFilterPanel() {
    showDialog(
      context: context,
      builder: (_) => FilterPanel(
        initial: _state.itemFilter,
        onChanged: _state.setItemFilter,
      ),
    );
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _leftPanelWidth.dispose();
    _rightPanelWidth.dispose();
    _filePanelHeight.dispose();
    _dragSession.dispose();
    _state.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    setState(() => _isMaximized = true);
    // 仅记录全屏标志，保留上一次正常窗口尺寸（不写入全屏尺寸）
    SettingsService.saveWindowState(_lastNormal.copyWith(isMaximized: true));
  }

  @override
  void onWindowUnmaximize() {
    setState(() => _isMaximized = false);
    // 退出全屏后回到上次正常尺寸，更新并保存
    _updateLastNormal().then(
      (_) => SettingsService.saveWindowState(_lastNormal),
    );
  }

  @override
  void onWindowResize() {
    if (!_isMaximized) _updateLastNormal();
  }

  @override
  void onWindowMove() {
    if (!_isMaximized) _updateLastNormal();
  }

  /// 记录当前（非全屏）窗口尺寸到内存，供退出全屏/重启后恢复。
  Future<void> _updateLastNormal() async {
    if (_isMaximized) return;
    final pos = await windowManager.getPosition();
    final size = await windowManager.getSize();
    _lastNormal = WindowState(
      dx: pos.dx,
      dy: pos.dy,
      width: size.width,
      height: size.height,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = widget.backgroundSettings;
    final hasBg = bg.path != null;
    // 全局拖选会话：设置开启时传入各支持区域，否则为 null（不启用）。
    final dragSession = widget.gridSettings.dragSelectQuickSwitch
        ? _dragSession
        : null;
    return CompactLevel(
      level: widget.gridSettings.compactLevel,
      child: Scaffold(
        body: Stack(
          children: [
            if (hasBg)
              Positioned.fill(
                child: Image.file(
                  File(bg.path!),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            Listener(
              // 仅左键激活拖选会话；右键按住滑动不触发选中。
              onPointerDown: (event) {
                if (event.buttons & kPrimaryButton != 0 &&
                    !HardwareKeyboard.instance.isControlPressed &&
                    !HardwareKeyboard.instance.isShiftPressed &&
                    !HardwareKeyboard.instance.isAltPressed &&
                    !HardwareKeyboard.instance.isMetaPressed) {
                  _dragSession.value = true;
                }
              },
              onPointerUp: (_) => _dragSession.value = false,
              onPointerCancel: (_) => _dragSession.value = false,
              // 自愈：指针拖出窗口/失焦导致 up 丢失时，会话保持激活；
              // hover 事件只会在无按键时产生，下次移动即复位会话，
              // 避免悬停误选。
              onPointerHover: (_) => _dragSession.value = false,
              child: Column(
                children: [
                  _buildTitleBar(cs),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: _state,
                      builder: (context, _) => _buildBody(dragSession),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: _state,
                    builder: (context, _) {
                      if (_state.copyProgress < 0) {
                        return const SizedBox.shrink();
                      }
                      final cs = Theme.of(context).colorScheme;
                      return Container(
                        height: 24,
                        color: cs.surfaceContainerHigh,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 160,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: LinearProgressIndicator(
                                  value: _state.copyProgress >= 1.0
                                      ? 1.0
                                      : _state.copyProgress,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                _state.copyStatus,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _state.copyProgress >= 1.0
                                      ? Colors.green
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  // 快照模式常驻警告栏：提示当前为快照预览（只读），右侧返回资源库
                  ListenableBuilder(
                    listenable: _state,
                    builder: (context, _) {
                      final snap = _state.activeSnapshot;
                      if (!_state.isSnapshotMode || snap == null) {
                        return const SizedBox.shrink();
                      }
                      final cs = Theme.of(context).colorScheme;
                      final dark = cs.brightness == Brightness.dark;
                      final bg = dark
                          ? Colors.amber.shade900
                          : Colors.amber.shade100;
                      final fg = dark
                          ? Colors.amber.shade100
                          : Colors.amber.shade900;
                      return Container(
                        height: 30,
                        color: bg,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: fg,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                Strings.tn('snapshotModeBanner', {
                                  'name': snap.name,
                                  'time': _formatSnapshotTime(snap.createdAt),
                                }),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: fg),
                              ),
                            ),
                            TextButton(
                              onPressed: _exitSnapshot,
                              style: TextButton.styleFrom(
                                foregroundColor: fg,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 0,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                Strings.t('backToLibrary'),
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 快照警告栏时间格式：yyyy-MM-dd HH:mm。
  String _formatSnapshotTime(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }

  /// 退出快照并返回源资源库；源路径已不存在时提示用户。
  Future<void> _exitSnapshot() async {
    final ok = await _state.exitSnapshot();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('snapshotBackSourceMissing')),
          backgroundColor: Colors.orange.shade700,
        ),
      );
    }
  }

  Widget _buildTitleBar(ColorScheme cs) {
    final c = CompactLevel.of(context);
    final bg = widget.backgroundSettings;
    final hasBg = bg.path != null;
    final opacity = hasBg ? bg.middleOpacity : 1.0;
    const captionMinWidth = 3 * 46; // 最小化/最大化/关闭三个按钮的固定宽度之和
    return ListenableBuilder(
      listenable: Listenable.merge([_leftPanelWidth, _rightPanelWidth]),
      builder: (context, _) {
        // 标题栏三段宽度与下方栏对齐：左段=左栏+左手柄，右段=右栏+右手柄。
        final left = _leftPanelWidth.value + _dragHandleWidth;
        final right = max(
          _rightPanelWidth.value + _dragHandleWidth,
          captionMinWidth * c,
        );
        return SizedBox(
          height: 32 * c,
          child: Stack(
            children: [
              // 底层：整条统一背景 + 可拖拽窗口（无分段接缝；上层控件会拦截点击，空白处穿透到此层触发拖窗）
              Positioned.fill(
                child: DragToMoveArea(
                  child: Container(
                    color: cs.surfaceContainerHigh.withValues(alpha: opacity),
                  ),
                ),
              ),
              // 上层：三段布局，全透明，仅交互控件拦截点击
              Positioned.fill(
                child: Row(
                  children: [
                    // 左段：标题（包 DragToMoveArea 保证可拖拽；Icon/Text 会吸收事件，需显式包裹）
                    SizedBox(
                      width: left,
                      child: DragToMoveArea(
                        child: Padding(
                          padding: EdgeInsets.only(left: 12 * c, right: 12 * c),
                          child: Row(
                            children: [
                              Icon(
                                Icons.menu_book,
                                size: 14 * c,
                                color: cs.onSurface,
                              ),
                              SizedBox(width: 6 * c),
                              Text(
                                'Vivy Library',
                                style: TextStyle(
                                  fontSize: 12 * c,
                                  color: cs.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 中段：TopBar（设置/搜索靠左，排序/顺序/刷新/网格靠右）；监听 _state 以刷新排序/顺序/搜索显示
                    Expanded(
                      child: ListenableBuilder(
                        listenable: _state,
                        builder: (context, _) => TopBar(
                          state: _state,
                          searchController: _searchController,
                          onSettingsTap: _openSettings,
                          onGridDisplayTap: _openGridDisplaySettings,
                          onFilterTap: _openFilterPanel,
                        ),
                      ),
                    ),
                    // 右段：窗口控制按钮
                    SizedBox(
                      width: right,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _CaptionButton(
                            icon: Icons.horizontal_rule,
                            onTap: () => windowManager.minimize(),
                            compactLevel: c,
                          ),
                          _CaptionButton(
                            icon: _isMaximized
                                ? Icons.crop_square
                                : Icons.crop_16_9,
                            onTap: () {
                              if (_isMaximized) {
                                windowManager.unmaximize();
                              } else {
                                windowManager.maximize();
                              }
                            },
                            compactLevel: c,
                          ),
                          _CaptionButton(
                            icon: Icons.close,
                            onTap: () => quitApp(),
                            isClose: true,
                            compactLevel: c,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(ValueListenable<bool>? dragSession) {
    if (_state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_state.error != null) {
      return Center(
        child: Text(
          Strings.tn('scanFailed', {'error': '${_state.error}'}),
          style: const TextStyle(color: Colors.red),
        ),
      );
    }
    if (_state.currentRootPath.isEmpty) {
      final c = CompactLevel.of(context);
      return Column(
        children: [
          Container(
            height: 32 * c,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            padding: EdgeInsets.symmetric(horizontal: 12 * c),
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: 24 * c,
              child: LibraryRootSelector(
                state: _state,
                onRootSelected: _onRootSelected,
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                Strings.t('selectLibraryFirst'),
                style: const TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ),
          ),
        ],
      );
    }
    return _buildMainArea(dragSession);
  }

  Widget _buildMainArea(ValueListenable<bool>? dragSession) {
    final cs = Theme.of(context).colorScheme;
    final bg = widget.backgroundSettings;
    final hasBg = bg.path != null;
    final leftAlpha = hasBg ? bg.leftOpacity : 1.0;
    final middleAlpha = hasBg ? bg.middleOpacity : 1.0;
    final rightAlpha = hasBg ? bg.rightOpacity : 1.0;
    return Row(
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _leftPanelWidth,
          builder: (context, width, _) {
            return SizedBox(
              width: width,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    color: cs.surfaceContainerLow.withValues(alpha: leftAlpha),
                    child: LibraryRootSelector(
                      state: _state,
                      onRootSelected: _onRootSelected,
                    ),
                  ),
                  Divider(height: 1, color: cs.outlineVariant),
                  Expanded(
                    child: CategoryPanel(
                      root: _state.categoryRoot,
                      selectedCategoryPath: _state.selectedCategoryPath,
                      onCategorySelected: _state.setSelectedCategory,
                      expandedPaths: _state.expandedPaths,
                      onToggleExpand: _state.toggleExpand,
                      backgroundOpacity: leftAlpha,
                      dragSelect: dragSession,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        _buildDragHandle(onDrag: _resizeLeftPanel, onDragEnd: _saveLayout),
        Expanded(
          child: ValueListenableBuilder<double>(
            valueListenable: _filePanelHeight,
            builder: (context, fileHeight, _) {
              return GridArea(
                items: _state.filteredAndSortedItems,
                subDirs: _state.filteredSubDirs,
                files: _state.filteredDirectFiles,
                state: _state,
                scriptService: widget.scriptService,
                dragSelect: dragSession,
                filePanelHeight: fileHeight,
                onFilePanelResize: _resizeFilePanel,
                onFilePanelResizeEnd: _saveLayout,
                onEditRequest: (targets, isBatch) {
                  showDialog(
                    context: context,
                    builder: (_) => EditDialog(
                      targets: targets,
                      isBatch: isBatch,
                      state: _state,
                    ),
                  );
                },
                onFolderEditRequest: (folder) {
                  showDialog(
                    context: context,
                    builder: (_) => EditDialog(
                      targets: const [],
                      isBatch: false,
                      state: _state,
                      folderTargets: [folder],
                    ),
                  );
                },
                onFolderBatchEditRequest: (folders) {
                  showDialog(
                    context: context,
                    builder: (_) => EditDialog(
                      targets: const [],
                      isBatch: true,
                      state: _state,
                      folderTargets: folders,
                    ),
                  );
                },
                gridSettings: widget.gridSettings,
                middleOpacity: middleAlpha,
                onCreateItem: () {
                  if (_createDialogShowing) return;
                  _createDialogShowing = true;
                  _state.setModalDropActive(true);
                  showDialog(
                    context: context,
                    builder: (_) => CreateItemDialog(
                      state: _state,
                      defaultParentPath: _state.selectedCategoryPath,
                    ),
                  ).whenComplete(() {
                    _createDialogShowing = false;
                    _state.setModalDropActive(false);
                  });
                },
                onFileDrop: (paths) {
                  if (_createDialogShowing) return;
                  _createDialogShowing = true;
                  _state.setModalDropActive(true);
                  final first = paths.first
                      .replaceAll('\\', '/')
                      .split('/')
                      .last;
                  final title = first.contains('.')
                      ? first.substring(0, first.lastIndexOf('.'))
                      : first;
                  showDialog(
                    context: context,
                    builder: (_) => CreateItemDialog(
                      state: _state,
                      defaultParentPath: _state.selectedCategoryPath,
                      prefilledTitle: title,
                      prefilledImportPaths: paths,
                    ),
                  ).whenComplete(() {
                    _createDialogShowing = false;
                    _state.setModalDropActive(false);
                  });
                },
                onOpenVideoPlayer: _openVideoPlayer,
                onOpenAudioPlayer: _openAudioPlayer,
                onOpenComicReader: _openComicReader,
                onOpenEbookReader: _openEbookReader,
                onOpenEdgeHtml: _openEdgeHtml,
                onOpenMarkdown: _openMarkdown,
              );
            },
          ),
        ),
        _buildDragHandle(onDrag: _resizeRightPanel, onDragEnd: _saveLayout),
        ValueListenableBuilder<double>(
          valueListenable: _rightPanelWidth,
          builder: (context, width, _) {
            return SizedBox(
              width: width,
              child: DetailPanel(
                item: _state.selectedItem,
                effectiveInfo: _state.selectedItem != null
                    ? _state.effectiveInfo(_state.selectedItem!)
                    : null,
                folder: _state.selectedFolder,
                file: _state.selectedFile,
                backgroundOpacity: rightAlpha,
                showBottomFilePanel: widget.gridSettings.showBottomFilePanel,
                keepDetailTabOnSelection:
                    widget.gridSettings.keepDetailTabOnSelection,
                dragSelect: dragSession,
                state: _state,
                scriptService: widget.scriptService,
                gifMode: widget.gridSettings.fileGifMode,
                onOpenVideoPlayer: _openVideoPlayer,
                onOpenAudioPlayer: _openAudioPlayer,
                onOpenComicReader: _openComicReader,
                onOpenEbookReader: _openEbookReader,
                onOpenEdgeHtml: _openEdgeHtml,
                onOpenMarkdown: _openMarkdown,
                onReferenceTap: (uuid) {
                  final ok = _state.selectByUuid(uuid);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(Strings.t('targetNotFound')),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
                onSubprojectTap: (entry) async {
                  if (_state.isSnapshotMode) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(Strings.t('snapshotNotSupported')),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                    return;
                  }
                  final ok = await _state.selectSubproject(entry);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(Strings.t('targetNotFound')),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
                onSearchByQuery: (query) {
                  _state.setSearchQuery(query);
                  _searchController.text = query;
                  _searchController.selection = TextSelection.collapsed(
                    offset: query.length,
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildDragHandle({
    required void Function(double) onDrag,
    VoidCallback? onDragEnd,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanUpdate: (details) => onDrag(details.delta.dx),
        onPanEnd: (_) => onDragEnd?.call(),
        child: Container(width: _dragHandleWidth, color: Colors.transparent),
      ),
    );
  }

  void _resizeLeftPanel(double dx) {
    _leftPanelWidth.value = (_leftPanelWidth.value + dx).clamp(
      _minPanelWidth,
      _maxPanelWidth,
    );
  }

  void _resizeRightPanel(double dx) {
    _rightPanelWidth.value = (_rightPanelWidth.value - dx).clamp(
      _minPanelWidth,
      _maxPanelWidth,
    );
  }

  void _resizeFilePanel(double dy) {
    _filePanelHeight.value = (_filePanelHeight.value - dy).clamp(
      _minFilePanelHeight,
      _maxFilePanelHeight,
    );
  }

  void _saveLayout() {
    SettingsService.saveLayout(
      LayoutState(
        leftPanelWidth: _leftPanelWidth.value,
        rightPanelWidth: _rightPanelWidth.value,
        filePanelHeight: _filePanelHeight.value,
      ),
    );
  }

  /// 快照模式下受限操作统一拦截：toast 提示并返回 true（已拦截）。
  bool _snapshotBlocked() {
    if (!_state.isSnapshotMode) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(Strings.t('snapshotNotSupported')),
        duration: const Duration(seconds: 1),
      ),
    );
    return true;
  }

  /// 打开内置视频播放器：递归扫描项目内所有视频构建播放列表，
  /// [startPath] 指定从哪个视频开始播放（底部面板双击视频文件时传入）。
  Future<void> _openVideoPlayer(LibraryItem item, {String? startPath}) async {
    if (_snapshotBlocked()) return;
    final playlist = await VideoPlaylistService.build(item);
    final playlistWidth = await SettingsService.loadPlayerPlaylistWidth();
    // 预加载播放列表/毫秒开关以填充同步缓存，避免播放器首帧按默认闪现后跳变。
    await SettingsService.loadPlayerShowPlaylist();
    await SettingsService.loadPlayerShowMilliseconds();
    await SettingsService.loadVideoSort();
    if (!mounted) return;
    if (playlist.entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('noVideoFiles')),
          backgroundColor: Colors.orange.shade700,
        ),
      );
      return;
    }
    final startIndex = startPath != null
        ? playlist.entries.indexWhere((e) => e.path == startPath)
        : 0;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => VideoPlayerPage(
          playlist: playlist,
          initialIndex: startIndex < 0 ? 0 : startIndex,
          title: item.info.title,
          initialPlaylistWidth: playlistWidth,
        ),
      ),
    );
  }

  /// 已构建的音频播放列表缓存（按项目路径）。重复打开同一项目直接克隆复用，
  /// 避免每次都全量扫描文件系统 + 全量重建条目树；条目 meta 经 clone 保留，
  /// 配合 [AudioMetadataService] 的跨页面缓存，封面/时长即时显示、不重探、不泄漏。
  static final Map<String, AudioPlaylist> _audioPlaylistCache = {};

  /// 打开内置音频播放器：递归扫描项目内所有音频构建播放列表，
  /// [startPath] 指定从哪个音频开始播放（底部面板双击音频文件时传入）。
  Future<void> _openAudioPlayer(LibraryItem item, {String? startPath}) async {
    if (_snapshotBlocked()) return;
    // 同一项目只扫描构建一次；之后每次打开都克隆独立副本（meta 保留），
    // 使页面级排序/展开/当前索引等状态互不干扰，且不再重复读盘/重探。
    final built = _audioPlaylistCache[item.path] ??=
        await AudioPlaylistService.build(item);
    final playlist = built.clone();
    final playlistWidth = await SettingsService.loadAudioPlaylistWidth();
    // 预加载音频偏好以填充同步缓存，避免首帧按默认闪现后跳变。
    await SettingsService.loadAudioShowPlaylist();
    await SettingsService.loadAudioShowLyrics();
    await SettingsService.loadAudioSort();
    if (!mounted) return;
    if (playlist.entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('noAudioFiles')),
          backgroundColor: Colors.orange.shade700,
        ),
      );
      return;
    }
    final startIndex = startPath != null
        ? playlist.entries.indexWhere((e) => e.path == startPath)
        : 0;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AudioPlayerPage(
          playlist: playlist,
          initialIndex: startIndex < 0 ? 0 : startIndex,
          title: item.info.title,
          initialPlaylistWidth: playlistWidth,
        ),
      ),
    );
  }

  /// 打开内置图片/漫画阅读器：递归扫描项目内所有图片与 zip/cbz 构建阅读列表，
  /// [startPath] 指定从哪张图片/压缩包开始阅读（底部面板双击图片/压缩包时传入）。
  /// 双击单个压缩包时只索引该包（避免递归扫描整个项目目录）。
  Future<void> _openComicReader(LibraryItem item, {String? startPath}) async {
    if (_snapshotBlocked()) return;
    final playlist =
        (startPath != null && ComicPlaylistService.isArchiveFile(startPath))
        ? await ComicPlaylistService.buildFromArchive(startPath)
        : await ComicPlaylistService.build(item);
    // 预加载阅读偏好以填充同步缓存，避免首帧按默认闪现后跳变。
    await SettingsService.loadReaderLayoutMode();
    await SettingsService.loadReaderDirection();
    await SettingsService.loadReaderFitMode();
    await SettingsService.loadReaderShowThumbnails();
    await SettingsService.loadReaderShowPageNumber();
    final thumbWidth = await SettingsService.loadReaderThumbnailWidth();
    if (!mounted) return;
    if (playlist.entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('noComicFiles')),
          backgroundColor: Colors.orange.shade700,
        ),
      );
      return;
    }
    var startIndex = 0;
    if (startPath != null) {
      final norm = startPath.replaceAll('\\', '/').toLowerCase();
      startIndex = playlist.entries.indexWhere((e) {
        if (e.isArchived) {
          return e.archivePath != null &&
              e.archivePath!.replaceAll('\\', '/').toLowerCase() == norm;
        }
        return e.sourcePath != null &&
            e.sourcePath!.replaceAll('\\', '/').toLowerCase() == norm;
      });
      if (startIndex < 0) startIndex = 0;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ComicReaderPage(
          playlist: playlist,
          initialIndex: startIndex,
          title: item.info.title,
          initialThumbnailWidth: thumbWidth,
        ),
      ),
    );
  }

  /// 打开内置电子书阅读器：递归扫描项目内所有 txt/epub/pdf/md 构建书列表，
  /// [startPath] 指定从哪本书开始阅读（底部面板双击电子书文件时传入）。
  Future<void> _openEbookReader(LibraryItem item, {String? startPath}) async {
    if (_snapshotBlocked()) return;
    final playlist = await EbookPlaylistService.build(item);
    // 预加载阅读设置以填充同步缓存，避免首帧按默认值闪现后跳变。
    await SettingsService.loadEbookReadMode();
    await SettingsService.loadEbookFontSize();
    await SettingsService.loadEbookLineHeight();
    await SettingsService.loadEbookFontFamily();
    await SettingsService.loadEbookTheme();
    await SettingsService.loadEbookPageMargin();
    await SettingsService.loadEbookJustify();
    await SettingsService.loadEbookShowToc();
    await SettingsService.loadEbookTocWidth();
    if (!mounted) return;
    if (playlist.entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('noEbookFiles')),
          backgroundColor: Colors.orange.shade700,
        ),
      );
      return;
    }
    var startIndex = 0;
    if (startPath != null) {
      final norm = startPath.replaceAll('\\', '/').toLowerCase();
      startIndex = playlist.entries.indexWhere(
        (e) => e.replaceAll('\\', '/').toLowerCase() == norm,
      );
      if (startIndex < 0) startIndex = 0;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => EbookReaderPage(
          playlist: playlist,
          initialIndex: startIndex,
          title: item.info.title,
        ),
      ),
    );
  }

  /// 打开内置网页浏览器：收集项目内指定扩展名的文件构建打开流程，
  /// [noFilesKey] 为无文件时的提示文案键，[startPath] 指定从哪个文件
  /// 开始（底部面板双击文件时传入）。
  ///
  /// 必须递归收集：底部文件面板支持下钻子目录后，双击的网页/文档可能位于
  /// 任意层级；若只收集顶层，[startPath] 匹配不到就会退回第 0 个文件、
  /// 打开错误的页面。深度上限用于防御目录链接成环。
  Future<void> _openWebPage(
    LibraryItem item, {
    required List<String> extensions,
    required String noFilesKey,
    String? startPath,
  }) async {
    if (_snapshotBlocked()) return;
    final dir = Directory(item.path);
    final files = <String>[];
    if (dir.existsSync()) {
      try {
        _collectByExtensions(dir, extensions, files, 0);
        files.sort();
      } catch (_) {}
    }
    if (!mounted) return;
    if (files.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t(noFilesKey)),
          backgroundColor: Colors.orange.shade700,
        ),
      );
      return;
    }
    var startIndex = 0;
    if (startPath != null) {
      final norm = startPath.replaceAll('\\', '/').toLowerCase();
      startIndex = files.indexWhere(
        (e) => e.replaceAll('\\', '/').toLowerCase() == norm,
      );
      if (startIndex < 0) startIndex = 0;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => EdgeHtmlViewerPage(
          title: item.info.title,
          rootPath: item.path,
          htmlFiles: files,
          initialIndex: startIndex,
        ),
      ),
    );
  }

  /// 递归收集 [dir] 下匹配 [extensions] 的文件路径（不跟随目录链接，深度上限 8）。
  void _collectByExtensions(
    Directory dir,
    List<String> extensions,
    List<String> out,
    int depth,
  ) {
    if (depth > 8) return;
    List<FileSystemEntity> list;
    try {
      list = dir.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in list) {
      if (e is File) {
        final name = e.path.toLowerCase();
        if (extensions.any(name.endsWith)) out.add(e.path);
      } else if (e is Directory) {
        _collectByExtensions(e, extensions, out, depth + 1);
      }
    }
  }

  /// 打开内置网页浏览器：递归收集项目内 html/mhtml 文件，
  /// [startPath] 指定从哪个网页开始（底部面板双击网页文件时传入）。
  Future<void> _openEdgeHtml(LibraryItem item, {String? startPath}) =>
      _openWebPage(
        item,
        extensions: const ['.html', '.htm', '.mhtml', '.mht'],
        noFilesKey: 'noHtmlFiles',
        startPath: startPath,
      );

  /// 打开内置网页浏览器：递归收集项目内 markdown 文件，
  /// [startPath] 指定从哪个文档开始（底部面板双击文档文件时传入）。
  Future<void> _openMarkdown(LibraryItem item, {String? startPath}) =>
      _openWebPage(
        item,
        extensions: const ['.md', '.markdown'],
        noFilesKey: 'noMarkdownFiles',
        startPath: startPath,
      );
}

class _CaptionButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isClose;
  final double compactLevel;

  const _CaptionButton({
    required this.icon,
    required this.onTap,
    this.isClose = false,
    this.compactLevel = 1.0,
  });

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hoverBg = widget.isClose
        ? Colors.red.shade600
        : cs.onSurface.withValues(alpha: 0.1);
    final iconColor = widget.isClose && _hovered
        ? Colors.white
        : (widget.isClose ? Colors.red.shade300 : cs.onSurfaceVariant);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 46 * widget.compactLevel,
          height: 32 * widget.compactLevel,
          color: _hovered ? hoverBg : Colors.transparent,
          child: Center(
            child: Icon(
              widget.icon,
              size: 12 * widget.compactLevel,
              color: iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
