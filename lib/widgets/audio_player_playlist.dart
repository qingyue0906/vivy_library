part of 'audio_player_page.dart';

extension _AudioPlayerPlaylist on _AudioPlayerPageState {
  Widget _buildPlaylistPanel(ColorScheme cs) {
    return Container(
      width: _playlistWidth,
      color: cs.surfaceContainerHigh,
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Icon(Icons.queue_music, size: 16, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  Strings.t('playlist'),
                  style: TextStyle(fontSize: 13, color: cs.onSurface),
                ),
                const SizedBox(width: 8),
                _buildSortControls(cs),
                const Spacer(),
                if (_probing)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.primary,
                    ),
                  ),
                const SizedBox(width: 8),
                Text(
                  '${widget.playlist.entries.length}',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.playlist.tree.isEmpty
                ? Center(
                    child: Text(
                      Strings.t('playListEmpty'),
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      _onPlaylistScroll(n);
                      return false;
                    },
                    child: Scrollbar(
                      controller: _playlistScrollController,
                      thumbVisibility: true,
                      child: SmoothScroll(
                        controller: _playlistScrollController,
                        builder: (context, controller, physics) =>
                            ListView.builder(
                              controller: controller,
                              physics: physics,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              itemCount: _visibleItems().length,
                              itemBuilder: (context, index) {
                                final item = _visibleItems()[index];
                                if (item.isFolder) {
                                  return _buildFolderItem(
                                    item.folder!,
                                    cs,
                                    item.depth,
                                    item.hasKids,
                                    item.expanded,
                                  );
                                }
                                final f = item.file!;
                                final gi = _entryIndex[f.path] ?? -1;
                                final isCurrent =
                                    gi == _currentIndex && f.isAudio;
                                return _FileLeaf(
                                  key: ValueKey(f.path),
                                  entry: f,
                                  cs: cs,
                                  depth: item.depth,
                                  isCurrent: isCurrent,
                                  displayName: item.displayName,
                                  onTap: f.isAudio
                                      ? () => _playIndex(gi)
                                      : null,
                                );
                              },
                            ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// 按当前排序偏好对「播放顺序 entries」与「文件夹树 tree」统一重排。
  /// 文件夹节点始终按名称排序（无 size/date），仅文件按所选字段/升降序排。
  /// 重排后定位回当前播放项，避免播放被打断。
  /// 重建 路径→全局播放序号 索引，供播放列表叶子 O(1) 定位当前项，
  /// 替代原先每个叶子用 `entries.indexOf` 的 O(n) 查找（整树重建时是 O(n²)）。
  void _rebuildIndex() {
    _entryIndex.clear();
    for (var i = 0; i < widget.playlist.entries.length; i++) {
      _entryIndex[widget.playlist.entries[i].path] = i;
    }
  }

  void _applySort() {
    final playingPath =
        (_currentIndex >= 0 && _currentIndex < widget.playlist.entries.length)
        ? widget.playlist.entries[_currentIndex].path
        : null;
    widget.playlist.entries.sort(
      (a, b) => comparePlaylistEntries(
        nameA: a.name,
        sizeA: a.sizeInBytes,
        dateA: a.modifiedTime,
        nameB: b.name,
        sizeB: b.sizeInBytes,
        dateB: b.modifiedTime,
        field: _sortField,
        order: _sortOrder,
      ),
    );
    for (final root in widget.playlist.tree) {
      _sortTree(root);
    }
    _rebuildIndex();
    if (playingPath != null) {
      _currentIndex = _entryIndex[playingPath] ?? _currentIndex;
    }
    // 扁平化列表缓存依赖顺序，重排后必须置脏，否则 ListView 沿用旧顺序不刷新。
    _flatDirty = true;
  }

  void _sortTree(AudioFolderNode node) {
    node.files.sort(
      (a, b) => comparePlaylistEntries(
        nameA: a.name,
        sizeA: a.sizeInBytes,
        dateA: a.modifiedTime,
        nameB: b.name,
        sizeB: b.sizeInBytes,
        dateB: b.modifiedTime,
        field: _sortField,
        order: _sortOrder,
      ),
    );
    node.children.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    for (final c in node.children) {
      _sortTree(c);
    }
  }

  /// 播放列表头部排序控件：字段下拉（名称/大小/日期）+ 升降序箭头按钮。
  Widget _buildSortControls(ColorScheme cs) {
    final itemStyle = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<SortField>(
          value: _sortField,
          underline: const SizedBox.shrink(),
          isDense: true,
          iconSize: 16,
          style: itemStyle,
          items: [
            DropdownMenuItem(
              value: SortField.name,
              child: Text(Strings.t('sortName')),
            ),
            DropdownMenuItem(
              value: SortField.size,
              child: Text(Strings.t('sortSize')),
            ),
            DropdownMenuItem(
              value: SortField.date,
              child: Text(Strings.t('sortDate')),
            ),
          ],
          onChanged: (f) {
            if (f == null || f == _sortField) return;
            _refresh(() {
              _sortField = f;
              _applySort();
            });
            SettingsService.saveAudioSort(_sortField, _sortOrder);
          },
        ),
        IconButton(
          icon: Icon(
            _sortOrder == SortOrder.ascending
                ? Icons.arrow_upward
                : Icons.arrow_downward,
          ),
          iconSize: 16,
          splashRadius: 14,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          color: cs.onSurfaceVariant,
          tooltip: _sortOrder == SortOrder.ascending
              ? Strings.t('sortAsc')
              : Strings.t('sortDesc'),
          onPressed: () {
            _refresh(() {
              _sortOrder = _sortOrder == SortOrder.ascending
                  ? SortOrder.descending
                  : SortOrder.ascending;
              _applySort();
            });
            SettingsService.saveAudioSort(_sortField, _sortOrder);
          },
        ),
      ],
    );
  }

  /// 渲染展开的文件夹树中的单个「文件夹头」（含展开/收起）。
  /// 折叠/展开时只需置脏扁平列表（_flatDirty）并重建可见项，不会重建整棵大树。
  Widget _buildFolderItem(
    AudioFolderNode node,
    ColorScheme cs,
    int depth,
    bool hasKids,
    bool expanded,
  ) {
    return InkWell(
      key: ValueKey('folder:${node.path}'),
      onTap: hasKids
          ? () => _refresh(() {
              if (expanded) {
                _expanded.remove(node.path);
              } else {
                _expanded.add(node.path);
              }
              _flatDirty = true;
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
    );
  }

  /// 把「当前展开状态」下的文件夹树扁平化成一条有序列表，供 ListView.builder 虚拟化渲染。
  /// 只放入可见的文件夹头与文件叶；折叠的文件夹及其子项不进入列表。
  /// 开启「单文件文件夹折叠」时，单文件节点（及向上整条单子项链）渲染为
  /// 单条折叠文件叶，显示名拼接「文件夹/文件」，点击行为仍指向链末端的文件。
  List<_FlatItem> _buildFlatList() {
    final collapse = SettingsService.loadCollapseSingleFileFoldersSync();
    final list = <_FlatItem>[];
    void walk(AudioFolderNode node, int depth, {bool isRoot = false}) {
      if (!isRoot && collapse) {
        final leaf = collapseLeafFile(
          node,
          childrenOf: (n) => n.children,
          filesOf: (n) => n.files,
        );
        if (leaf != null) {
          list.add(
            _FlatItem.collapsedFile(
              leaf,
              depth,
              collapsedPath(
                node,
                childrenOf: (n) => n.children,
                filesOf: (n) => n.files,
                nameOf: (n) => n.name,
                fileNameOf: (f) => f.name,
              )!,
            ),
          );
          return;
        }
      }
      final hasKids = node.children.isNotEmpty || node.files.isNotEmpty;
      final expanded = _expanded.contains(node.path);
      list.add(_FlatItem.folder(node, depth, expanded, hasKids));
      if (hasKids && expanded) {
        for (final c in node.children) {
          walk(c, depth + 1);
        }
        for (final f in node.files) {
          list.add(_FlatItem.file(f, depth + 1));
        }
      }
    }

    for (final r in widget.playlist.tree) {
      walk(r, 0, isRoot: true);
    }
    return list;
  }

  /// 返回当前可见项列表（带扁平化缓存，仅在展开状态/列表变化后置脏时重建）。
  List<_FlatItem> _visibleItems() {
    if (_flatDirty || _flatList == null) {
      _flatList = _buildFlatList();
      _flatDirty = false;
    }
    return _flatList!;
  }
}
