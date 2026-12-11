import 'package:flutter/material.dart';

import '../models/settings_models.dart';
import '../providers/library_types.dart';
import 'app_data_service.dart';
import 'translations.dart';

export '../models/settings_models.dart';

class SettingsService {
  static const _sortFieldKey = 'sort_field';
  static const _sortOrderKey = 'sort_order';
  static const _layoutPrefix = 'layout_';
  static const _windowPrefix = 'window_';
  static const _themeKey = 'theme_mode';
  static const _accentColorKey = 'accent_color';
  static const _gridPrefix = 'grid_';
  static const _bgPrefix = 'bg_';
  static const _localeKey = 'app_locale';
  static const _pythonPathKey = 'python_path';

  static Future<(SortField, SortOrder)> loadSortPreferences() async {
    final fieldStr = await AppDataService.getString(_sortFieldKey);
    final orderStr = await AppDataService.getString(_sortOrderKey);
    return (
      SortField.values.firstWhere(
        (e) => e.name == fieldStr,
        orElse: () => SortField.name,
      ),
      SortOrder.values.firstWhere(
        (e) => e.name == orderStr,
        orElse: () => SortOrder.ascending,
      ),
    );
  }

  static Future<void> saveSortPreferences(SortField field, SortOrder order) {
    return AppDataService.setStrings({
      _sortFieldKey: field.name,
      _sortOrderKey: order.name,
    });
  }

  // --- Layout ---

  static Future<LayoutState> loadLayout() async {
    final data = await AppDataService.loadSettings();
    return LayoutState.fromMap({
      'leftPanelWidth': data['${_layoutPrefix}leftPanelWidth'] as double?,
      'rightPanelWidth': data['${_layoutPrefix}rightPanelWidth'] as double?,
      'filePanelHeight': data['${_layoutPrefix}filePanelHeight'] as double?,
    });
  }

  static Future<void> saveLayout(LayoutState state) {
    final values = state.toMap();
    return AppDataService.updateSettings((data) {
      for (final entry in values.entries) {
        data['$_layoutPrefix${entry.key}'] = entry.value;
      }
    });
  }

  // --- Window state ---

  static Future<WindowState> loadWindowState() async {
    final data = await AppDataService.loadSettings();
    return WindowState(
      dx: (data['${_windowPrefix}dx'] as num?)?.toDouble() ?? 10,
      dy: (data['${_windowPrefix}dy'] as num?)?.toDouble() ?? 10,
      width: (data['${_windowPrefix}width'] as num?)?.toDouble() ?? 1280,
      height: (data['${_windowPrefix}height'] as num?)?.toDouble() ?? 720,
      isMaximized: data['${_windowPrefix}maximized'] == true,
    );
  }

  static Future<void> saveWindowState(WindowState state) {
    final values = state.toMap();
    return AppDataService.updateSettings((data) {
      for (final entry in values.entries) {
        data['$_windowPrefix${entry.key}'] = entry.value;
      }
    });
  }

  // --- Theme ---

  static Future<ThemeMode> loadThemeMode() async {
    final val = await AppDataService.getString(_themeKey);
    return ThemeMode.values.firstWhere(
      (e) => e.name == val,
      orElse: () => ThemeMode.system,
    );
  }

  static Future<void> saveThemeMode(ThemeMode mode) async {
    await AppDataService.setString(_themeKey, mode.name);
  }

  // --- Accent color ---
  // 空字符串表示"默认"（不覆盖，亮色=deepPurple，暗色=VS Code 蓝）。

  static Future<Color?> loadAccentColor() async {
    final val = await AppDataService.getString(_accentColorKey);
    if (val == null || val.isEmpty) return null;
    final intVal = int.tryParse(val);
    return intVal == null ? null : Color(intVal);
  }

  static Future<void> saveAccentColor(Color? color) async {
    await AppDataService.setString(
      _accentColorKey,
      color?.toARGB32().toString() ?? '',
    );
  }

  // --- Grid/UI settings ---

  static Future<GridSettings> loadGridSettings() async {
    final data = await AppDataService.loadSettings();
    return GridSettings.fromMap({
      'minCardWidth': data['${_gridPrefix}minCardWidth'],
      'maxCardWidth': data['${_gridPrefix}maxCardWidth'],
      'aspectRatio': data['${_gridPrefix}aspectRatio'],
      'itemsPerRow': data['${_gridPrefix}itemsPerRow'],
      'minItemsPerRow': data['${_gridPrefix}minItemsPerRow'],
      'maxItemsPerRow': data['${_gridPrefix}maxItemsPerRow'],
      'compactLevel': data['${_gridPrefix}compactLevel'],
      'cardGifMode': data['${_gridPrefix}cardGifMode'],
      'fileGifMode': data['${_gridPrefix}fileGifMode'],
      'displayMode': data['${_gridPrefix}displayMode'],
      'r18UnlockMode': data['${_gridPrefix}r18UnlockMode'],
      'badges': data['${_gridPrefix}badges'],
      'showBottomFilePanel': data['${_gridPrefix}showBottomFilePanel'],
      'keepDetailTabOnSelection':
          data['${_gridPrefix}keepDetailTabOnSelection'],
      'dragSelectQuickSwitch': data['${_gridPrefix}dragSelectQuickSwitch'],
      'dragSelectTree': data['${_gridPrefix}dragSelectTree'],
    });
  }

  static Future<void> saveGridSettings(GridSettings settings) {
    final values = settings.toMap();
    return AppDataService.updateSettings((data) {
      for (final entry in values.entries) {
        data['$_gridPrefix${entry.key}'] = entry.value;
      }
    });
  }

  // --- Locale ---

  static Future<AppLocale> loadLocale() async {
    final val = await AppDataService.getString(_localeKey);
    return AppLocale.values.firstWhere(
      (e) => e.name == val,
      orElse: () => AppLocale.system,
    );
  }

  static Future<void> saveLocale(AppLocale locale) async {
    await AppDataService.setString(_localeKey, locale.name);
  }

  // --- Python path ---

  static Future<String> loadPythonPath() async {
    return (await AppDataService.getString(_pythonPathKey)) ?? '';
  }

  static Future<void> savePythonPath(String path) async {
    await AppDataService.setString(_pythonPathKey, path);
  }

  // --- Search scope ---

  static const _searchScopePrefix = 'searchscope_';

  static Future<SearchScope> loadSearchScope() async {
    final data = await AppDataService.loadSettings();
    // 未保存过任何搜索范围配置（首次使用）→ 回退默认值；
    // 保存过（包括全部关闭）则如实恢复。
    if (!SearchScope.allFields.any(
      (f) => data.containsKey('$_searchScopePrefix$f'),
    )) {
      return SearchScope.defaults();
    }
    final map = <String, dynamic>{};
    for (final f in SearchScope.allFields) {
      map[f] = data['$_searchScopePrefix$f'];
    }
    return SearchScope.fromMap(map);
  }

  static Future<void> saveSearchScope(SearchScope scope) {
    final enabled = {
      for (final f in SearchScope.allFields) f: scope.isEnabled(f),
    };
    return AppDataService.updateSettings((data) {
      for (final entry in enabled.entries) {
        data['$_searchScopePrefix${entry.key}'] = entry.value;
      }
    });
  }

  // --- Class source ---

  static const _classSourceKey = 'class_source';

  static Future<ClassSource> loadClassSource() async {
    final val = await AppDataService.getString(_classSourceKey);
    return ClassSource.values.firstWhere(
      (e) => e.name == val,
      orElse: () => ClassSource.class_,
    );
  }

  static Future<void> saveClassSource(ClassSource source) async {
    await AppDataService.setString(_classSourceKey, source.name);
  }

  // --- Grid content filter (分级/类型白名单筛选) ---

  static const _filterTypesKey = 'filter_types';
  static const _filterRatingsKey = 'filter_ratings';
  static const _filterSourcesKey = 'filter_sources';
  static const _filterStarsKey = 'filter_stars';
  static ItemFilter _cachedFilter = ItemFilter.all();

  static ItemFilter loadItemFilterSync() => _cachedFilter;

  /// 加载持久化的筛选。从未保存过时返回默认全选（显示全部内容）。
  /// 两个 key 分别解析为类型/分级白名单（逗号分隔，可为空 = 该维度全隐藏）。
  static Future<ItemFilter> loadItemFilter() async {
    // 一次读取拿全部键：getString 每次都会把 settings.json 读一遍。
    final data = await AppDataService.loadSettings();
    final all = ItemFilter.all();
    String? raw(String key) => data[key] as String?;
    _cachedFilter = ItemFilter(
      types: raw(_filterTypesKey) == null
          ? all.types
          : ItemFilter.decode(raw(_filterTypesKey)),
      ratings: raw(_filterRatingsKey) == null
          ? all.ratings
          : ItemFilter.decode(raw(_filterRatingsKey)),
      // 旧配置没有这两个键 → 视为全选（与新增维度默认全选一致）
      sources: raw(_filterSourcesKey) == null
          ? all.sources
          : ItemFilter.decode(raw(_filterSourcesKey)),
      stars: raw(_filterStarsKey) == null
          ? all.stars
          : ItemFilter.decode(raw(_filterStarsKey)),
    );
    return _cachedFilter;
  }

  static Future<void> saveItemFilter(ItemFilter filter) async {
    _cachedFilter = filter;
    // 一次读改写把四个维度一起落盘：setString 是「读整个 settings.json →
    // 整文件重写」，逐维度调用会让每点一次筛选 chip 触发 4 次整文件重写。
    await AppDataService.setStrings({
      _filterTypesKey: filter.encode(filter.types),
      _filterRatingsKey: filter.encode(filter.ratings),
      _filterSourcesKey: filter.encode(filter.sources),
      _filterStarsKey: filter.encode(filter.stars),
    });
  }

  // --- Playlist single-file folder collapse (单文件文件夹折叠) ---

  static const _collapseSingleKey = 'playlist_collapse_single_file';
  static bool _cachedCollapseSingle = true;

  static bool loadCollapseSingleFileFoldersSync() => _cachedCollapseSingle;

  /// 默认开启：播放列表树中只含一个文件的文件夹折叠为「文件夹/文件」条目。
  static Future<bool> loadCollapseSingleFileFolders() async {
    final val = await AppDataService.getString(_collapseSingleKey);
    _cachedCollapseSingle = val == null || val == 'true';
    return _cachedCollapseSingle;
  }

  static Future<void> saveCollapseSingleFileFolders(bool v) async {
    _cachedCollapseSingle = v;
    await AppDataService.setString(_collapseSingleKey, v.toString());
  }

  // --- Player settings ---

  static const _playerShowMsKey = 'player_show_milliseconds';
  static bool _cachedShowMilliseconds = false;
  static bool loadPlayerShowMillisecondsSync() => _cachedShowMilliseconds;

  static Future<bool> loadPlayerShowMilliseconds() async {
    _cachedShowMilliseconds =
        (await AppDataService.getString(_playerShowMsKey)) == 'true';
    return _cachedShowMilliseconds;
  }

  static Future<void> savePlayerShowMilliseconds(bool v) async {
    _cachedShowMilliseconds = v;
    await AppDataService.setString(_playerShowMsKey, v.toString());
  }

  // --- Player external audio (同名外置音频文件用作音轨) ---

  static const _playerUseExternalAudioKey = 'player_use_external_audio';
  static bool _cachedUseExternalAudio = true;

  static bool loadPlayerUseExternalAudioSync() => _cachedUseExternalAudio;

  /// 默认开启：同名外置音频文件作为视频音轨。
  static Future<bool> loadPlayerUseExternalAudio() async {
    final val = await AppDataService.getString(_playerUseExternalAudioKey);
    _cachedUseExternalAudio = val == null || val == 'true';
    return _cachedUseExternalAudio;
  }

  static Future<void> savePlayerUseExternalAudio(bool v) async {
    _cachedUseExternalAudio = v;
    await AppDataService.setString(_playerUseExternalAudioKey, v.toString());
  }

  // --- Player playlist panel ---

  static const _playerShowPlaylistKey = 'player_show_playlist';
  static const _playerPlaylistWidthKey = 'player_playlist_width';
  static bool _cachedShowPlaylist = true;
  static bool loadPlayerShowPlaylistSync() => _cachedShowPlaylist;

  static Future<bool> loadPlayerShowPlaylist() async {
    // 默认显示播放列表
    final val = await AppDataService.getString(_playerShowPlaylistKey);
    _cachedShowPlaylist = val == null || val == 'true';
    return _cachedShowPlaylist;
  }

  static Future<void> savePlayerShowPlaylist(bool v) async {
    _cachedShowPlaylist = v;
    await AppDataService.setString(_playerShowPlaylistKey, v.toString());
  }

  static double _cachedPlaylistWidth = 340.0;

  static double loadPlayerPlaylistWidthSync() => _cachedPlaylistWidth;

  static Future<double> loadPlayerPlaylistWidth() async {
    final val = await AppDataService.getString(_playerPlaylistWidthKey);
    final w = double.tryParse(val ?? '');
    _cachedPlaylistWidth = w != null ? w.clamp(220.0, 640.0) : 340.0;
    return _cachedPlaylistWidth;
  }

  static Future<void> savePlayerPlaylistWidth(double w) async {
    _cachedPlaylistWidth = w;
    await AppDataService.setString(_playerPlaylistWidthKey, w.toString());
  }

  // --- Player hardware/software decode ---

  static const _playerHwdecKey = 'player_hwdec';

  /// 默认启用硬件解码。
  static Future<bool> loadPlayerHardwareDecode() async {
    final val = await AppDataService.getString(_playerHwdecKey);
    return val == null || val == 'true';
  }

  static Future<void> savePlayerHardwareDecode(bool v) async {
    await AppDataService.setString(_playerHwdecKey, v.toString());
  }

  // --- Player volume ---

  static const _playerVolumeKey = 'player_volume';
  static const _playerMutedKey = 'player_muted';

  /// 默认音量为 100。
  static Future<double> loadPlayerVolume() async {
    final val = await AppDataService.getString(_playerVolumeKey);
    final v = double.tryParse(val ?? '');
    return v != null ? v.clamp(0, 100) : 100;
  }

  static Future<void> savePlayerVolume(double v) async {
    await AppDataService.setString(_playerVolumeKey, v.toString());
  }

  static Future<bool> loadPlayerMuted() async {
    return (await AppDataService.getString(_playerMutedKey)) == 'true';
  }

  static Future<void> savePlayerMuted(bool v) async {
    await AppDataService.setString(_playerMutedKey, v.toString());
  }

  // --- Audio player settings ---

  // 复用视频播放器的音量与静音持久化（音频与视频共用同一套音量偏好）。
  static Future<double> loadAudioVolume() => loadPlayerVolume();
  static Future<void> saveAudioVolume(double v) => savePlayerVolume(v);
  static Future<bool> loadAudioMuted() => loadPlayerMuted();
  static Future<void> saveAudioMuted(bool v) => savePlayerMuted(v);

  // 播放列表面板显隐与宽度（默认显示）。
  static const _audioShowPlaylistKey = 'audio_show_playlist';
  static const _audioPlaylistWidthKey = 'audio_playlist_width';
  static bool _cachedAudioShowPlaylist = true;
  static double _cachedAudioPlaylistWidth = 340.0;

  static bool loadAudioShowPlaylistSync() => _cachedAudioShowPlaylist;
  static double loadAudioPlaylistWidthSync() => _cachedAudioPlaylistWidth;

  static Future<bool> loadAudioShowPlaylist() async {
    final val = await AppDataService.getString(_audioShowPlaylistKey);
    _cachedAudioShowPlaylist = val == null || val == 'true';
    return _cachedAudioShowPlaylist;
  }

  static Future<void> saveAudioShowPlaylist(bool v) async {
    _cachedAudioShowPlaylist = v;
    await AppDataService.setString(_audioShowPlaylistKey, v.toString());
  }

  static Future<double> loadAudioPlaylistWidth() async {
    final val = await AppDataService.getString(_audioPlaylistWidthKey);
    final w = double.tryParse(val ?? '');
    _cachedAudioPlaylistWidth = w != null ? w.clamp(220.0, 640.0) : 340.0;
    return _cachedAudioPlaylistWidth;
  }

  static Future<void> saveAudioPlaylistWidth(double w) async {
    _cachedAudioPlaylistWidth = w;
    await AppDataService.setString(_audioPlaylistWidthKey, w.toString());
  }

  // --- Player / Audio playlist sort (音频与视频各自独立持久化) ---

  static const _videoSortFieldKey = 'video_playlist_sort_field';
  static const _videoSortOrderKey = 'video_playlist_sort_order';
  static const _audioSortFieldKey = 'audio_playlist_sort_field';
  static const _audioSortOrderKey = 'audio_playlist_sort_order';

  static SortField _cachedVideoSortField = SortField.name;
  static SortOrder _cachedVideoSortOrder = SortOrder.ascending;
  static SortField _cachedAudioSortField = SortField.name;
  static SortOrder _cachedAudioSortOrder = SortOrder.ascending;

  /// 同步读取缓存（页面 initState 使用，需先由 loadVideoSort 预热）。
  static SortField loadVideoSortFieldSync() => _cachedVideoSortField;
  static SortOrder loadVideoSortOrderSync() => _cachedVideoSortOrder;
  static SortField loadAudioSortFieldSync() => _cachedAudioSortField;
  static SortOrder loadAudioSortOrderSync() => _cachedAudioSortOrder;

  /// 异步预热视频播放列表排序偏好并填充同步缓存。
  static Future<void> loadVideoSort() async {
    final f = await AppDataService.getString(_videoSortFieldKey);
    final o = await AppDataService.getString(_videoSortOrderKey);
    _cachedVideoSortField = SortField.values.firstWhere(
      (e) => e.name == f,
      orElse: () => SortField.name,
    );
    _cachedVideoSortOrder = SortOrder.values.firstWhere(
      (e) => e.name == o,
      orElse: () => SortOrder.ascending,
    );
  }

  /// 持久化视频播放列表排序偏好（同时更新同步缓存）。
  static Future<void> saveVideoSort(SortField field, SortOrder order) {
    _cachedVideoSortField = field;
    _cachedVideoSortOrder = order;
    return AppDataService.setStrings({
      _videoSortFieldKey: field.name,
      _videoSortOrderKey: order.name,
    });
  }

  /// 异步预热音频播放列表排序偏好并填充同步缓存。
  static Future<void> loadAudioSort() async {
    final f = await AppDataService.getString(_audioSortFieldKey);
    final o = await AppDataService.getString(_audioSortOrderKey);
    _cachedAudioSortField = SortField.values.firstWhere(
      (e) => e.name == f,
      orElse: () => SortField.name,
    );
    _cachedAudioSortOrder = SortOrder.values.firstWhere(
      (e) => e.name == o,
      orElse: () => SortOrder.ascending,
    );
  }

  /// 持久化音频播放列表排序偏好（同时更新同步缓存）。
  static Future<void> saveAudioSort(SortField field, SortOrder order) {
    _cachedAudioSortField = field;
    _cachedAudioSortOrder = order;
    return AppDataService.setStrings({
      _audioSortFieldKey: field.name,
      _audioSortOrderKey: order.name,
    });
  }

  // 播放模式：0=顺序(off) 1=列表循环(all) 2=单曲循环(one) 3=随机(shuffle)。
  static const _audioRepeatKey = 'audio_repeat_mode';
  static const int _defaultAudioRepeat = 1; // 默认列表循环

  static Future<int> loadAudioRepeatMode() async {
    final val = await AppDataService.getString(_audioRepeatKey);
    final v = int.tryParse(val ?? '');
    return v != null ? v.clamp(0, 3) : _defaultAudioRepeat;
  }

  static Future<void> saveAudioRepeatMode(int v) async {
    await AppDataService.setString(_audioRepeatKey, v.toString());
  }

  // 播放倍速（0.5~2.0）。
  static const _audioSpeedKey = 'audio_speed';
  static const double _defaultAudioSpeed = 1.0;

  static Future<double> loadAudioSpeed() async {
    final val = await AppDataService.getString(_audioSpeedKey);
    final v = double.tryParse(val ?? '');
    return v != null ? v.clamp(0.5, 2.0) : _defaultAudioSpeed;
  }

  static Future<void> saveAudioSpeed(double v) async {
    await AppDataService.setString(_audioSpeedKey, v.toString());
  }

  // 是否显示歌词面板（默认显示）。
  static const _audioShowLyricsKey = 'audio_show_lyrics';
  static bool _cachedAudioShowLyrics = true;

  static bool loadAudioShowLyricsSync() => _cachedAudioShowLyrics;

  static Future<bool> loadAudioShowLyrics() async {
    final val = await AppDataService.getString(_audioShowLyricsKey);
    _cachedAudioShowLyrics = val == null || val == 'true';
    return _cachedAudioShowLyrics;
  }

  static Future<void> saveAudioShowLyrics(bool v) async {
    _cachedAudioShowLyrics = v;
    await AppDataService.setString(_audioShowLyricsKey, v.toString());
  }

  // --- Comic reader settings ---

  static const _readerLayoutKey = 'reader_layout_mode';
  static const _readerDirectionKey = 'reader_direction';
  static const _readerFitKey = 'reader_fit_mode';
  static const _readerShowThumbsKey = 'reader_show_thumbnails';
  static const _readerShowPageNumKey = 'reader_show_page_number';
  static const _readerThumbWidthKey = 'reader_thumbnail_width';

  static ComicLayoutMode _cachedReaderLayout = ComicLayoutMode.single;
  static ComicReadDirection _cachedReaderDirection = ComicReadDirection.rtl;
  static ComicFitMode _cachedReaderFit = ComicFitMode.height;
  static bool _cachedReaderShowThumbs = true;
  static bool _cachedReaderShowPageNum = true;
  static double _cachedReaderThumbWidth = 200.0;

  static ComicLayoutMode loadReaderLayoutModeSync() => _cachedReaderLayout;
  static ComicReadDirection loadReaderDirectionSync() => _cachedReaderDirection;
  static ComicFitMode loadReaderFitModeSync() => _cachedReaderFit;
  static bool loadReaderShowThumbnailsSync() => _cachedReaderShowThumbs;
  static bool loadReaderShowPageNumberSync() => _cachedReaderShowPageNum;
  static double loadReaderThumbnailWidthSync() => _cachedReaderThumbWidth;

  static Future<ComicLayoutMode> loadReaderLayoutMode() async {
    final val = await AppDataService.getString(_readerLayoutKey);
    _cachedReaderLayout = ComicLayoutMode.values.firstWhere(
      (e) => e.name == val,
      orElse: () => ComicLayoutMode.single,
    );
    return _cachedReaderLayout;
  }

  static Future<void> saveReaderLayoutMode(ComicLayoutMode m) async {
    _cachedReaderLayout = m;
    await AppDataService.setString(_readerLayoutKey, m.name);
  }

  static Future<ComicReadDirection> loadReaderDirection() async {
    final val = await AppDataService.getString(_readerDirectionKey);
    _cachedReaderDirection = ComicReadDirection.values.firstWhere(
      (e) => e.name == val,
      orElse: () => ComicReadDirection.rtl,
    );
    return _cachedReaderDirection;
  }

  static Future<void> saveReaderDirection(ComicReadDirection d) async {
    _cachedReaderDirection = d;
    await AppDataService.setString(_readerDirectionKey, d.name);
  }

  static Future<ComicFitMode> loadReaderFitMode() async {
    final val = await AppDataService.getString(_readerFitKey);
    _cachedReaderFit = ComicFitMode.values.firstWhere(
      (e) => e.name == val,
      orElse: () => ComicFitMode.height,
    );
    return _cachedReaderFit;
  }

  static Future<void> saveReaderFitMode(ComicFitMode f) async {
    _cachedReaderFit = f;
    await AppDataService.setString(_readerFitKey, f.name);
  }

  static Future<bool> loadReaderShowThumbnails() async {
    final val = await AppDataService.getString(_readerShowThumbsKey);
    _cachedReaderShowThumbs = val == null || val == 'true';
    return _cachedReaderShowThumbs;
  }

  static Future<void> saveReaderShowThumbnails(bool v) async {
    _cachedReaderShowThumbs = v;
    await AppDataService.setString(_readerShowThumbsKey, v.toString());
  }

  static Future<bool> loadReaderShowPageNumber() async {
    final val = await AppDataService.getString(_readerShowPageNumKey);
    _cachedReaderShowPageNum = val == null || val == 'true';
    return _cachedReaderShowPageNum;
  }

  static Future<void> saveReaderShowPageNumber(bool v) async {
    _cachedReaderShowPageNum = v;
    await AppDataService.setString(_readerShowPageNumKey, v.toString());
  }

  static Future<double> loadReaderThumbnailWidth() async {
    final val = await AppDataService.getString(_readerThumbWidthKey);
    final w = double.tryParse(val ?? '');
    _cachedReaderThumbWidth = w != null ? w.clamp(140.0, 460.0) : 200.0;
    return _cachedReaderThumbWidth;
  }

  static Future<void> saveReaderThumbnailWidth(double w) async {
    _cachedReaderThumbWidth = w;
    await AppDataService.setString(_readerThumbWidthKey, w.toString());
  }

  // --- Ebook reader settings ---

  static const _ebookReadModeKey = 'ebook_read_mode';
  static const _ebookFontSizeKey = 'ebook_font_size';
  static const _ebookLineHeightKey = 'ebook_line_height';
  static const _ebookFontFamilyKey = 'ebook_font_family';
  static const _ebookThemeKey = 'ebook_theme';
  static const _ebookPageMarginKey = 'ebook_page_margin';
  static const _ebookJustifyKey = 'ebook_justify';
  static const _ebookShowTocKey = 'ebook_show_toc';
  static const _ebookTocWidthKey = 'ebook_toc_width';

  static EbookReadMode _cachedEbookReadMode = EbookReadMode.paginated;
  static double _cachedEbookFontSize = 16.0;
  static double _cachedEbookLineHeight = 1.7;
  static String _cachedEbookFontFamily = 'system';
  static EbookTheme _cachedEbookTheme = EbookTheme.light;
  static double _cachedEbookPageMargin = 28.0;
  static bool _cachedEbookJustify = true;
  static bool _cachedEbookShowToc = true;
  static double _cachedEbookTocWidth = 220.0;

  static EbookReadMode loadEbookReadModeSync() => _cachedEbookReadMode;
  static double loadEbookFontSizeSync() => _cachedEbookFontSize;
  static double loadEbookLineHeightSync() => _cachedEbookLineHeight;
  static String loadEbookFontFamilySync() => _cachedEbookFontFamily;
  static EbookTheme loadEbookThemeSync() => _cachedEbookTheme;
  static double loadEbookPageMarginSync() => _cachedEbookPageMargin;
  static bool loadEbookJustifySync() => _cachedEbookJustify;
  static bool loadEbookShowTocSync() => _cachedEbookShowToc;
  static double loadEbookTocWidthSync() => _cachedEbookTocWidth;

  static Future<EbookReadMode> loadEbookReadMode() async {
    final val = await AppDataService.getString(_ebookReadModeKey);
    _cachedEbookReadMode = EbookReadMode.values.firstWhere(
      (e) => e.name == val,
      orElse: () => EbookReadMode.paginated,
    );
    return _cachedEbookReadMode;
  }

  static Future<void> saveEbookReadMode(EbookReadMode m) async {
    _cachedEbookReadMode = m;
    await AppDataService.setString(_ebookReadModeKey, m.name);
  }

  static Future<double> loadEbookFontSize() async {
    final val = await AppDataService.getString(_ebookFontSizeKey);
    final v = double.tryParse(val ?? '');
    _cachedEbookFontSize = v != null ? v.clamp(10.0, 40.0) : 16.0;
    return _cachedEbookFontSize;
  }

  static Future<void> saveEbookFontSize(double v) async {
    _cachedEbookFontSize = v.clamp(10.0, 40.0);
    await AppDataService.setString(_ebookFontSizeKey, v.toString());
  }

  static Future<double> loadEbookLineHeight() async {
    final val = await AppDataService.getString(_ebookLineHeightKey);
    final v = double.tryParse(val ?? '');
    _cachedEbookLineHeight = v != null ? v.clamp(1.0, 3.0) : 1.7;
    return _cachedEbookLineHeight;
  }

  static Future<void> saveEbookLineHeight(double v) async {
    _cachedEbookLineHeight = v.clamp(1.0, 3.0);
    await AppDataService.setString(_ebookLineHeightKey, v.toString());
  }

  static Future<String> loadEbookFontFamily() async {
    final val = await AppDataService.getString(_ebookFontFamilyKey);
    _cachedEbookFontFamily = val ?? 'system';
    return _cachedEbookFontFamily;
  }

  static Future<void> saveEbookFontFamily(String v) async {
    _cachedEbookFontFamily = v;
    await AppDataService.setString(_ebookFontFamilyKey, v);
  }

  static Future<EbookTheme> loadEbookTheme() async {
    final val = await AppDataService.getString(_ebookThemeKey);
    _cachedEbookTheme = EbookTheme.values.firstWhere(
      (e) => e.name == val,
      orElse: () => EbookTheme.light,
    );
    return _cachedEbookTheme;
  }

  static Future<void> saveEbookTheme(EbookTheme t) async {
    _cachedEbookTheme = t;
    await AppDataService.setString(_ebookThemeKey, t.name);
  }

  static Future<double> loadEbookPageMargin() async {
    final val = await AppDataService.getString(_ebookPageMarginKey);
    final v = double.tryParse(val ?? '');
    _cachedEbookPageMargin = v != null ? v.clamp(0.0, 80.0) : 28.0;
    return _cachedEbookPageMargin;
  }

  static Future<void> saveEbookPageMargin(double v) async {
    _cachedEbookPageMargin = v.clamp(0.0, 80.0);
    await AppDataService.setString(_ebookPageMarginKey, v.toString());
  }

  static Future<bool> loadEbookJustify() async {
    final val = await AppDataService.getString(_ebookJustifyKey);
    _cachedEbookJustify = val != 'false';
    return _cachedEbookJustify;
  }

  static Future<void> saveEbookJustify(bool v) async {
    _cachedEbookJustify = v;
    await AppDataService.setString(_ebookJustifyKey, v.toString());
  }

  static Future<bool> loadEbookShowToc() async {
    final val = await AppDataService.getString(_ebookShowTocKey);
    _cachedEbookShowToc = val != 'false';
    return _cachedEbookShowToc;
  }

  static Future<void> saveEbookShowToc(bool v) async {
    _cachedEbookShowToc = v;
    await AppDataService.setString(_ebookShowTocKey, v.toString());
  }

  static Future<double> loadEbookTocWidth() async {
    final val = await AppDataService.getString(_ebookTocWidthKey);
    final v = double.tryParse(val ?? '');
    _cachedEbookTocWidth = v != null ? v.clamp(160.0, 420.0) : 220.0;
    return _cachedEbookTocWidth;
  }

  static Future<void> saveEbookTocWidth(double w) async {
    _cachedEbookTocWidth = w.clamp(160.0, 420.0);
    await AppDataService.setString(_ebookTocWidthKey, w.toString());
  }

  // --- Grouping ---

  static Future<bool> loadGroupingEnabled() async {
    return (await AppDataService.getString('grouping_enabled')) == 'true';
  }

  static Future<void> saveGroupingEnabled(bool v) async {
    await AppDataService.setString('grouping_enabled', v.toString());
  }

  // --- Date group merging ---

  /// 稀疏日期是否合并为日期范围；默认开启。
  static Future<bool> loadMergeDateGroups() async {
    return (await AppDataService.getString('merge_date_groups')) != 'false';
  }

  static Future<void> saveMergeDateGroups(bool v) async {
    await AppDataService.setString('merge_date_groups', v.toString());
  }

  // --- Show system files (info/preview) ---

  static Future<bool> loadShowSystemFiles() async {
    return (await AppDataService.getString('show_system_files')) == 'true';
  }

  static Future<void> saveShowSystemFiles(bool v) async {
    await AppDataService.setString('show_system_files', v.toString());
  }

  // --- Snapshot: record nested directory listings ---

  /// 创建快照时是否递归记录子目录内容（默认开启）。
  /// 关闭后退回"只记项目顶层文件"的旧行为，快照体积与创建耗时更小，
  /// 但快照模式下无法逐层下钻浏览。
  static Future<bool> loadSnapshotNestedFiles() async {
    final v = await AppDataService.getString('snapshot_nested_files');
    return v == null || v == 'true';
  }

  static Future<void> saveSnapshotNestedFiles(bool v) async {
    await AppDataService.setString('snapshot_nested_files', v.toString());
  }

  // --- Background settings ---

  static Future<BackgroundSettings> loadBackgroundSettings() async {
    final data = await AppDataService.loadSettings();
    return BackgroundSettings(
      path: data['${_bgPrefix}path'] as String?,
      leftOpacity: (data['${_bgPrefix}leftOpacity'] as num?)?.toDouble() ?? 1.0,
      middleOpacity:
          (data['${_bgPrefix}middleOpacity'] as num?)?.toDouble() ?? 1.0,
      rightOpacity:
          (data['${_bgPrefix}rightOpacity'] as num?)?.toDouble() ?? 1.0,
    );
  }

  static Future<void> saveBackgroundSettings(BackgroundSettings settings) {
    return AppDataService.updateSettings((data) {
      if (settings.path != null) {
        data['${_bgPrefix}path'] = settings.path;
      } else {
        data.remove('${_bgPrefix}path');
      }
      data['${_bgPrefix}leftOpacity'] = settings.leftOpacity;
      data['${_bgPrefix}middleOpacity'] = settings.middleOpacity;
      data['${_bgPrefix}rightOpacity'] = settings.rightOpacity;
    });
  }
}
