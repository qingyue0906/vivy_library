import 'package:flutter/material.dart';

import '../../models/script_requirements.dart';
import '../../models/script_runtime.dart';
import '../../services/scripts/python_runtime_service.dart';
import '../../services/scripts/script_service.dart';
import '../../services/translations.dart';
import 'script_error_text.dart';

/// 管理脚本卡片里展开的依赖面板：查看当前 Python 下的满足状态，逐项/批量安装。
class ScriptRequirementsPanel extends StatefulWidget {
  final ScriptService service;
  final InstalledScript script;

  const ScriptRequirementsPanel({
    super.key,
    required this.service,
    required this.script,
  });

  @override
  State<ScriptRequirementsPanel> createState() => _ScriptRequirementsPanelState();
}

class _ScriptRequirementsPanelState extends State<ScriptRequirementsPanel> {
  bool _loading = true;
  bool _installing = false;
  ResolvedPython? _runtime;
  RequirementReport? _report;
  String? _runtimeError;
  String? _inspectError;
  String? _installMessage;
  String? _installOutput;
  bool _installFailed = false;
  List<String> _rawLines = const [];
  final Set<int> _selectedLines = {};
  String? _lastRuntimeKey;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    widget.service.runtimes.addListener(_onRuntimeChanged);
    _reload();
  }

  @override
  void didUpdateWidget(covariant ScriptRequirementsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.script.id != widget.script.id ||
        oldWidget.script.packageDir != widget.script.packageDir) {
      _lastRuntimeKey = null;
      _reload();
    }
  }

  @override
  void dispose() {
    widget.service.runtimes.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    final key = widget.service.runtimes.selection.storageKey;
    if (key != _lastRuntimeKey) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final seq = ++_loadSeq;
    final runtimeKey = widget.service.runtimes.selection.storageKey;
    _lastRuntimeKey = runtimeKey;
    if (mounted) {
      setState(() {
        _loading = true;
        _inspectError = null;
        _runtimeError = null;
      });
    }
    final deps = widget.service.dependencies;
    final script = widget.script;
    final hasFile = await deps.hasRequirementsFile(script.packageDir);
    if (!mounted || seq != _loadSeq) return;
    if (!hasFile) {
      setState(() {
        _loading = false;
        _runtime = null;
        _report = const RequirementReport(entries: []);
        _rawLines = const [];
        _selectedLines.clear();
      });
      return;
    }
    final raw = await deps.readRawRequirements(script.packageDir);
    if (!mounted || seq != _loadSeq) return;

    ResolvedPython? runtime;
    String? runtimeError;
    try {
      runtime = await widget.service.runtimes.resolve();
    } on PythonRuntimeException catch (e) {
      runtimeError = pythonRuntimeErrorText(e);
    } catch (e) {
      runtimeError = '$e';
    }
    if (!mounted || seq != _loadSeq) return;
    if (runtime == null) {
      setState(() {
        _loading = false;
        _runtime = null;
        _runtimeError = runtimeError;
        _report = null;
        _rawLines = raw;
        _selectedLines.clear();
      });
      return;
    }
    RequirementReport? report;
    String? inspectError;
    try {
      report = await deps.inspect(
        scriptId: script.id,
        packageDir: script.packageDir,
        runtime: runtime,
      );
    } catch (e) {
      inspectError = '$e';
    }
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _loading = false;
      _runtime = runtime;
      _report = report;
      _inspectError = inspectError ?? report?.error;
      _rawLines = raw;
      _selectedLines
        ..clear()
        ..addAll(
          (report?.entries ?? const <RequirementEntry>[])
              .where((e) => e.needsInstall && e.installable)
              .map((e) => e.line),
        );
    });
  }

  Future<void> _installSelected() async {
    final runtime = _runtime;
    final report = _report;
    if (runtime == null || report == null || _installing) return;
    final entries = report.entries
        .where((e) => _selectedLines.contains(e.line) && e.installable)
        .toList();
    if (entries.isEmpty) return;
    setState(() {
      _installing = true;
      _installMessage = null;
      _installOutput = null;
      _installFailed = false;
    });
    DependencyInstallResult result;
    try {
      result = await widget.service.dependencies.install(
        scriptId: widget.script.id,
        packageDir: widget.script.packageDir,
        runtime: runtime,
        entries: entries,
      );
    } on ScriptDependencyException catch (e) {
      result = DependencyInstallResult(
        scriptId: widget.script.id,
        abiTag: runtime.abiTag,
        success: false,
        error: scriptDependencyErrorText(e),
      );
    } catch (e) {
      result = DependencyInstallResult(
        scriptId: widget.script.id,
        abiTag: runtime.abiTag,
        success: false,
        error: '$e',
      );
    }
    if (!mounted) return;
    setState(() {
      _installing = false;
      _installFailed = !result.success;
      _installOutput = result.output.isEmpty ? result.error : result.output;
      _installMessage = result.success
          ? Strings.t('requirementsInstallSuccess')
          : Strings.tn('requirementsInstallFailed', {
              'error': result.error ?? 'exit ${result.exitCode}',
            });
    });
    if (result.success) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            ),
            const SizedBox(width: 8),
            Text(
              Strings.t('requirementsChecking'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    final children = <Widget>[];

    if (_runtimeError != null) {
      children.add(
        _messageRow(
          Icons.error_outline,
          Colors.red.shade600,
          Strings.tn('requirementsRuntimeUnavailable', {
            'error': _runtimeError!,
          }),
        ),
      );
      if (_rawLines.isNotEmpty) children.add(_rawListView(context));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }

    if (_runtime == null) {
      return Text(
        Strings.t('requirementsNone'),
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      );
    }

    children.add(
      Row(
        children: [
          Icon(Icons.memory, size: 12, color: cs.onSurfaceVariant),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              Strings.tn('requirementsEnvironment', {
                'version': _runtime!.info.version,
                'abi': _runtime!.abiTag,
                'pip': _runtime!.hasPip
                    ? Strings.t('requirementsPipAvailable')
                    : Strings.t('requirementsPipMissing'),
              }),
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            ),
          ),
          IconButton(
            tooltip: Strings.t('requirementsRefresh'),
            icon: const Icon(Icons.refresh, size: 14),
            onPressed: _installing ? null : _reload,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          ),
        ],
      ),
    );
    children.add(const SizedBox(height: 4));

    if (_rawLines.isEmpty) {
      children.add(
        Text(
          Strings.t('requirementsNone'),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }

    if (_inspectError != null || _report == null) {
      children.add(
        _messageRow(
          Icons.warning_amber_outlined,
          Colors.orange.shade800,
          Strings.tn('requirementsInspectFailed', {
            'error': _inspectError ?? 'unknown',
          }),
        ),
      );
      children.add(_rawListView(context));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }

    final report = _report!;
    for (final entry in report.entries) {
      children.add(_entryRow(context, entry));
    }

    if (!_runtime!.hasPip) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            Strings.t('requirementsPipUnavailableHint'),
            style: TextStyle(fontSize: 10, color: Colors.orange.shade800),
          ),
        ),
      );
    }

    final selectableCount = report.entries.where((e) => e.installable).length;
    if (selectableCount > 0) {
      children.add(const SizedBox(height: 6));
      children.add(
        Row(
          children: [
            FilledButton.icon(
              onPressed:
                  _installing || !_runtime!.hasPip || _selectedLines.isEmpty
                  ? null
                  : _installSelected,
              icon: _installing
                  ? const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    )
                  : const Icon(Icons.download, size: 14),
              label: Text(
                _installing
                    ? Strings.t('requirementsInstalling')
                    : Strings.tn('requirementsInstallSelected', {
                        'n': '${_selectedLines.length}',
                      }),
                style: const TextStyle(fontSize: 11),
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _installing
                  ? null
                  : () => setState(() {
                      _selectedLines
                        ..clear()
                        ..addAll(
                          report.entries
                              .where((e) => e.installable)
                              .map((e) => e.line),
                        );
                    }),
              child: Text(
                Strings.t('requirementsSelectAll'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
      );
    }

    if (_installMessage != null) {
      children.add(const SizedBox(height: 6));
      children.add(
        Text(
          _installMessage!,
          style: TextStyle(
            fontSize: 11,
            color: _installFailed ? Colors.red.shade600 : Colors.green.shade700,
          ),
        ),
      );
    }
    if (_installOutput != null && _installOutput!.trim().isNotEmpty) {
      children.add(const SizedBox(height: 4));
      children.add(
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 150),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              _installOutput!,
              style: TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }

  Widget _rawListView(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in _rawLines)
            SelectableText(
              line,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: cs.onSurface,
              ),
            ),
        ],
      ),
    );
  }

  Widget _messageRow(IconData icon, Color color, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 13, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 11, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _entryRow(BuildContext context, RequirementEntry entry) {
    final cs = Theme.of(context).colorScheme;
    final selected = _selectedLines.contains(entry.line);
    final (icon, color, statusText) = switch (entry.status) {
      RequirementStatus.satisfied => (
        Icons.check_circle_outline,
        Colors.green.shade700,
        Strings.t('requirementStatusSatisfied'),
      ),
      RequirementStatus.missing => (
        Icons.radio_button_unchecked,
        Colors.red.shade600,
        Strings.t('requirementStatusMissing'),
      ),
      RequirementStatus.mismatch => (
        Icons.error_outline,
        Colors.orange.shade800,
        Strings.tn('requirementStatusMismatch', {
          'version': entry.installedVersion ?? '?',
        }),
      ),
      RequirementStatus.skipped => (
        Icons.remove_circle_outline,
        cs.onSurfaceVariant,
        Strings.t('requirementStatusSkipped'),
      ),
      RequirementStatus.unsupported => (
        Icons.block,
        Colors.red.shade600,
        Strings.t('requirementStatusUnsupported'),
      ),
      RequirementStatus.invalid => (
        Icons.warning_amber_outlined,
        Colors.red.shade600,
        Strings.t('requirementStatusInvalid'),
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: entry.installable
                ? Checkbox(
                    value: selected,
                    onChanged: _installing
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              _selectedLines.add(entry.line);
                            } else {
                              _selectedLines.remove(entry.line);
                            }
                          }),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )
                : Icon(icon, size: 13, color: color),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.raw,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: cs.onSurface,
                  ),
                ),
                Text(
                  entry.reason == null || entry.reason!.isEmpty
                      ? statusText
                      : '$statusText · ${entry.reason}',
                  style: TextStyle(
                    fontSize: 10,
                    color: entry.installable ? color : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
