part of 'file_browser_panel.dart';

extension _FileBrowserActions on _FileBrowserPanelState {
  void _showContextMenu(
    BuildContext context,
    _FileEntry file,
    Offset globalPos,
  ) {
    widget.state.selectBrowserForContextMenu(file.path);
    final selected = widget.state.selectedBrowserPaths.toList();
    final isBatch = selected.length > 1;
    final paths = isBatch ? selected : [file.path];

    const metrics = AppContextMenuMetrics.regular;
    showAppContextMenu(
      context: context,
      position: globalPos,
      metrics: metrics,
      children: [
        // 文件夹：菜单首项改为"进入文件夹"（在面板内下钻，而不是丢给资源管理器）
        if (!isBatch && file.isDir)
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.subdirectory_arrow_right,
            label: Strings.t('enterFolder'),
            onPressed: () => _enterDir(file.path),
          )
        else
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.open_in_new,
            label: isBatch ? Strings.t('open') : Strings.t('defaultOpen'),
            onPressed: () {
              // 单个文件夹的"打开"也走面板内下钻（菜单项已替换为"进入文件夹"，
              // 这里保留兜底，避免旧交互路径把文件夹丢给资源管理器）。
              if (!isBatch && file.isDir) {
                _enterDir(file.path);
                return;
              }
              final type = widget.state
                  .effectiveInfo(widget.item)
                  .type
                  .toLowerCase();
              for (final p in paths) {
                if (type == 'edgehtml' && isHtmlFile(p)) {
                  widget.onBrowseHtmlFile?.call(p);
                } else if (type == 'markdown' && isMarkdownFile(p)) {
                  widget.onBrowseMarkdownFile?.call(p);
                } else {
                  _openFile(p);
                }
              }
            },
          ),
        if (!isBatch && !file.isDir)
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
        if (!isBatch)
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.drive_file_rename_outline,
            label: Strings.t('rename'),
            onPressed: () {
              if (!context.mounted) return;
              _showRenameDialog(context, file);
            },
          ),
        if (!isBatch) appContextMenuDivider(context, metrics),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.folder_open,
          label: Strings.t('showInExplorer'),
          onPressed: () {
            if (isBatch) {
              // 批量定位到当前浏览目录（可能在子目录内），而非项目根目录
              SystemShell.openDirectory(_currentDir);
            } else {
              SystemShell.revealInExplorer(file.path);
            }
          },
        ),
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.file_upload,
          label: Strings.t('export'),
          onPressed: () async {
            if (!context.mounted) return;
            await _exportPaths(context, paths);
          },
        ),
        if (!isBatch)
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
        // 来源信息：单选=查看该文件的来源（无条目时可新建）；多选=过滤到
        // 所选文件集合。管理页内始终可"添加来源"。
        appContextMenuItem(
          metrics: metrics,
          icon: Icons.source_outlined,
          label: Strings.t('sourceInfo'),
          onPressed: () => _openSourceManager(
            filterPaths: {
              for (final path in paths)
                SourceService.toRelPath(widget.item.path, path),
            },
          ),
        ),
        if (_allPathsAreFiles(paths))
          ...buildScriptContextMenuItems(
            context: context,
            metrics: metrics,
            scriptService: widget.scriptService,
            location: ScriptMenuLocation.filePanel,
            targetKind: ScriptTargetKind.file,
            fileExtensions: paths.map(_extensionOf).toList(),
            onRun: (item) => _launchScript(context, item, paths),
          ),
        if (isBatch) ...[
          appContextMenuDivider(context, metrics),
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.deselect,
            label: Strings.t('deselectAll'),
            onPressed: widget.state.clearBrowserSelection,
          ),
        ],
      ],
    );
  }

  bool _allPathsAreFiles(List<String> paths) {
    if (paths.isEmpty) return false;
    for (final path in paths) {
      if (FileSystemEntity.typeSync(path) != FileSystemEntityType.file) {
        return false;
      }
    }
    return true;
  }

  String _extensionOf(String path) {
    final name = _baseName(path);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  void _launchScript(
    BuildContext context,
    ScriptMenuItem item,
    List<String> paths,
  ) {
    final entries = paths
        .map(
          (path) => ScriptContextBuilder.filePayloadFromPath(
            widget.state,
            path,
            nameOverride: _baseName(path),
            isDirOverride: false,
          ),
        )
        .toList();
    final target = ScriptTargetData(
      kind: ScriptTargetKind.file,
      files: entries,
      panelDir: _currentDir,
      panelEntries: entries,
      currentDirOverride: _currentDir,
    );
    ScriptLauncher(service: widget.scriptService, state: widget.state).launch(
      context,
      item.script,
      location: ScriptMenuLocation.filePanel,
      target: target,
      action: item.action,
    );
  }

  void _showRenameDialog(BuildContext context, _FileEntry file) {
    final currentName = _baseName(file.path);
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
    _FileEntry file,
    String newName,
  ) async {
    if (newName.isEmpty) return;
    Navigator.pop(dialogContext);

    final error = await widget.state.renameFile(file.path, newName);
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

  void _openFile(String path) {
    SystemShell.openPath(path);
  }

  /// 判断是否为网页文件（.html/.htm/.mhtml/.mht），供 edgehtml 类型的
  /// 双击与"打开"路由到内置浏览器。
  bool isHtmlFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.html') ||
        lower.endsWith('.htm') ||
        lower.endsWith('.mhtml') ||
        lower.endsWith('.mht');
  }

  /// 判断是否为 markdown 文档（.md/.markdown），供 markdown 类型的
  /// 双击与"打开"路由到内置浏览器。
  bool isMarkdownFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  /// 导出选中项到用户选择的目录（替代原"拖出"能力）。
  /// 文件直接复制；目录递归复制；遇到同名项跳过以避免覆盖。
  Future<void> _exportPaths(BuildContext context, List<String> paths) async {
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;

    int exported = 0;
    final errors = <String>[];
    for (final src in paths) {
      final dest = p.join(dir, _baseName(src));
      try {
        _copyPath(src, dest);
        exported++;
      } catch (e) {
        errors.add('${_baseName(src)}: $e');
      }
    }

    if (context.mounted) {
      final msg = errors.isEmpty
          ? Strings.tn('exportedToDir', {'n': '$exported', 'dir': dir})
          : Strings.tn('exportedPartial', {
              'ok': '$exported',
              'fail': '${errors.length}',
              'dir': dir,
            });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: errors.isEmpty ? null : Colors.orange.shade700,
        ),
      );
    }
  }

  /// 复制文件或目录到 dest；dest 已存在则跳过。
  void _copyPath(String src, String dest) {
    if (FileSystemEntity.typeSync(src) == FileSystemEntityType.directory) {
      if (Directory(dest).existsSync()) return; // 同名目录跳过
      Directory(dest).createSync(recursive: true);
      for (final entity in Directory(src).listSync()) {
        _copyPath(entity.path, p.join(dest, _baseName(entity.path)));
      }
    } else {
      if (File(dest).existsSync()) return; // 同名文件跳过
      File(src).copySync(dest);
    }
  }

  String _baseName(String fullPath) {
    return fullPath.replaceAll('\\', '/').split('/').last;
  }
}
