part of 'comic_reader_page.dart';

extension _ComicReaderPanels on _ComicReaderPageState {
  // ===== 侧边缩略图 / 页码列表 =====

  Widget _buildThumbnailPanel(ColorScheme cs) {
    return Container(
      width: _thumbWidth,
      color: cs.surfaceContainerHigh,
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Icon(Icons.collections, size: 16, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  Strings.t('pageList'),
                  style: TextStyle(fontSize: 13, color: cs.onSurface),
                ),
                const Spacer(),
                Text(
                  '${_entries.length}',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant),
          Expanded(
            child: _entries.isEmpty
                ? Center(
                    child: Text(
                      Strings.t('pageListEmpty'),
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  )
                : Scrollbar(
                    controller: _thumbScrollController,
                    thumbVisibility: true,
                    child: SmoothScroll(
                      controller: _thumbScrollController,
                      builder: (context, controller, physics) {
                        final rows = _visibleRows();
                        return ListView.builder(
                          controller: controller,
                          physics: physics,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: rows.length,
                          itemBuilder: (context, i) {
                            final row = rows[i];
                            if (row.node != null) {
                              return _treeHeaderRow(cs, row.node!, row.depth);
                            }
                            final index = _pageIndexById[row.page!.id]!;
                            return _thumbItem(
                              cs,
                              index,
                              indent: row.depth * 14.0,
                              displayName: row.displayName,
                            );
                          },
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _thumbItem(
    ColorScheme cs,
    int index, {
    double indent = 0,
    String? displayName,
  }) {
    final page = _entries[index];
    final isCurrent = _layout == ComicLayoutMode.double
        ? _currentSpreadPages.contains(index)
        : index == _currentIndex;
    return InkWell(
      key: _thumbKey(index),
      onTap: () => _jumpTo(index),
      child: Tooltip(
        message: displayName ?? page.name,
        waitDuration: const Duration(milliseconds: 500),
        child: Container(
          padding: EdgeInsets.only(
            left: 8 + indent,
            right: 8,
            top: 5,
            bottom: 5,
          ),
          decoration: isCurrent
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: cs.primary, width: 3)),
                  color: cs.primary.withValues(alpha: 0.16),
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: isCurrent ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
              Container(
                width: 54,
                height: 72,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
                clipBehavior: Clip.antiAlias,
                child: _ArchiveOrFileImage(
                  page: page,
                  fit: BoxFit.cover,
                  cacheWidth: 120,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      displayName != null
                          ? ellipsizePathMiddle(displayName)
                          : page.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: isCurrent ? cs.primary : cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      page.isArchived
                          ? '${Strings.t('layoutDouble')[0]}· ${page.sizeText}'
                          : page.sizeText,
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
