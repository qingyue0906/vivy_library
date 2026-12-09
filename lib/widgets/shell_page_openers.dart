part of 'shell_page.dart';

extension _ShellPageOpeners on _ShellPageState {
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
