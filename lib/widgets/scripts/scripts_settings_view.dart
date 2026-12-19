import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../models/script_requirements.dart';
import '../../models/script_runtime.dart';
import '../../services/scripts/python_runtime_service.dart';
import '../../services/scripts/script_runner.dart';
import '../../services/scripts/script_service.dart';
import '../../services/system_shell.dart';
import '../../services/translations.dart';
import '../smooth_scroll.dart';
import 'python_download_dialog.dart';
import 'script_error_text.dart';
import 'script_icon.dart';
import 'script_requirements_panel.dart';

enum _ImportDepsChoice { cancel, skip, install }

/// 设置 → 脚本：Python 运行时 + 脚本管理。
class ScriptsSettingsView extends StatefulWidget {
  final ScriptService scriptService;

  const ScriptsSettingsView({super.key, required this.scriptService});

  @override
  State<ScriptsSettingsView> createState() => _ScriptsSettingsViewState();
}

class _ScriptsSettingsViewState extends State<ScriptsSettingsView> {
  ScriptService get service => widget.scriptService;
  PythonRuntimeService get runtimes => service.runtimes;

  ResolvedPython? _activeRuntime;
  String? _activeRuntimeError;
  bool _resolving = false;
  int _resolveSeq = 0;
  String? _lastSelectionKey;
  final Set<String> _expandedRequirements = {};
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _lastSelectionKey = runtimes.selection.storageKey;
    runtimes.addListener(_onRuntimeChanged);
    service.addListener(_onServiceChanged);
    _refreshActiveRuntime();
  }

  @override
  void dispose() {
    runtimes.removeListener(_onRuntimeChanged);
    service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  void _onRuntimeChanged() {
    final key = runtimes.selection.storageKey;
    if (key != _lastSelectionKey) {
      _lastSelectionKey = key;
      _refreshActiveRuntime();
    }
    if (mounted) setState(() {});
  }

  Future<void> _refreshActiveRuntime() async {
    final seq = ++_resolveSeq;
    setState(() {
      _resolving = true;
      _activeRuntimeError = null;
    });
    try {
      final resolved = await runtimes.resolve();
      if (!mounted || seq != _resolveSeq) return;
      setState(() {
        _resolving = false;
        _activeRuntime = resolved;
        _activeRuntimeError = null;
      });
    } on PythonRuntimeException catch (e) {
      if (!mounted || seq != _resolveSeq) return;
      setState(() {
        _resolving = false;
        _activeRuntime = null;
        _activeRuntimeError = pythonRuntimeErrorText(e);
      });
    } catch (e) {
      if (!mounted || seq != _resolveSeq) return;
      setState(() {
        _resolving = false;
        _activeRuntime = null;
        _activeRuntimeError = '$e';
      });
    }
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : null,
        duration: Duration(seconds: error ? 4 : 2),
      ),
    );
  }

  // ======== 构建 ========

  @override
  Widget build(BuildContext context) {
    final scripts = service.scripts;
    return SmoothScroll(
      builder: (context, controller, physics) => SingleChildScrollView(
        controller: controller,
        physics: physics,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPythonSection(context),
            const SizedBox(height: 16),
            _buildScriptsHeader(context),
            const SizedBox(height: 8),
            if (service.invalidPackages.isNotEmpty) ...[
              for (final bad in service.invalidPackages)
                _invalidCard(context, bad),
              const SizedBox(height: 6),
            ],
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
              for (final script in scripts) _buildScriptCard(context, script),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard({required Widget child}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.brightness == Brightness.dark
            ? cs.surfaceContainerLow
            : Colors.transparent,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }

  Widget _sectionHeader(String text) {
    final cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: cs.onSurface,
      ),
    );
  }

  Widget _smallButton(
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool busy = false,
  }) {
    return TextButton.icon(
      onPressed: busy ? null : onTap,
      icon: busy
          ? const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            )
          : Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
    );
  }

  Widget _iconButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    Color? color,
  }) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: color),
      tooltip: tooltip,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
    );
  }

  // ======== Python 运行时 ========

  Widget _buildPythonSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final selection = runtimes.selection;
    final items = <(String, String)>[
      ('auto', Strings.t('pythonSelectionAuto')),
      for (final m in runtimes.managed)
        (
          'managed:${m.versionDir}',
          m.isValid
              ? 'Python ${m.info!.version} (${m.versionDir})'
              : 'Python ${m.versionDir} · ${Strings.t('pythonRuntimeBroken')}',
        ),
    ];
    if (selection.kind == PythonSelectionKind.managed &&
        !runtimes.managed.any(
          (m) => m.versionDir == selection.managedVersion,
        )) {
      items.add((
        selection.storageKey,
        'Python ${selection.managedVersion} · ${Strings.t('pythonRuntimeMissing')}',
      ));
    }
    if (selection.kind == PythonSelectionKind.custom) {
      items.add((
        selection.storageKey,
        '${Strings.t('pythonSelectionCustom')}: ${p.basename(selection.customPath!)}',
      ));
    }
    final currentValue = selection.storageKey;

    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _sectionHeader(Strings.t('pythonRuntime')),
              const Spacer(),
              _iconButton(
                Icons.refresh,
                Strings.t('requirementsRefresh'),
                () async {
                  await runtimes.refreshManaged();
                  await _refreshActiveRuntime();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: cs.outlineVariant),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: currentValue,
                      isExpanded: true,
                      isDense: true,
                      style: TextStyle(fontSize: 12, color: cs.onSurface),
                      items: [
                        for (final item in items)
                          DropdownMenuItem(
                            value: item.$1,
                            child: Text(
                              item.$2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (key) async {
                        if (key == null) return;
                        if (key == 'auto') {
                          await runtimes.selectAuto();
                        } else if (key.startsWith('managed:')) {
                          await runtimes.selectManaged(
                            key.substring('managed:'.length),
                          );
                        } else if (key.startsWith('custom:')) {
                          await runtimes.selectCustom(
                            key.substring('custom:'.length),
                          );
                        }
                        await _refreshActiveRuntime();
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _smallButton(
                Strings.t('pythonBrowse'),
                Icons.folder_open,
                _pickCustomPython,
              ),
              _smallButton(
                Strings.t('pythonDownloadButton'),
                Icons.download,
                _openDownloadDialog,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_resolving)
            Text(
              Strings.t('requirementsChecking'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            )
          else if (_activeRuntimeError != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 13, color: Colors.red.shade600),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _activeRuntimeError!,
                    style: TextStyle(fontSize: 11, color: Colors.red.shade600),
                  ),
                ),
              ],
            )
          else if (_activeRuntime != null) ...[
            Text(
              'Python ${_activeRuntime!.info.version} · ${_activeRuntime!.info.abiTag} · '
              '${_activeRuntime!.hasPip ? Strings.t('requirementsPipAvailable') : Strings.t('requirementsPipMissing')}',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            SelectableText(
              '${_activeRuntime!.executable}${_activeRuntime!.prefixArgs.isEmpty ? '' : ' ${_activeRuntime!.prefixArgs.join(' ')}'}',
              style: TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            Strings.t('pythonEmbeddableHint'),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
          if (runtimes.managed.isNotEmpty) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: cs.outlineVariant),
            const SizedBox(height: 6),
            Text(
              Strings.t('pythonManagedInstalled'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: cs.onSurfaceVariant,
              ),
            ),
            for (final m in runtimes.managed) _managedRuntimeRow(context, m),
          ],
        ],
      ),
    );
  }

  Widget _managedRuntimeRow(BuildContext context, ManagedPythonRuntime m) {
    final cs = Theme.of(context).colorScheme;
    final active =
        runtimes.selection.kind == PythonSelectionKind.managed &&
        runtimes.selection.managedVersion == m.versionDir;
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          Icon(
            m.isValid ? Icons.check_circle_outline : Icons.error_outline,
            size: 14,
            color: m.isValid
                ? (active ? cs.primary : cs.onSurfaceVariant)
                : Colors.red.shade600,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      m.isValid ? 'Python ${m.displayVersion}' : m.versionDir,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (active) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          Strings.t('pythonRuntimeActive'),
                          style: TextStyle(fontSize: 9, color: cs.primary),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  m.isValid ? m.directory : '${m.directory} · ${m.error}',
                  style: TextStyle(
                    fontSize: 10,
                    color: m.isValid
                        ? cs.onSurfaceVariant
                        : Colors.red.shade600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (!active && m.isValid)
            TextButton(
              onPressed: () async {
                await runtimes.selectManaged(m.versionDir);
                await _refreshActiveRuntime();
              },
              child: Text(
                Strings.t('pythonUse'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          _iconButton(
            Icons.delete_outline,
            Strings.t('scriptDelete'),
            () => _deleteManaged(m),
            color: Colors.red,
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomPython() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: Strings.t('pythonPickTitle'),
      type: FileType.custom,
      allowedExtensions: const ['exe'],
    );
    final path = result?.files.firstOrNull?.path;
    if (path == null) return;
    await runtimes.selectCustom(path);
    await _refreshActiveRuntime();
  }

  Future<void> _openDownloadDialog() async {
    final installed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PythonDownloadDialog(runtimes: runtimes),
    );
    await runtimes.refreshManaged();
    await _refreshActiveRuntime();
    if (installed == true && mounted) {
      _snack(Strings.t('pythonInstalledAndSelected'));
    }
  }

  Future<void> _deleteManaged(ManagedPythonRuntime m) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('scriptDeleteConfirm'),
          style: const TextStyle(fontSize: 13),
        ),
        content: Text(
          Strings.tn('pythonDeleteMsg', {
            'version': m.versionDir,
            'path': m.directory,
          }),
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
    if (confirmed != true) return;
    try {
      await runtimes.deleteManaged(m.versionDir);
      await _refreshActiveRuntime();
    } catch (e) {
      _snack(
        e is PythonRuntimeException ? pythonRuntimeErrorText(e) : '$e',
        error: true,
      );
    }
  }

  // ======== 脚本管理 ========

  Widget _buildScriptsHeader(BuildContext context) {
    return Row(
      children: [
        _sectionHeader(Strings.t('scriptManage')),
        const Spacer(),
        _smallButton(
          Strings.t('scriptImportZip'),
          Icons.folder_zip_outlined,
          _pickZipToImport,
          busy: _importing,
        ),
        const SizedBox(width: 4),
        _smallButton(
          Strings.t('scriptImportFolder'),
          Icons.drive_folder_upload_outlined,
          _pickFolderToImport,
          busy: _importing,
        ),
      ],
    );
  }

  Widget _invalidCard(BuildContext context, InvalidScriptPackage bad) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.05),
        border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_outlined,
            size: 16,
            color: Colors.red.shade600,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bad.directoryName,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  bad.error,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          _iconButton(
            Icons.folder_open,
            Strings.t('scriptOpenFolder'),
            () => SystemShell.openDirectory(bad.path),
          ),
        ],
      ),
    );
  }

  Widget _buildScriptCard(BuildContext context, InstalledScript script) {
    final cs = Theme.of(context).colorScheme;
    final language = Strings.languageTag;
    final manifest = script.manifest;
    final name = manifest.displayName(language);
    final desc = manifest.displayDescription(language);
    final reqExpanded = _expandedRequirements.contains(script.id);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.brightness == Brightness.dark
            ? cs.surfaceContainerLow
            : Colors.transparent,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: Center(
                  child: ScriptIcon(
                    icon: manifest.icon,
                    packageDir: script.packageDir,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'v${script.version}',
                          style: TextStyle(
                            fontSize: 10,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${script.id} · ${manifest.entry}',
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 4,
                      runSpacing: 3,
                      children: [
                        if (manifest.actions.isEmpty)
                          for (final reg in manifest.menus)
                            _tag(context, _registrationLabel(reg), cs.primary),
                        _tag(
                          context,
                          '${Strings.t('scriptExecModeReadOnly')}: ${_execModeLabel(manifest.executionMode)}',
                          cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                    if (manifest.actions.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      for (final action in manifest.actions)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 4,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    action.label.resolve(language),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (action.executionMode !=
                                      manifest.executionMode)
                                    _tag(
                                      context,
                                      _execModeLabel(action.executionMode),
                                      cs.tertiary,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 4,
                                runSpacing: 3,
                                children: [
                                  for (final reg in action.menus)
                                    _tag(
                                      context,
                                      _registrationLabel(reg),
                                      cs.primary,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: script.enabled,
                  onChanged: (v) => service.setEnabled(script.id, v),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              _iconButton(
                Icons.folder_open,
                Strings.t('scriptOpenFolder'),
                () => SystemShell.openDirectory(script.packageDir),
              ),
              _iconButton(
                Icons.file_download_outlined,
                Strings.t('scriptExport'),
                () => _exportScript(script),
              ),
              _iconButton(
                Icons.delete_outline,
                Strings.t('scriptDelete'),
                () => _deleteScript(script),
                color: Colors.red,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    if (reqExpanded) {
                      _expandedRequirements.remove(script.id);
                    } else {
                      _expandedRequirements.add(script.id);
                    }
                  });
                },
                icon: Icon(
                  reqExpanded ? Icons.expand_less : Icons.expand_more,
                  size: 14,
                ),
                label: Text(
                  Strings.t('scriptRequirementsButton'),
                  style: const TextStyle(fontSize: 11),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          if (reqExpanded)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 4, bottom: 4),
              child: ScriptRequirementsPanel(
                key: ValueKey(
                  '${script.id}:${script.version}:${script.packageDir}',
                ),
                service: service,
                script: script,
              ),
            ),
        ],
      ),
    );
  }

  Widget _tag(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 9, color: color)),
    );
  }

  String _registrationLocationLabel(ScriptMenuLocation loc) => switch (loc) {
    ScriptMenuLocation.toolbar => Strings.t('scriptRegToolbar'),
    ScriptMenuLocation.grid => Strings.t('scriptRegGrid'),
    ScriptMenuLocation.filePanel => Strings.t('scriptRegFilePanel'),
  };

  String _registrationLabel(ScriptMenuRegistration reg) {
    final loc = _registrationLocationLabel(reg.location);
    switch (reg.location) {
      case ScriptMenuLocation.toolbar:
        return loc;
      case ScriptMenuLocation.grid:
        if (reg.target == ScriptTargetKind.item) {
          if (reg.itemType == null || reg.itemType!.isEmpty) {
            return '$loc · ${Strings.t('scriptTargetItem')}';
          }
          return Strings.tn('scriptRegGridItemType', {'type': reg.itemType!});
        }
        if (reg.target == ScriptTargetKind.dir) {
          return '$loc · ${Strings.t('scriptTargetDir')}';
        }
        if (reg.target == ScriptTargetKind.file) {
          if (reg.extensions.isEmpty) {
            return '$loc · ${Strings.t('scriptTargetFile')}';
          }
          return Strings.tn('scriptRegGridFileExt', {
            'ext': reg.extensions.join(', '),
          });
        }
        return loc;
      case ScriptMenuLocation.filePanel:
        if (reg.extensions.isEmpty) {
          return '$loc · ${Strings.t('scriptTargetFile')}';
        }
        return Strings.tn('scriptRegFilePanelExt', {
          'ext': reg.extensions.join(', '),
        });
    }
  }

  String _execModeLabel(ScriptExecMode mode) => switch (mode) {
    ScriptExecMode.result => Strings.t('execModeResult'),
    ScriptExecMode.terminal => Strings.t('execModeTerminal'),
    ScriptExecMode.silent => Strings.t('execModeSilent'),
  };

  // ======== 导入 ========

  Future<void> _pickZipToImport() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: Strings.t('scriptImportZipTitle'),
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final path = result?.files.firstOrNull?.path;
    if (path != null) await _importFrom(path);
  }

  Future<void> _pickFolderToImport() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: Strings.t('scriptImportFolderTitle'),
    );
    if (dir != null) await _importFrom(dir);
  }

  Future<void> _importFrom(String sourcePath) async {
    if (_importing) return;
    setState(() => _importing = true);
    ScriptImportPlan? plan;
    try {
      plan = await service.prepareImport(sourcePath);
      if (!mounted) return;
      if (plan.isUpdate) {
        final ok = await _confirmUpdate(plan);
        if (ok != true) return;
      }

      var installAfter = false;
      ResolvedPython? runtimeForInstall;
      List<RequirementEntry> toInstall = const [];

      final hasReq = await service.dependencies.hasRequirementsFile(
        plan.packageRoot,
      );
      if (hasReq) {
        final raw = await service.dependencies.readRawRequirements(
          plan.packageRoot,
        );
        ResolvedPython? runtime;
        String? runtimeError;
        try {
          runtime = await runtimes.resolve();
        } on PythonRuntimeException catch (e) {
          runtimeError = pythonRuntimeErrorText(e);
        } catch (e) {
          runtimeError = '$e';
        }
        if (!mounted) return;
        if (runtime == null) {
          final choice = await _promptUnavailableDeps(
            title: Strings.t('importDepsUnavailableTitle'),
            message: Strings.tn('importDepsUnavailableMsg', {
              'error': runtimeError ?? '',
            }),
            rawLines: raw,
          );
          if (choice != _ImportDepsChoice.skip) return;
        } else {
          final report = await service.dependencies.inspect(
            scriptId: plan.manifest.id,
            packageDir: plan.packageRoot,
            runtime: runtime,
          );
          if (!mounted) return;
          if (report.error != null) {
            final choice = await _promptUnavailableDeps(
              title: Strings.t('importDepsInspectFailedTitle'),
              message: Strings.tn('importDepsInspectFailedMsg', {
                'error': report.error!,
              }),
              rawLines: raw,
            );
            if (choice != _ImportDepsChoice.skip) return;
          } else if (report.hasMissing) {
            final choice = await _promptMissingDeps(
              report: report,
              runtime: runtime,
            );
            if (choice == null || choice == _ImportDepsChoice.cancel) return;
            if (choice == _ImportDepsChoice.install) {
              installAfter = true;
              runtimeForInstall = runtime;
              toInstall = report.missing;
            }
          }
        }
      }

      final installed = await service.commitImport(plan);
      plan = null;
      if (installAfter && runtimeForInstall != null && toInstall.isNotEmpty) {
        await _installAfterImport(installed, runtimeForInstall, toInstall);
      } else {
        _snack(
          Strings.tn('scriptImported', {
            'name': installed.manifest.displayName(Strings.languageTag),
          }),
        );
      }
    } catch (e) {
      _snack(Strings.tn('scriptImportFailed', {'error': '$e'}), error: true);
    } finally {
      if (plan != null) {
        await service.discardImport(plan);
      }
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<bool?> _confirmUpdate(ScriptImportPlan plan) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('scriptUpdateConfirm'),
          style: const TextStyle(fontSize: 13),
        ),
        content: Text(
          Strings.tn('scriptUpdateMsg', {
            'name': plan.manifest.displayName(Strings.languageTag),
            'id': plan.manifest.id,
            'old': plan.existingVersion ?? '?',
            'new': plan.manifest.version,
          }),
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
            child: Text(
              Strings.t('scriptUpdateAction'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Future<_ImportDepsChoice?> _promptUnavailableDeps({
    required String title,
    required String message,
    required List<String> rawLines,
  }) {
    return showDialog<_ImportDepsChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 13)),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                for (final line in rawLines)
                  Text(
                    line,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  Strings.t('importDepsSkipHint'),
                  style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _ImportDepsChoice.cancel),
            child: Text(
              Strings.t('cancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _ImportDepsChoice.skip),
            child: Text(
              Strings.t('importDepsSkipInstall'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Future<_ImportDepsChoice?> _promptMissingDeps({
    required RequirementReport report,
    required ResolvedPython runtime,
  }) {
    final cs = Theme.of(context).colorScheme;
    final missing = report.missing;
    final blocked = report.blocked;
    return showDialog<_ImportDepsChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('importDepsMissingTitle'),
          style: const TextStyle(fontSize: 13),
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Strings.tn('importDepsMissingMsg', {
                    'n': '${missing.length}',
                    'version': runtime.info.version,
                  }),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                for (final e in missing)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.radio_button_unchecked,
                          size: 12,
                          color: Colors.red.shade600,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            e.raw,
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        if (e.status == RequirementStatus.mismatch)
                          Text(
                            e.installedVersion ?? '',
                            style: TextStyle(
                              fontSize: 10,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (blocked.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    Strings.tn('importDepsBlockedMsg', {
                      'n': '${blocked.length}',
                    }),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.orange.shade800,
                    ),
                  ),
                  for (final e in blocked)
                    Text(
                      '${e.raw} · ${e.reason ?? ''}',
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
                if (!runtime.hasPip) ...[
                  const SizedBox(height: 8),
                  Text(
                    Strings.t('scriptPipMissing'),
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  Strings.t('importDepsSkipHint'),
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _ImportDepsChoice.cancel),
            child: Text(
              Strings.t('cancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _ImportDepsChoice.skip),
            child: Text(
              Strings.t('importDepsSkipInstall'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (runtime.hasPip)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, _ImportDepsChoice.install),
              child: Text(
                Strings.t('importDepsInstallMissing'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _installAfterImport(
    InstalledScript script,
    ResolvedPython runtime,
    List<RequirementEntry> entries,
  ) async {
    if (!mounted) return;
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Strings.tn('importDepsInstalling', {
                    'name': script.manifest.displayName(Strings.languageTag),
                  }),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    DependencyInstallResult result;
    try {
      result = await service.dependencies.install(
        scriptId: script.id,
        packageDir: script.packageDir,
        runtime: runtime,
        entries: entries,
      );
    } on ScriptDependencyException catch (e) {
      result = DependencyInstallResult(
        scriptId: script.id,
        abiTag: runtime.abiTag,
        success: false,
        error: scriptDependencyErrorText(e),
      );
    } catch (e) {
      result = DependencyInstallResult(
        scriptId: script.id,
        abiTag: runtime.abiTag,
        success: false,
        error: '$e',
      );
    } finally {
      if (mounted) rootNavigator.pop();
    }
    if (!mounted) return;
    if (result.success) {
      _snack(
        Strings.tn('scriptImportedWithDeps', {
          'name': script.manifest.displayName(Strings.languageTag),
        }),
      );
    } else {
      await _showInstallFailure(script, result);
    }
  }

  Future<void> _showInstallFailure(
    InstalledScript script,
    DependencyInstallResult result,
  ) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('importDepsInstallFailedTitle'),
          style: const TextStyle(fontSize: 13),
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Strings.tn('importDepsInstallFailedMsg', {
                  'name': script.manifest.displayName(Strings.languageTag),
                  'error': result.error ?? 'exit ${result.exitCode}',
                }),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    result.output,
                    style: const TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              Strings.t('scriptRunClose'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  // ======== 导出 / 删除 ========

  Future<void> _exportScript(InstalledScript script) async {
    try {
      var dest = await FilePicker.platform.saveFile(
        dialogTitle: Strings.t('scriptExportZipTitle'),
        fileName: '${script.id}-${script.version}.zip',
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (dest == null) return;
      if (!dest.toLowerCase().endsWith('.zip')) dest = '$dest.zip';
      await service.exportScript(script, dest);
      _snack(Strings.t('scriptExported'));
    } catch (e) {
      _snack(Strings.tn('scriptExportFailed', {'error': '$e'}), error: true);
    }
  }

  Future<void> _deleteScript(InstalledScript script) async {
    var deleteData = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            Strings.t('scriptDeleteConfirm'),
            style: const TextStyle(fontSize: 13),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Strings.tn('scriptDeleteMsg', {
                  'name': script.manifest.displayName(Strings.languageTag),
                }),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setDialogState(() => deleteData = !deleteData),
                child: Row(
                  children: [
                    Checkbox(
                      value: deleteData,
                      onChanged: (v) =>
                          setDialogState(() => deleteData = v == true),
                    ),
                    Expanded(
                      child: Text(
                        Strings.t('scriptDeleteDataOption'),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
      ),
    );
    if (confirmed != true) return;
    try {
      await service.deleteScript(script, deleteData: deleteData);
      _snack(Strings.t('scriptDeleted'));
    } catch (e) {
      _snack(
        e is ScriptBusyException ? Strings.t('scriptBusy') : '$e',
        error: true,
      );
    }
  }
}
