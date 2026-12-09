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

    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        // 文件夹：菜单首项改为"进入文件夹"（在面板内下钻，而不是丢给资源管理器）
        if (!isBatch && file.isDir)
          PopupMenuItem(
            value: 'enter_dir',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.subdirectory_arrow_right, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('enterFolder'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          )
        else
          PopupMenuItem(
            value: 'open',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.open_in_new, size: 14),
                const SizedBox(width: 8),
                Text(
                  isBatch ? Strings.t('open') : Strings.t('defaultOpen'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        if (!isBatch && !file.isDir)
          PopupMenuItem(
            value: 'open_as',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.apps, size: 14),
                const SizedBox(width: 8),
                Text(Strings.t('openAs'), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        const PopupMenuDivider(),
        if (!isBatch)
          PopupMenuItem(
            value: 'rename',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.drive_file_rename_outline, size: 14),
                const SizedBox(width: 8),
                Text(Strings.t('rename'), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        if (!isBatch) const PopupMenuDivider(),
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
          value: 'export',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.file_upload, size: 14),
              const SizedBox(width: 8),
              Text(Strings.t('export'), style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        if (!isBatch)
          PopupMenuItem(
            value: 'properties',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('properties'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        // 来源信息：单选=查看该文件的来源（无条目时可新建）；多选=过滤到
        // 所选文件集合。管理页内始终可"添加来源"。
        PopupMenuItem(
          value: 'source',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.source_outlined, size: 14),
              const SizedBox(width: 8),
              Text(
                Strings.t('sourceInfo'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        ..._buildScriptMenuItems(context),
        if (isBatch) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'deselect',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.deselect, size: 14),
                const SizedBox(width: 8),
                Text(
                  Strings.t('deselectAll'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ],
    ).then((value) async {
      if (value == null) return;
      if (!context.mounted) return;
      if (value.startsWith('script:')) {
        final scriptId = value.substring(7);
        final script = widget.scriptService.scripts
            .where((s) => s.id == scriptId)
            .firstOrNull;
        if (script != null) {
          _runScript(context, script, paths);
        }
        return;
      }
      switch (value) {
        case 'enter_dir':
          _enterDir(file.path);
        case 'open':
          {
            // 单个文件夹的"打开"也走面板内下钻（菜单项已替换为"进入文件夹"，
            // 这里保留兜底，避免旧交互路径把文件夹丢给资源管理器）。
            if (!isBatch && file.isDir) {
              _enterDir(file.path);
              break;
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
          }
        case 'open_as':
          final record = await showDialog<ExeRecord>(
            context: context,
            builder: (_) => const ExePickerDialog(),
          );
          if (record != null) {
            SystemShell.openWith(record.path, file.path);
          }
        case 'source':
          await _openSourceManager(
            filterPaths: {
              for (final path in paths)
                SourceService.toRelPath(widget.item.path, path),
            },
          );
        case 'rename':
          _showRenameDialog(context, file);
        case 'locate':
          if (isBatch) {
            // 批量定位到当前浏览目录（可能在子目录内），而非项目根目录
            SystemShell.openDirectory(_currentDir);
          } else {
            SystemShell.revealInExplorer(file.path);
          }
        case 'export':
          await _exportPaths(context, paths);
        case 'properties':
          showDialog(
            context: context,
            builder: (_) => FilePropertiesDialog(file: File(file.path)),
          );
        case 'deselect':
          widget.state.clearBrowserSelection();
      }
    });
  }

  List<PopupMenuEntry<String>> _buildScriptMenuItems(BuildContext context) {
    final scripts = widget.scriptService.scripts
        .where((s) => s.enabled)
        .toList();
    if (scripts.isEmpty) return const [];
    return [
      const PopupMenuDivider(),
      for (final script in scripts)
        PopupMenuItem<String>(
          value: 'script:${script.id}',
          height: 32,
          child: Tooltip(
            waitDuration: Duration.zero,
            message: widget.scriptService.readDescriptionSync(script),
            child: Row(
              children: [
                const Icon(Icons.code, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    script.name,
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  void _runScript(
    BuildContext context,
    ScriptEntry script,
    List<String> paths,
  ) {
    if (script.execMode == ScriptExecMode.terminal) {
      widget.scriptService.executeScriptTerminal(script, paths);
    } else {
      final future = script.execMode == ScriptExecMode.silent
          ? widget.scriptService.executeScriptSilent(script, paths)
          : widget.scriptService.executeScript(script, paths);
      future.then((result) {
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (_) => ScriptResultDialog(result: result),
          );
        }
      });
    }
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
