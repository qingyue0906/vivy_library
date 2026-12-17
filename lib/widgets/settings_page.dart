import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:window_manager/window_manager.dart';
import '../services/app_data_service.dart';
import '../services/script_service.dart';
import '../services/settings_service.dart';
import '../services/system_shell.dart';
import '../services/translations.dart';
import '../utils/app_quit.dart';
import 'smooth_scroll.dart';
import 'scripts/scripts_settings_view.dart';

part 'settings_page_about.dart';
part 'settings_page_general.dart';
part 'settings_page_scripts.dart';
part 'settings_page_theme.dart';
part 'settings_page_ui.dart';

class SettingsPage extends StatefulWidget {
  final int initialTabIndex;
  final String libraryRootPath;
  final void Function(ThemeMode mode) onThemeChanged;
  final void Function(GridSettings settings) onGridSettingsChanged;
  final BackgroundSettings backgroundSettings;
  final void Function(BackgroundSettings settings) onBackgroundChanged;
  final void Function(AppLocale locale) onLocaleChanged;
  final ScriptService scriptService;
  final void Function(Color? color) onAccentChanged;
  final void Function(SearchScope scope) onSearchScopeChanged;
  final SearchScope searchScope;
  final bool mergeDateGroups;
  final ValueChanged<bool> onMergeDateGroupsChanged;

  const SettingsPage({
    super.key,
    this.initialTabIndex = 0,
    required this.libraryRootPath,
    required this.onThemeChanged,
    required this.onGridSettingsChanged,
    required this.backgroundSettings,
    required this.onBackgroundChanged,
    required this.onLocaleChanged,
    required this.scriptService,
    required this.onAccentChanged,
    required this.onSearchScopeChanged,
    required this.searchScope,
    required this.mergeDateGroups,
    required this.onMergeDateGroupsChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  ThemeMode _themeMode = ThemeMode.system;
  Color? _accentColor;
  GridSettings _gridSettings = const GridSettings();
  late BackgroundSettings _bgSettings;
  late AppLocale _locale;
  late SearchScope _searchScope;
  late bool _mergeDateGroups;

  final _itemsPerRowCtrl = TextEditingController();
  final _minItemsPerRowCtrl = TextEditingController();
  final _maxItemsPerRowCtrl = TextEditingController();

  void _syncNumberField(TextEditingController ctrl, int value) {
    final text = value.toString();
    if (ctrl.text != text) ctrl.text = text;
  }

  void _syncNumberFields() {
    _syncNumberField(_itemsPerRowCtrl, _gridSettings.itemsPerRow);
    _syncNumberField(_minItemsPerRowCtrl, _gridSettings.minItemsPerRow);
    _syncNumberField(_maxItemsPerRowCtrl, _gridSettings.maxItemsPerRow);
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 5,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 4),
    );
    _bgSettings = widget.backgroundSettings;
    _locale = Strings.currentLocale;
    _searchScope = widget.searchScope;
    _mergeDateGroups = widget.mergeDateGroups;
    _syncNumberFields();
    _load();
  }

  bool _collapseSingleFolders = true;

  /// 创建快照时是否递归记录子目录内容（默认开启，见"数据"标签页）。
  bool _snapshotNestedFiles = true;

  Future<void> _load() async {
    final theme = await SettingsService.loadThemeMode();
    final grid = await SettingsService.loadGridSettings();
    final accent = await SettingsService.loadAccentColor();
    final collapse = await SettingsService.loadCollapseSingleFileFolders();
    final snapshotNested = await SettingsService.loadSnapshotNestedFiles();
    setState(() {
      _themeMode = theme;
      _gridSettings = grid;
      _accentColor = accent;
      _collapseSingleFolders = collapse;
      _snapshotNestedFiles = snapshotNested;
    });
    _syncNumberFields();
  }

  @override
  void dispose() {
    // 冲刷未落盘的改动（改为退出前保存，而不是丢弃）。
    _flushGridSave();
    _flushBgSave();
    _tabCtrl.dispose();
    _itemsPerRowCtrl.dispose();
    _minItemsPerRowCtrl.dispose();
    _maxItemsPerRowCtrl.dispose();
    super.dispose();
  }

  // ======== 网格设置：改动即生效，落盘/主界面应用统一走防抖 + 松开刷盘 ========

  static const _gridSaveDebounceMs = 300;
  static const _gridHoldMaxReschedules = 15;

  Timer? _gridSaveDebounce;
  int _gridHoldReschedules = 0;
  bool _gridSliderPressed = false;
  bool _gridSaveDirty = false;
  bool _gridPreviewPending = false;

  /// 离散控件（开关/下拉/数字输入等）改动即生效：立即预览，落盘经防抖。
  void _updateGridSettings(GridSettings next) {
    setState(() => _gridSettings = next);
    widget.onGridSettingsChanged(next);
    _gridSaveDirty = true;
    _gridPreviewPending = false;
    _scheduleGridSave();
  }

  /// 滑杆拖动：只更新本地显示，主界面应用与落盘都推迟到松开。
  void _updateGridSettingsOnSlider(GridSettings next) {
    setState(() => _gridSettings = next);
    _gridSaveDirty = true;
    _gridPreviewPending = true;
    _scheduleGridSave();
  }

  void _scheduleGridSave() {
    _gridSaveDebounce?.cancel();
    _gridSaveDebounce = Timer(
      const Duration(milliseconds: _gridSaveDebounceMs),
      () {
        _gridSaveDebounce = null;
        if (_gridSliderPressed) {
          // 手柄仍按下：继续等待松开；长时间按住（异常未松开）强制落盘一次。
          if (++_gridHoldReschedules >= _gridHoldMaxReschedules) {
            _gridHoldReschedules = 0;
            _flushGridSave();
          } else {
            _scheduleGridSave();
          }
          return;
        }
        _flushGridSave();
      },
    );
  }

  void _flushGridSave() {
    _gridSaveDebounce?.cancel();
    _gridSaveDebounce = null;
    _gridHoldReschedules = 0;
    if (!_gridSaveDirty && !_gridPreviewPending) return;
    _gridSaveDirty = false;
    if (_gridPreviewPending) {
      _gridPreviewPending = false;
      widget.onGridSettingsChanged(_gridSettings);
    }
    SettingsService.saveGridSettings(_gridSettings);
  }

  // ======== 背景设置：同样按下不保存，松开才应用/落盘 ========

  Timer? _bgSaveDebounce;
  int _bgHoldReschedules = 0;
  bool _bgSliderPressed = false;
  bool _bgSaveDirty = false;
  bool _bgPreviewPending = false;

  void _updateBackgroundSettings(BackgroundSettings next) {
    setState(() => _bgSettings = next);
    _bgSaveDirty = true;
    _bgPreviewPending = true;
    _scheduleBgSave();
  }

  void _scheduleBgSave() {
    _bgSaveDebounce?.cancel();
    _bgSaveDebounce = Timer(
      const Duration(milliseconds: _gridSaveDebounceMs),
      () {
        _bgSaveDebounce = null;
        if (_bgSliderPressed) {
          // 手柄仍按下：继续等待松开；长时间按住（异常未松开）强制落盘一次。
          if (++_bgHoldReschedules >= _gridHoldMaxReschedules) {
            _bgHoldReschedules = 0;
            _flushBgSave();
          } else {
            _scheduleBgSave();
          }
          return;
        }
        _flushBgSave();
      },
    );
  }

  void _flushBgSave() {
    _bgSaveDebounce?.cancel();
    _bgSaveDebounce = null;
    _bgHoldReschedules = 0;
    if (!_bgSaveDirty && !_bgPreviewPending) return;
    _bgSaveDirty = false;
    if (_bgPreviewPending) {
      _bgPreviewPending = false;
      widget.onBackgroundChanged(_bgSettings);
    }
    SettingsService.saveBackgroundSettings(_bgSettings);
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        body: Column(
          children: [
            Container(
              height: 30,
              color: cs.surfaceContainerHigh,
              child: Row(
                children: [
                  Expanded(
                    child: DragToMoveArea(
                      child: Container(
                        height: 30,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.menu_book,
                              size: 14,
                              color: cs.onSurface,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Vivy Library',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _windowButton(
                    Icons.horizontal_rule,
                    cs,
                    () => windowManager.minimize(),
                  ),
                  _windowButton(
                    Icons.crop_square,
                    cs,
                    () => windowManager.maximize(),
                  ),
                  _windowButton(
                    Icons.close,
                    cs,
                    () => quitApp(),
                    isClose: true,
                  ),
                ],
              ),
            ),
            Row(
              children: [
                InkWell(
                  onTap: () => Navigator.pop(context),
                  // 与 TabBar 涟漪一致：用主题强调色（primary）低透明度，
                  // 而非默认的灰色 splash，切换强调色时同步变化。
                  splashColor: cs.primary.withValues(alpha: 0.1),
                  highlightColor: cs.primary.withValues(alpha: 0.1),
                  child: Container(
                    width: 60,
                    height: 48,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.arrow_back,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: TabBar(
                    controller: _tabCtrl,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerColor: Colors.transparent,
                    labelStyle: const TextStyle(fontSize: 12),
                    tabs: [
                      Tab(text: Strings.t('tabGeneral')),
                      Tab(text: Strings.t('tabTheme')),
                      Tab(text: Strings.t('tabUi')),
                      Tab(text: Strings.t('tabScripts')),
                      Tab(text: Strings.t('tabAbout')),
                    ],
                  ),
                ),
              ],
            ),
            Divider(height: 1, color: cs.outlineVariant),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildGeneralTab(),
                  _buildThemeTab(),
                  _buildUiTab(),
                  _buildScriptsTab(),
                  _buildAboutTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _refresh(VoidCallback fn) => setState(fn);

  Widget _sectionHeader(String text) {
    final cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: cs.onSurface,
      ),
    );
  }

  Widget _sectionCard({required Widget child}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        // 亮色下与页面背景区分度差，去填充只留描边（与脚本项一致）；
        // 暗色下保留填充（与背景层次分明）。
        color: cs.brightness == Brightness.dark
            ? cs.surfaceContainerLow
            : Colors.transparent,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }

  Widget _windowButton(
    IconData icon,
    ColorScheme cs,
    VoidCallback onTap, {
    bool isClose = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 30,
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 12,
          color: isClose ? Colors.red.shade300 : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
