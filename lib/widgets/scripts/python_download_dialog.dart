import 'package:flutter/material.dart';

import '../../models/script_runtime.dart';
import '../../services/scripts/python_runtime_service.dart';
import '../../services/translations.dart';
import '../smooth_scroll.dart';
import 'script_error_text.dart';

/// 从 python.org 官方目录选择版本并下载便携 Python。
class PythonDownloadDialog extends StatefulWidget {
  final PythonRuntimeService runtimes;

  const PythonDownloadDialog({super.key, required this.runtimes});

  @override
  State<PythonDownloadDialog> createState() => _PythonDownloadDialogState();
}

class _PythonDownloadDialogState extends State<PythonDownloadDialog> {
  bool _loading = true;
  String? _catalogError;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    widget.runtimes.addListener(_onChanged);
    _loadCatalog(force: false);
  }

  @override
  void dispose() {
    widget.runtimes.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCatalog({required bool force}) async {
    setState(() {
      _loading = true;
      _catalogError = null;
    });
    try {
      await widget.runtimes.fetchCatalog(force: force);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _catalogError = pythonDownloadErrorText(e);
        });
      }
    }
  }

  Future<void> _start(String version, {required bool replace}) async {
    setState(() {
      _actionError = null;
    });
    try {
      await widget.runtimes.downloadAndInstall(version, replace: replace);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _actionError = e is PythonDownloadCancelled
            ? Strings.t('pythonDownloadCancelled')
            : pythonDownloadErrorText(e);
      });
    }
  }

  String _phaseText(PythonDownloadPhase phase) {
    switch (phase) {
      case PythonDownloadPhase.downloading:
        return Strings.t('pythonDownloadPhaseDownloading');
      case PythonDownloadPhase.extracting:
        return Strings.t('pythonDownloadPhaseExtracting');
      case PythonDownloadPhase.preparingPip:
        return Strings.t('pythonDownloadPhasePreparingPip');
      case PythonDownloadPhase.verifying:
        return Strings.t('pythonDownloadPhaseVerifying');
      case PythonDownloadPhase.done:
        return Strings.t('pythonDownloadPhaseDone');
    }
  }

  String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final service = widget.runtimes;
    final download = service.download;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Row(
        children: [
          const Icon(Icons.download, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              Strings.t('pythonDownloadTitle'),
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Strings.t('pythonDownloadSourceNote'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            SelectableText(
              service.pythonDir,
              style: TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            if (download != null)
              _buildDownloading(context, download)
            else
              Expanded(child: _buildVersionList(context)),
            if (_actionError != null) ...[
              const SizedBox(height: 8),
              Text(
                _actionError!,
                style: TextStyle(fontSize: 11, color: Colors.red.shade600),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (download != null)
          TextButton(
            onPressed: download.cancelling ? null : service.cancelDownload,
            child: Text(
              Strings.t('pythonDownloadCancel'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        TextButton(
          onPressed: download != null ? null : () => Navigator.of(context).pop(false),
          child: Text(
            Strings.t('scriptRunClose'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildDownloading(BuildContext context, PythonDownloadState d) {
    final cs = Theme.of(context).colorScheme;
    final isDownload = d.phase == PythonDownloadPhase.downloading;
    final progress = d.progress;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Python ${d.version}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            _phaseText(d.phase),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: isDownload ? progress : null),
          const SizedBox(height: 8),
          if (isDownload)
            Text(
              d.totalBytes != null && d.totalBytes! > 0
                  ? '${_mb(d.receivedBytes)} / ${_mb(d.totalBytes!)}'
                  : _mb(d.receivedBytes),
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurfaceVariant,
                fontFamily: 'monospace',
              ),
            ),
          const SizedBox(height: 12),
          Text(
            isDownload
                ? Strings.t('pythonDownloadHint')
                : Strings.t('pythonDownloadSetupHint'),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildVersionList(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final service = widget.runtimes;
    final managedByDir = {
      for (final m in service.managed) m.versionDir: m,
    };
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_catalogError != null && service.catalog.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              Strings.tn('pythonCatalogLoadFailed', {'error': _catalogError!}),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.red.shade600),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _loadCatalog(force: true),
              child: Text(Strings.t('pythonCatalogRetry')),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              Strings.t('pythonCatalogAvailable'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            if (service.catalogFromCache)
              Text(
                Strings.t('pythonCatalogOffline'),
                style: TextStyle(fontSize: 10, color: Colors.orange.shade700),
              ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: Strings.t('pythonCatalogRefresh'),
              icon: const Icon(Icons.refresh, size: 16),
              onPressed: () => _loadCatalog(force: true),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: SmoothScroll(
            builder: (context, controller, physics) => ListView.builder(
              controller: controller,
              physics: physics,
              itemCount: service.catalog.length,
              itemBuilder: (context, index) {
                final v = service.catalog[index];
                final installed = managedByDir[v];
                final active = service.selection.kind ==
                        PythonSelectionKind.managed &&
                    service.selection.managedVersion == v;
                final valid = installed?.isValid == true;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Python $v',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (active)
                        _badge(context, Strings.t('pythonRuntimeActive'), cs.primary),
                      if (installed != null && valid)
                        _badge(context, Strings.t('pythonInstalled'), cs.onSurfaceVariant),
                      if (installed != null && !valid)
                        _badge(
                          context,
                          Strings.t('pythonRuntimeBroken'),
                          Colors.red.shade600,
                        ),
                      const Spacer(),
                      if (installed != null && valid)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!active)
                              TextButton(
                                onPressed: () async {
                                  await service.selectManaged(v);
                                  if (!mounted) return;
                                  Navigator.of(this.context).pop(true);
                                },
                                child: Text(
                                  Strings.t('pythonUse'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            IconButton(
                              tooltip: Strings.t('pythonRedownload'),
                              icon: const Icon(Icons.refresh, size: 15),
                              onPressed: () => _start(v, replace: true),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                            ),
                          ],
                        )
                      else
                        TextButton(
                          onPressed: () => _start(
                            v,
                            replace: installed != null && !valid,
                          ),
                          child: Text(
                            installed != null && !valid
                                ? Strings.t('pythonReinstall')
                                : Strings.t('pythonDownloadAction'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _badge(BuildContext context, String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 9, color: color)),
    );
  }
}
