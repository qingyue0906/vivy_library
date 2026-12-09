part of 'source_manager_page.dart';

extension _SourceManagerActions on _SourceManagerPageState {
  // ====================== 条目操作 ======================

  /// 弹出条目编辑对话框，并在其存续期间摘掉本页附件区的投放监听。
  ///
  /// 对话框自带投放区（拖入文件到附件），而 `desktop_drop` 会把同一次 drop
  /// 广播给**所有**已注册的 DropTarget —— 不摘掉的话，往对话框里拖文件会
  /// 同时被背后这层接管，表现为"还没点保存，文件已经进了 files/"，保存时
  /// 再导入一遍就多出一个 ` (1)` 副本。
  Future<SourceEntry?> _showEditDialog(
    SourceEntry entry, {
    required bool isNew,
  }) async {
    _refresh(() => _dialogOpen = true);
    try {
      return await showDialog<SourceEntry>(
        context: context,
        builder: (_) => SourceEditDialog(
          itemPath: widget.item.path,
          entry: entry,
          isNew: isNew,
        ),
      );
    } finally {
      if (mounted) _refresh(() => _dialogOpen = false);
    }
  }

  Future<void> _addEntry() async {
    final edited = await _showEditDialog(
      SourceEntry.create(files: _filterPaths.toList()),
      isNew: true,
    );
    if (edited == null || !mounted) return;
    if (edited.files.isEmpty && edited.attachments.isEmpty && edited.isEmpty) {
      _toast(Strings.t('srcEmptySkipped'));
      return;
    }
    await _persist(_bundle.copyWith(entries: [..._bundle.entries, edited]));
  }

  Future<void> _editEntry(SourceEntry entry) async {
    final edited = await _showEditDialog(entry, isNew: false);
    if (edited == null || !mounted) return;
    final index = _bundle.entries.indexWhere((e) => e.id == entry.id);
    if (index == -1) return;
    final entries = List.of(_bundle.entries);
    entries[index] = edited;
    await _persist(_bundle.copyWith(entries: entries));
  }

  Future<void> _deleteEntry(SourceEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          Strings.t('srcDeleteConfirmTitle'),
          style: const TextStyle(fontSize: 14),
        ),
        content: Text(
          Strings.t('srcDeleteConfirm'),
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
    await _persist(
      _bundle.copyWith(
        entries: _bundle.entries.where((e) => e.id != entry.id).toList(),
      ),
    );
  }
}
