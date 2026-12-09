part of 'detail_panel.dart';

extension _DetailPanelFiles on _DetailPanelBodyState {
  Widget _filesContent(BuildContext context, double c) {
    if (widget.state == null || widget.scriptService == null) {
      return const SizedBox.shrink();
    }
    final browser = _buildEmbeddedBrowser(context);
    if (_isFilesTabEmpty()) return browser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 4 * c),
        browser,
      ],
    );
  }

  Widget _buildEmbeddedBrowser(BuildContext context) {
    final it = widget.item!;
    final v = widget.onOpenVideoPlayer;
    final a = widget.onOpenAudioPlayer;
    final r = widget.onOpenComicReader;
    final e = widget.onOpenEbookReader;
    final h = widget.onOpenEdgeHtml;
    final m = widget.onOpenMarkdown;
    return FileBrowserPanel(
      key: _embeddedBrowserKey,
      item: it,
      state: widget.state!,
      scriptService: widget.scriptService!,
      backgroundOpacity: widget.backgroundOpacity,
      gifMode: widget.gifMode,
      embedded: true,
      onFilesImported: _onEmbeddedFilesImported,
      onDirectoryChanged: _onEmbeddedDirectoryChanged,
      onPlayProject: v == null ? null : () => v(it),
      onPlayVideoFile: v == null ? null : (path) => v(it, startPath: path),
      onPlayAudioProject: a == null ? null : () => a(it),
      onPlayAudioFile: a == null ? null : (path) => a(it, startPath: path),
      onReadProject: r == null ? null : () => r(it),
      onReadImageFile: r == null ? null : (path) => r(it, startPath: path),
      onReadEbookProject: e == null ? null : () => e(it),
      onReadEbookFile: e == null ? null : (path) => e(it, startPath: path),
      onBrowseHtmlProject: h == null ? null : () => h(it),
      onBrowseHtmlFile: h == null ? null : (path) => h(it, startPath: path),
      onBrowseMarkdownProject: m == null ? null : () => m(it),
      onBrowseMarkdownFile: m == null ? null : (path) => m(it, startPath: path),
    );
  }

  /// 文件标签页右下角的悬浮操作按钮组：32px 扁平圆形灰色按钮，
  /// 与中间网格区 40px 主题色带阴影的创建按钮在视觉上区分。
  /// 按钮内容：打开项目（随类型）、显示/隐藏 Info、取消全选（有选中时）。
  Widget _buildFloatingButtons(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    final it = widget.item!;
    final type = (widget.effectiveInfo ?? it.info).type.toLowerCase();
    final state = widget.state!;
    final buttons = <Widget>[];

    void add(IconData icon, String tooltip, VoidCallback onTap) {
      buttons.add(
        Tooltip(
          message: tooltip,
          child: Material(
            color: cs.surfaceContainerHighest,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 32 * c,
                height: 32 * c,
                child: Icon(icon, size: 16 * c, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
      );
      buttons.add(SizedBox(width: 10 * c));
    }

    switch (type) {
      case 'video':
      case 'anime':
        if (widget.onOpenVideoPlayer != null) {
          add(
            Icons.play_arrow,
            Strings.t('openProjectVideos'),
            () => widget.onOpenVideoPlayer!(it),
          );
        }
        break;
      case 'comic':
      case 'picture':
        if (widget.onOpenComicReader != null) {
          add(
            Icons.auto_stories,
            Strings.t('openProjectComic'),
            () => widget.onOpenComicReader!(it),
          );
        }
        break;
      case 'novel':
      case 'book':
        if (widget.onOpenEbookReader != null) {
          add(
            Icons.menu_book,
            Strings.t('openProjectEbook'),
            () => widget.onOpenEbookReader!(it),
          );
        }
        break;
      case 'voice':
      case 'music':
        if (widget.onOpenAudioPlayer != null) {
          add(
            Icons.audiotrack,
            Strings.t('openProjectAudio'),
            () => widget.onOpenAudioPlayer!(it),
          );
        }
        break;
      case 'edgehtml':
        if (widget.onOpenEdgeHtml != null) {
          add(
            Icons.html,
            Strings.t('openProjectHtml'),
            () => widget.onOpenEdgeHtml!(it),
          );
        }
        break;
      case 'markdown':
        if (widget.onOpenMarkdown != null) {
          add(
            Icons.article,
            Strings.t('openProjectMarkdown'),
            () => widget.onOpenMarkdown!(it),
          );
        }
        break;
    }

    final showSystem = state.showSystemFiles;
    add(
      showSystem ? Icons.visibility_off : Icons.visibility,
      showSystem ? Strings.t('hideInfo') : Strings.t('showInfo'),
      state.toggleSystemFiles,
    );

    if (state.selectedBrowserPaths.isNotEmpty) {
      add(
        Icons.deselect,
        Strings.t('deselectAll'),
        state.clearBrowserSelection,
      );
    }

    if (buttons.isNotEmpty && buttons.last is SizedBox) {
      buttons.removeLast();
    }
    return Row(mainAxisSize: MainAxisSize.min, children: buttons);
  }
}
