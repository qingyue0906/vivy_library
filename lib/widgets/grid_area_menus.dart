part of 'grid_area.dart';

extension _GridAreaMenus on _GridAreaState {
  void _showFolderContextMenu(
    BuildContext context,
    CategoryNode node,
    Offset globalPos,
  ) {
    final c = CompactLevel.of(context);
    state.selectFolderForContextMenu(node);
    // 快照模式：只读，右键操作统一 toast 提示
    if (state.isSnapshotMode) {
      _snapshotToast();
      return;
    }
    final selectedFolders = state.selectedFolders;
    final isBatch = selectedFolders.length > 1;

    final metrics = AppContextMenuMetrics.compact(c);
    showAppContextMenu(
      context: context,
      position: globalPos,
      metrics: metrics,
      children: [
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.edit,
          label: isBatch
              ? Strings.tn('batchEditN', {'n': '${selectedFolders.length}'})
              : Strings.t('edit'),
          onPressed: () {
            if (isBatch) {
              onFolderBatchEditRequest(selectedFolders);
            } else {
              onFolderEditRequest(node);
            }
          },
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.location_searching,
          label: Strings.t('locateHere'),
          onPressed: () => _locateFolder(node.path),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.folder_open,
          label: Strings.t('enterFolder'),
          onPressed: () => state.setSelectedCategory(node.path),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.open_in_new,
          label: Strings.t('openInExplorer'),
          onPressed: () => _openInExplorer(node.path),
        ),
        ...buildScriptContextMenuItems(
          context: context,
          metrics: metrics,
          scriptService: scriptService,
          location: ScriptMenuLocation.grid,
          targetKind: ScriptTargetKind.dir,
          onRun: (item) => launchScript(
            context,
            item,
            ScriptTargetData(
              kind: ScriptTargetKind.dir,
              folders: selectedFolders
                  .map((f) => ScriptContextBuilder.folderPayload(state, f))
                  .toList(),
            ),
          ),
        ),
      ],
    );
  }

  void _showContextMenu(
    BuildContext context,
    LibraryItem tappedItem,
    Offset globalPos,
  ) {
    final c = CompactLevel.of(context);
    state.selectItemForContextMenu(tappedItem);
    // 快照模式：只读，右键操作统一 toast 提示
    if (state.isSnapshotMode) {
      _snapshotToast();
      return;
    }
    final selectedItems = state.selectedItems;
    final isBatch = selectedItems.length > 1;

    final metrics = AppContextMenuMetrics.compact(c);
    showAppContextMenu(
      context: context,
      position: globalPos,
      metrics: metrics,
      children: [
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.edit,
          label: isBatch
              ? Strings.tn('batchEditN', {'n': '${selectedItems.length}'})
              : Strings.t('edit'),
          onPressed: () => onEditRequest(selectedItems, isBatch),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.location_searching,
          label: Strings.t('locateHere'),
          onPressed: () => _locateItem(tappedItem),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.open_in_new,
          label: Strings.t('openInExplorer'),
          onPressed: () => _openInExplorer(tappedItem.path),
        ),
        if (!isBatch)
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.history,
            label: Strings.t('versionSaveAs'),
            onPressed: () => _saveAsVersion(tappedItem),
          ),
        ...buildScriptContextMenuItems(
          context: context,
          metrics: metrics,
          scriptService: scriptService,
          location: ScriptMenuLocation.grid,
          targetKind: ScriptTargetKind.item,
          itemTypes: selectedItems
              .map((i) => state.effectiveInfo(i).type.toLowerCase())
              .toList(),
          onRun: (item) => launchScript(
            context,
            item,
            ScriptTargetData(
              kind: ScriptTargetKind.item,
              items: selectedItems
                  .map((i) => ScriptContextBuilder.itemPayload(state, i))
                  .toList(),
            ),
          ),
        ),
      ],
    );
  }

  void _locateFolder(String folderPath) {
    state.locateInTree(folderPath);
  }

  void _locateItem(LibraryItem item) {
    state.locateInTree(item.categoryPath);
    // 切换分类后，下一帧将对应项目滚动到可见区域
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = GlobalObjectKey(item.path);
      final ctx = key.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  void _openInExplorer(String path) {
    SystemShell.openDirectory(path);
  }

  Future<void> _saveAsVersion(LibraryItem item) async {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final defaultName = Strings.tn('versionDefaultName', {
      'time':
          '${now.year}-${two(now.month)}-${two(now.day)} '
          '${two(now.hour)}:${two(now.minute)}',
    });
    final result = await showDialog<({String name, String note})>(
      context: context,
      builder: (_) => VersionCreateDialog(defaultName: defaultName),
    );
    if (result == null || !mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    var progressOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      ).whenComplete(() => progressOpen = false),
    );

    final info = state.effectiveInfo(item);
    var success = false;
    Object? error;
    try {
      await VersionService.create(
        item: item,
        effectiveInfo: info,
        name: result.name,
        note: result.note,
      );
      success = true;
      if (mounted) state.notifyVersionHistoryChanged();
    } catch (e) {
      error = e;
    } finally {
      if (progressOpen) {
        try {
          navigator.pop();
        } catch (_) {}
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? Strings.tn('versionCreated', {'name': result.name})
              : Strings.tn('versionCreateFailed', {'error': '$error'}),
        ),
        backgroundColor: success ? null : Colors.red,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openFile(String path) {
    SystemShell.openPath(path);
  }

  void _showFileContextMenu(
    BuildContext context,
    DirectFile file,
    Offset globalPos,
  ) {
    final c = CompactLevel.of(context);
    // 快照模式：只读，右键操作统一 toast 提示
    if (state.isSnapshotMode) {
      _snapshotToast();
      return;
    }
    final metrics = AppContextMenuMetrics.compact(c);
    showAppContextMenu(
      context: context,
      position: globalPos,
      metrics: metrics,
      children: [
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.open_in_new,
          label: Strings.t('openWithDefault'),
          onPressed: () => _openFile(file.path),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.apps,
          label: Strings.t('openAs'),
          onPressed: () async {
            if (!context.mounted) return;
            final record = await showDialog<ExeRecord>(
              context: context,
              builder: (_) => const ExePickerDialog(),
            );
            if (!context.mounted) return;
            if (record != null) {
              SystemShell.openWith(record.path, file.path);
            }
          },
        ),
        appContextMenuDivider(context, metrics),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.drive_file_rename_outline,
          label: Strings.t('rename'),
          onPressed: () {
            if (!context.mounted) return;
            _showRenameDialog(context, file);
          },
        ),
        appContextMenuDivider(context, metrics),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.folder_open,
          label: Strings.t('openInExplorer'),
          onPressed: () => SystemShell.revealInExplorer(file.path),
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.info_outline,
          label: Strings.t('properties'),
          onPressed: () {
            if (!context.mounted) return;
            showDialog(
              context: context,
              builder: (_) => FilePropertiesDialog(file: File(file.path)),
            );
          },
        ),
        ...buildScriptContextMenuItems(
          context: context,
          metrics: metrics,
          scriptService: scriptService,
          location: ScriptMenuLocation.grid,
          targetKind: ScriptTargetKind.file,
          fileExtensions: [file.extension],
          onRun: (item) => launchScript(
            context,
            item,
            ScriptTargetData(
              kind: ScriptTargetKind.file,
              files: [ScriptContextBuilder.directFilePayload(state, file)],
            ),
          ),
        ),
      ],
    );
  }

  void launchScript(
    BuildContext context,
    ScriptMenuItem item,
    ScriptTargetData target,
  ) {
    ScriptLauncher(service: scriptService, state: state).launch(
      context,
      item.script,
      location: ScriptMenuLocation.grid,
      target: target,
      action: item.action,
    );
  }

  void _showRenameDialog(BuildContext context, DirectFile file) {
    final currentName = file.name;
    final dotIndex = currentName.lastIndexOf('.');
    final nameWithoutExt = dotIndex > 0
        ? currentName.substring(0, dotIndex)
        : currentName;

    final ctrl = TextEditingController(text: currentName);
    ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: nameWithoutExt.length,
    );

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(Strings.t('rename'), style: const TextStyle(fontSize: 15)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: Strings.t('newFileName'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onSubmitted: (_) => _doRename(dialogContext, file, ctrl.text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(Strings.t('cancel')),
          ),
          FilledButton(
            onPressed: () => _doRename(dialogContext, file, ctrl.text.trim()),
            child: Text(Strings.t('rename')),
          ),
        ],
      ),
    );
  }

  Future<void> _doRename(
    BuildContext dialogContext,
    DirectFile file,
    String newName,
  ) async {
    if (newName.isEmpty) return;
    Navigator.pop(dialogContext);

    final error = await state.renameFile(file.path, newName);
    if (error != null && dialogContext.mounted) {
      ScaffoldMessenger.of(dialogContext).showSnackBar(
        SnackBar(
          content: Text(
            Strings.tn('renameFailed', {'error': error.toString()}),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}
