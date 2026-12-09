part of 'settings_page.dart';

extension _SettingsPageScripts on _SettingsPageState {
  Widget _buildScriptsTab() {
    final scripts = widget.scriptService.scripts;

    return SmoothScroll(
      builder: (context, controller, physics) => SingleChildScrollView(
        controller: controller,
        physics: physics,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Python 路径
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('pythonPath')),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            widget.scriptService.pythonPath.isEmpty
                                ? Strings.t('pythonPathDefault')
                                : widget.scriptService.pythonPath,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _pickPythonPath,
                        child: Text(
                          Strings.t('pythonBrowse'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (widget.scriptService.pythonPath.isNotEmpty)
                        TextButton(
                          onPressed: _clearPythonPath,
                          child: Text(
                            Strings.t('pythonReset'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // 脚本管理
            Row(
              children: [
                _sectionHeader(Strings.t('scriptManage')),
                const Spacer(),
                _smallButton(
                  Strings.t('scriptImport'),
                  Icons.add,
                  _importScript,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (scripts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    Strings.t('noScripts'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              for (final script in scripts) _buildScriptItem(script),
          ],
        ),
      ),
    );
  }

  Widget _buildScriptItem(ScriptEntry script) {
    final cs = Theme.of(context).colorScheme;
    final desc = widget.scriptService.readDescriptionSync(script);
    return _ScriptCard(
      child: Row(
        children: [
          Icon(Icons.code, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  script.name,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  script.fileName,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _execModeToggle(script),
          Transform.scale(
            scale: 0.75,
            child: Switch(
              value: script.enabled,
              onChanged: (v) {
                final updated = script.copyWith(enabled: v);
                widget.scriptService.updateScript(updated);
                _refresh(() {});
              },
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          _smallIconBtn(
            Icons.edit_outlined,
            Strings.t('scriptEdit'),
            () => _editScript(script),
          ),
          _smallIconBtn(
            Icons.file_download_outlined,
            Strings.t('scriptExport'),
            () => _exportScript(script),
          ),
          _smallIconBtn(
            Icons.delete_outline,
            Strings.t('scriptDelete'),
            () => _deleteScript(script),
            Colors.red,
          ),
        ],
      ),
    );
  }

  Widget _execModeToggle(ScriptEntry script) {
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<ScriptExecMode>(
      tooltip: _execModeLabel(script.execMode),
      onSelected: (mode) {
        final updated = script.copyWith(execMode: mode);
        widget.scriptService.updateScript(updated);
        _refresh(() {});
      },
      child: Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _execModeIcon(script.execMode),
              size: 12,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 3),
            Text(
              _execModeLabel(script.execMode),
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: ScriptExecMode.result,
          child: Text(
            Strings.t('execModeResult'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        PopupMenuItem(
          value: ScriptExecMode.terminal,
          child: Text(
            Strings.t('execModeTerminal'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        PopupMenuItem(
          value: ScriptExecMode.silent,
          child: Text(
            Strings.t('execModeSilent'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  IconData _execModeIcon(ScriptExecMode mode) {
    switch (mode) {
      case ScriptExecMode.result:
        return Icons.description_outlined;
      case ScriptExecMode.terminal:
        return Icons.terminal;
      case ScriptExecMode.silent:
        return Icons.check_circle_outline;
    }
  }

  String _execModeLabel(ScriptExecMode mode) {
    switch (mode) {
      case ScriptExecMode.result:
        return Strings.t('execModeResult');
      case ScriptExecMode.terminal:
        return Strings.t('execModeTerminal');
      case ScriptExecMode.silent:
        return Strings.t('execModeSilent');
    }
  }

  Widget _smallButton(String label, IconData icon, VoidCallback onTap) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
    );
  }

  Widget _smallIconBtn(
    IconData icon,
    String tooltip,
    VoidCallback onTap, [
    Color? color,
  ]) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: color),
      tooltip: tooltip,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
    );
  }

  Future<void> _pickPythonPath() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: Strings.t('pythonPickTitle'),
      type: FileType.custom,
      allowedExtensions: ['exe'],
    );
    if (result != null && result.files.isNotEmpty) {
      final path = result.files.first.path;
      if (path != null) {
        await widget.scriptService.savePythonPath(path);
        _refresh(() {});
      }
    }
  }

  Future<void> _clearPythonPath() async {
    await widget.scriptService.savePythonPath('');
    _refresh(() {});
  }

  Future<void> _importScript() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: Strings.t('scriptImportTitle'),
      type: FileType.custom,
      allowedExtensions: ['py'],
    );
    if (result != null && result.files.isNotEmpty) {
      final path = result.files.first.path;
      if (path != null) {
        await widget.scriptService.importScript(path);
        _refresh(() {});
      }
    }
  }

  Future<void> _editScript(ScriptEntry script) async {
    final scriptPath = '${_resolveScriptsDir()}/${script.fileName}';
    await SystemShell.openPath(scriptPath);
  }

  String get _baseDir => AppDataService.baseDir;
  String _resolveScriptsDir() => '$_baseDir/scripts';

  String _basename(String path) {
    return path.replaceAll('\\', '/').split('/').last;
  }

  Future<void> _exportScript(ScriptEntry script) async {
    final dest = await FilePicker.platform.getDirectoryPath(
      dialogTitle: Strings.t('scriptExportTitle'),
    );
    if (dest == null) return;
    final src = File('${_resolveScriptsDir()}/${script.fileName}');
    await src.copy('$dest/${script.fileName}');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('scriptExported')),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _deleteScript(ScriptEntry script) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('scriptDeleteConfirm'),
          style: const TextStyle(fontSize: 13),
        ),
        content: Text(
          Strings.tn('scriptDeleteMsg', {'name': script.name}),
          style: const TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              Strings.t('cancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(
              Strings.t('scriptDelete'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.scriptService.deleteScript(script);
      _refresh(() {});
    }
  }
}

class _ScriptCard extends StatefulWidget {
  final Widget child;

  const _ScriptCard({required this.child});

  @override
  State<_ScriptCard> createState() => _ScriptCardState();
}

class _ScriptCardState extends State<_ScriptCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          // 亮色下与页面背景区分度差，去填充只留描边；暗色保留填充。
          color: cs.brightness == Brightness.dark
              ? cs.surfaceContainerLow
              : Colors.transparent,
          border: Border.all(color: _hovered ? cs.primary : cs.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
  }
}
