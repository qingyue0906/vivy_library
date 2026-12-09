part of 'source_manager_page.dart';

extension _SourceManagerAttachments on _SourceManagerPageState {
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
        _refresh(() => _selectedAttachment = null);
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
      onDragEntered: (_) => _refresh(() => _attachDragOver = true),
      onDragExited: (_) => _refresh(() => _attachDragOver = false),
      onDragDone: (detail) {
        _refresh(() => _attachDragOver = false);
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
    _refresh(() => _selectedAttachment = a.rel);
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
    SystemShell.revealInExplorer(abs);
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
      SystemShell.openPath(abs);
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
    SystemShell.openUrl(url);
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
