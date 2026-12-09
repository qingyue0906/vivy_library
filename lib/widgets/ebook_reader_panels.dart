part of 'ebook_reader_page.dart';

extension _EbookReaderPanels on _EbookReaderPageState {
  // ===== 目录 / 书切换 / 搜索 面板 =====

  Widget _buildTocPanel(ColorScheme cs) {
    final book = _book;
    return Container(
      width: _tocWidth,
      color: cs.surfaceContainerHigh,
      child: Column(
        children: [
          // 书籍文件夹树（始终显示，与视频/漫画阅读器对称；不依赖当前书是否载入完成）
          _panelHeader(
            cs,
            Icons.folder_open,
            Strings.t('bookList'),
            '${widget.playlist.entries.length}',
          ),
          Expanded(flex: 1, child: _bookTree(cs)),
          Divider(height: 1, color: cs.outlineVariant),
          // 当前书的目录(TOC)
          _panelHeader(
            cs,
            Icons.menu_book,
            Strings.t('toc'),
            book == null ? '' : '${book.chapters.length}',
          ),
          if (book != null && book.format != 'pdf')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: TextField(
                onChanged: _runSearch,
                decoration: InputDecoration(
                  hintText: Strings.t('searchHint'),
                  prefixIcon: const Icon(Icons.search, size: 16),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                ),
              ),
            ),
          Divider(height: 1, color: cs.outlineVariant),
          Expanded(
            flex: 2,
            child: book == null
                ? const SizedBox.shrink()
                : (book.format == 'pdf' || _query.isEmpty)
                ? _chapterList(cs)
                : _resultList(cs),
          ),
        ],
      ),
    );
  }

  /// 右侧面板的区块标题（图标 + 文案 + 计数）。
  Widget _panelHeader(
    ColorScheme cs,
    IconData icon,
    String title,
    String count,
  ) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Icon(icon, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(title, style: TextStyle(fontSize: 13, color: cs.onSurface)),
          const Spacer(),
          Text(
            count,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 渲染项目内书籍的文件夹树（多书时）。点击文件叶切换到该书。
  Widget _bookTree(ColorScheme cs) {
    final tree = widget.playlist.tree;
    if (tree.isEmpty) return const SizedBox.shrink();
    return Scrollbar(
      controller: _treeScrollController,
      thumbVisibility: true,
      child: SmoothScroll(
        controller: _treeScrollController,
        builder: (context, controller, physics) => ListView(
          controller: controller,
          physics: physics,
          padding: const EdgeInsets.symmetric(vertical: 4),
          children: [for (final r in tree) _treeNode(r, cs, 0, isRoot: true)],
        ),
      ),
    );
  }

  /// 递归渲染文件夹树节点（含展开/收起）。
  /// 开启「单文件文件夹折叠」时，单文件节点（及向上整条单子项链）渲染为
  /// 单条折叠文件叶，显示名拼接「文件夹/书文件」，点击仍切换到链末端那本书。
  Widget _treeNode(
    EbookFolderNode node,
    ColorScheme cs,
    int depth, {
    bool isRoot = false,
  }) {
    final collapse = SettingsService.loadCollapseSingleFileFoldersSync();
    if (!isRoot && collapse) {
      final leaf = collapseLeafFile(
        node,
        childrenOf: (n) => n.children,
        filesOf: (n) => n.files,
      );
      if (leaf != null) {
        return _fileLeaf(
          leaf,
          cs,
          depth,
          displayName: collapsedPath(
            node,
            childrenOf: (n) => n.children,
            filesOf: (n) => n.files,
            nameOf: (n) => n.name,
            fileNameOf: (f) => f.name,
          )!,
        );
      }
    }
    final hasKids = node.children.isNotEmpty || node.files.isNotEmpty;
    final expanded = _expandedNodes.contains(node.path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: hasKids
              ? () => _refresh(() {
                  if (expanded) {
                    _expandedNodes.remove(node.path);
                  } else {
                    _expandedNodes.add(node.path);
                  }
                })
              : null,
          child: Container(
            padding: EdgeInsets.only(
              left: 8.0 + depth * 14,
              right: 8,
              top: 4,
              bottom: 4,
            ),
            child: Row(
              children: [
                if (hasKids)
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  )
                else
                  const SizedBox(width: 16),
                const SizedBox(width: 4),
                Icon(
                  expanded ? Icons.folder_open : Icons.folder,
                  size: 16,
                  color: expanded ? cs.primary : Colors.amber.shade400,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    node.name,
                    style: TextStyle(fontSize: 12, color: cs.onSurface),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (hasKids && expanded) ...[
          for (final c in node.children) _treeNode(c, cs, depth + 1),
          for (final f in node.files) _fileLeaf(f, cs, depth + 1),
        ],
      ],
    );
  }

  /// 树中的电子书文件叶（点击切换到该书；当前书高亮）。
  Widget _fileLeaf(
    EbookFileEntry f,
    ColorScheme cs,
    int depth, {
    String? displayName,
  }) {
    final idx = widget.playlist.entries.indexOf(f.path);
    final isCurrent = idx >= 0 && idx == _bookIndex;
    return InkWell(
      onTap: idx >= 0 ? () => _switchBook(idx) : null,
      child: Tooltip(
        message: displayName ?? f.name,
        waitDuration: const Duration(milliseconds: 500),
        child: Container(
          decoration: isCurrent
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: cs.primary, width: 3)),
                  color: cs.primary.withValues(alpha: 0.16),
                )
              : null,
          padding: EdgeInsets.only(
            left: 8.0 + depth * 14 + 14,
            right: 8,
            top: 6,
            bottom: 6,
          ),
          child: Row(
            children: [
              Icon(
                _formatIcon(f.path),
                size: 14,
                color: isCurrent ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  displayName != null
                      ? ellipsizePathMiddle(displayName)
                      : f.name,
                  style: TextStyle(
                    fontSize: 12,
                    color: isCurrent ? cs.primary : cs.onSurface,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _formatIcon(String path) {
    final ext = p.extension(path).toLowerCase().replaceAll('.', '');
    switch (ext) {
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'epub':
        return Icons.auto_stories;
      case 'md':
        return Icons.article;
      default:
        return Icons.description;
    }
  }

  Widget _chapterList(ColorScheme cs) {
    final book = _book!;
    return Scrollbar(
      controller: _tocScrollController,
      thumbVisibility: true,
      child: SmoothScroll(
        controller: _tocScrollController,
        builder: (context, controller, physics) => ListView.builder(
          controller: controller,
          physics: physics,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: book.chapters.length,
          itemBuilder: (context, i) {
            final isCurrent = i == _chapterIndex;
            return InkWell(
              onTap: () => _jumpToChapter(i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: isCurrent
                    ? BoxDecoration(
                        border: Border(
                          left: BorderSide(color: cs.primary, width: 3),
                        ),
                        color: cs.primary.withValues(alpha: 0.16),
                      )
                    : null,
                child: Text(
                  book.chapters[i].title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isCurrent ? cs.primary : cs.onSurface,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _resultList(ColorScheme cs) {
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            Strings.t('noSearchResults'),
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
          ),
        ),
      );
    }
    return Scrollbar(
      controller: _tocScrollController,
      thumbVisibility: true,
      child: SmoothScroll(
        controller: _tocScrollController,
        builder: (context, controller, physics) => ListView.builder(
          controller: controller,
          physics: physics,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: _results.length,
          itemBuilder: (context, i) {
            final r = _results[i];
            return InkWell(
              onTap: () => _gotoResult(r),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _book!.chapters[r.chapterIndex].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      r.snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
