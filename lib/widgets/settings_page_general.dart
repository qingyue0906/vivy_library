part of 'settings_page.dart';

extension _SettingsPageGeneral on _SettingsPageState {
  Widget _buildGeneralTab() {
    final cs = Theme.of(context).colorScheme;
    return SmoothScroll(
      builder: (context, controller, physics) => SingleChildScrollView(
        controller: controller,
        physics: physics,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('language')),
                  const SizedBox(height: 4),
                  Text(
                    Strings.t('languageDesc'),
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  ...AppLocale.values.map((locale) {
                    final selected = _locale == locale;
                    return InkWell(
                      onTap: () {
                        _refresh(() => _locale = locale);
                        widget.onLocaleChanged(locale);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              size: 18,
                              color: selected
                                  ? Theme.of(context).colorScheme.primary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              locale.displayName,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _sectionHeader(Strings.t('searchScope')),
                      const SizedBox(width: 8),
                      _smallButton(
                        SearchScope.allFields.every(_searchScope.isEnabled)
                            ? Strings.t('cancelSelectAll')
                            : Strings.t('selectAll'),
                        Icons.done_all,
                        _toggleAllSearchScope,
                      ),
                      _smallButton(
                        Strings.t('resetDefaults'),
                        Icons.restore,
                        _resetSearchScope,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildSearchScopeChips(),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _buildDataManageCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildDataManageCard() {
    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(Strings.t('dataManage')),
          const SizedBox(height: 12),
          _buildSwitchRow(
            labelKey: 'snapshotNestedFiles',
            hintKey: 'snapshotNestedFilesDesc',
            value: _snapshotNestedFiles,
            onChanged: (v) {
              _refresh(() => _snapshotNestedFiles = v);
              SettingsService.saveSnapshotNestedFiles(v);
            },
          ),
          const Divider(height: 24),
          _buildActionButton(
            Strings.t('exportData'),
            Icons.file_upload_outlined,
            _exportData,
            desc: Strings.t('exportDataDesc'),
          ),
          const SizedBox(height: 10),
          _buildActionButton(
            Strings.t('importData'),
            Icons.file_download_outlined,
            _importData,
            desc: Strings.t('importDataDesc'),
          ),
          const SizedBox(height: 10),
          _buildActionButton(
            Strings.t('clearData'),
            Icons.delete_outline,
            _clearData,
            color: Colors.red.shade700,
            desc: Strings.t('clearDataDesc'),
          ),
        ],
      ),
    );
  }

  /// 全选/取消全选搜索范围（单个按钮按当前状态切换）。
  void _toggleAllSearchScope() {
    final allSelected = SearchScope.allFields.every(_searchScope.isEnabled);
    final updated = SearchScope(
      enabled: allSelected ? const <String>{} : SearchScope.allFields,
    );
    _searchScope = updated;
    SettingsService.saveSearchScope(updated);
    widget.onSearchScopeChanged(updated);
    _refresh(() {});
  }

  /// 恢复搜索范围默认选中项。
  void _resetSearchScope() {
    final updated = SearchScope.defaults();
    _searchScope = updated;
    SettingsService.saveSearchScope(updated);
    widget.onSearchScopeChanged(updated);
    _refresh(() {});
  }

  /// 搜索范围标签式多选：固定顺序展示，选中即强调色背景，点击切换。
  Widget _buildSearchScopeChips() {
    const fields = [
      ('searchScopeUuid', 'uuid'),
      ('searchScopeDefine', 'define'),
      ('searchScopeTitle', 'title'),
      ('searchScopeDescription', 'description'),
      ('searchScopeCreator', 'creator'),
      ('searchScopeType', 'type'),
      ('searchScopeContentrating', 'contentrating'),
      ('searchScopeRating', 'rating'),
      ('searchScopeClass', 'class'),
      ('searchScopeTags', 'tags'),
      ('searchScopeStar', 'star'),
    ];
    final cs = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (labelKey, field) in fields)
          FilterChip(
            label: Text(
              Strings.t(labelKey),
              style: TextStyle(
                fontSize: 12,
                color: _searchScope.isEnabled(field)
                    ? cs.onPrimary
                    : cs.onSurface,
              ),
            ),
            selected: _searchScope.isEnabled(field),
            selectedColor: cs.primary,
            checkmarkColor: cs.onPrimary,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            side: BorderSide(
              color: _searchScope.isEnabled(field)
                  ? cs.primary
                  : cs.outlineVariant,
            ),
            onSelected: (v) {
              final updated = _searchScope.copyWithEnabled(field, v);
              _searchScope = updated;
              SettingsService.saveSearchScope(updated);
              widget.onSearchScopeChanged(updated);
              _refresh(() {});
            },
          ),
      ],
    );
  }

  Future<void> _exportData() async {
    try {
      final dir = await FilePicker.platform.getDirectoryPath(
        dialogTitle: Strings.t('exportDirTitle'),
      );
      if (dir == null) return;

      final settings = await AppDataService.loadSettings();
      final export = {
        'format_version': 2,
        'app_version': '0.1.4',
        'exported_at': DateTime.now().toIso8601String(),
        'settings': settings,
      };

      final archive = Archive();
      final dataBytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(export),
      );
      archive.addFile(
        ArchiveFile('settings.json', dataBytes.length, dataBytes),
      );

      // 脚本包与启用状态；不包含便携 Python 与可按 requirements 重建的依赖目录。
      final scriptFiles = await widget.scriptService.collectBackupFiles();
      for (final entry in scriptFiles.entries) {
        archive.addFile(
          ArchiveFile(entry.key, entry.value.length, entry.value),
        );
      }

      final zipBytes = ZipEncoder().encode(archive);
      final outPath = '$dir/vivy_library_export.zip';
      await File(outPath).writeAsBytes(zipBytes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.tn('exportedTo', {'path': outPath})),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.tn('exportFailed', {'error': '$e'})),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _importData() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: Strings.t('importFileTitle'),
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path!;

      final file = File(path);
      if (!file.existsSync()) {
        _showGeneralSnack(Strings.t('fileNotExist'));
        return;
      }

      final zipBytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);

      String? dataJson;
      String? scriptsStateJson;
      String? scriptsMetaLegacy;
      final scriptFiles = <String, Uint8List>{};
      var hasLegacyFlatScript = false;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final name = entry.name.replaceAll('\\', '/');
        final bytes = Uint8List.fromList(entry.content);
        if (name == 'settings.json') {
          dataJson = utf8.decode(bytes);
        } else if (name == 'scripts-state.json') {
          scriptsStateJson = utf8.decode(bytes);
        } else if (name == 'scripts.json') {
          scriptsMetaLegacy = name;
        } else if (name.startsWith('scripts/')) {
          final rest = name.substring('scripts/'.length);
          if (!rest.contains('/') && rest.toLowerCase().endsWith('.py')) {
            hasLegacyFlatScript = true;
          }
          scriptFiles[name] = bytes;
        }
      }

      if (dataJson == null) {
        _showGeneralSnack(Strings.t('invalidImportFile'));
        return;
      }
      if (scriptsMetaLegacy != null || hasLegacyFlatScript) {
        _showGeneralSnack(Strings.t('oldBackupNotSupported'));
        return;
      }

      // 路径校验在 restoreFromBackup 中完成：先在临时目录验证脚本包，再替换。
      final data = jsonDecode(dataJson) as Map;
      final hasScriptPayload = scriptFiles.isNotEmpty;
      if (hasScriptPayload) {
        if (widget.scriptService.runner.hasActiveJobs) {
          _showGeneralSnack(Strings.t('scriptBusy'), error: true);
          return;
        }
        // 提前校验脚本，避免设置已经覆盖后才发现脚本损坏。
        await widget.scriptService.validateBackupFiles(scriptFiles);
      }

      if (data['settings'] != null) {
        final importedSettings = data['settings'] as Map<String, dynamic>;
        await AppDataService.saveSettings(importedSettings);
        await widget.scriptService.runtimes.reloadFromSettings();

        final oldTheme = importedSettings['theme_mode'] as String?;
        if (oldTheme != null) {
          final themeMode = ThemeMode.values.firstWhere(
            (e) => e.name == oldTheme,
            orElse: () => ThemeMode.system,
          );
          widget.onThemeChanged(themeMode);
        }
        final accentVal = importedSettings['accent_color'] as String?;
        if (accentVal != null && accentVal.isNotEmpty) {
          final intVal = int.tryParse(accentVal);
          final importedAccent = intVal == null ? null : Color(intVal);
          _setAccent(importedAccent);
        }
        if (importedSettings['grid_minCardWidth'] != null) {
          widget.onGridSettingsChanged(
            GridSettings.fromMap({
              'minCardWidth': importedSettings['grid_minCardWidth'],
              'maxCardWidth': importedSettings['grid_maxCardWidth'],
              'aspectRatio': importedSettings['grid_aspectRatio'],
              'itemsPerRow': importedSettings['grid_itemsPerRow'],
              'minItemsPerRow': importedSettings['grid_minItemsPerRow'],
              'maxItemsPerRow': importedSettings['grid_maxItemsPerRow'],
              'compactLevel': importedSettings['grid_compactLevel'],
              'cardGifMode': importedSettings['grid_cardGifMode'],
              'fileGifMode': importedSettings['grid_fileGifMode'],
              'r18UnlockMode': importedSettings['grid_r18UnlockMode'],
            }),
          );
        }
        widget.onBackgroundChanged(
          BackgroundSettings.fromMap({
            'path': importedSettings['bg_path'],
            'leftOpacity': importedSettings['bg_leftOpacity'],
            'middleOpacity': importedSettings['bg_middleOpacity'],
            'rightOpacity': importedSettings['bg_rightOpacity'],
          }),
        );
        final localeStr = importedSettings['app_locale'] as String?;
        if (localeStr != null) {
          final locale = AppLocale.values.firstWhere(
            (e) => e.name == localeStr,
            orElse: () => AppLocale.system,
          );
          widget.onLocaleChanged(locale);
        }
      }

      List<InstalledScript> restored = const [];
      if (hasScriptPayload) {
        restored = await widget.scriptService.restoreFromBackup(
          scriptFiles,
          scriptsStateJson,
        );
      }

      if (mounted) _refresh(() {});
      if (mounted) {
        _showGeneralSnack(Strings.t('dataImported'));
      }
      if (mounted && restored.isNotEmpty) {
        await _promptRestoredDependencies(restored);
      }
    } catch (e) {
      if (mounted) {
        _showGeneralSnack(
          Strings.tn('importFailed', {'error': '$e'}),
          error: true,
        );
      }
    }
  }

  void _showGeneralSnack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : null,
        duration: Duration(seconds: error ? 4 : 2),
      ),
    );
  }

  /// 恢复数据后统一检查一次已恢复脚本的缺失依赖。
  Future<void> _promptRestoredDependencies(List<InstalledScript> scripts) async {
    final service = widget.scriptService;
    ResolvedPython runtime;
    try {
      runtime = await service.runtimes.resolve();
    } on PythonRuntimeException {
      return;
    } catch (_) {
      return;
    }
    final missing = <InstalledScript, List<RequirementEntry>>{};
    for (final script in scripts) {
      if (!await service.dependencies.hasRequirementsFile(script.packageDir)) {
        continue;
      }
      final report = await service.dependencies.inspect(
        scriptId: script.id,
        packageDir: script.packageDir,
        runtime: runtime,
      );
      if (report.error == null && report.hasMissing) {
        missing[script] = report.missing;
      }
    }
    if (missing.isEmpty || !mounted) return;
    final install = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('importDepsMissingTitle'),
          style: const TextStyle(fontSize: 13),
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Strings.t('restoreDepsMissingMsg'),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                for (final entry in missing.entries) ...[
                  Text(
                    entry.key.manifest.displayName(Strings.languageTag),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final req in entry.value)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 2),
                      child: Text(
                        req.raw,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 6),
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
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              Strings.t('importDepsSkipInstall'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (runtime.hasPip)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                Strings.t('importDepsInstallMissing'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
    if (install != true || !mounted) return;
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
                  Strings.t('requirementsInstalling'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    var failed = 0;
    try {
      for (final entry in missing.entries) {
        final result = await service.dependencies.install(
          scriptId: entry.key.id,
          packageDir: entry.key.packageDir,
          runtime: runtime,
          entries: entry.value,
        );
        if (!result.success) failed++;
      }
    } finally {
      if (mounted) rootNavigator.pop();
    }
    if (!mounted) return;
    _showGeneralSnack(
      failed == 0
          ? Strings.t('requirementsInstallSuccess')
          : Strings.tn('restoreDepsSomeFailed', {'n': '$failed'}),
      error: failed != 0,
    );
  }

  Future<void> _clearData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          Strings.t('confirmClear'),
          style: const TextStyle(fontSize: 13),
        ),
        content: Text(
          Strings.t('confirmClearMsg'),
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
              Strings.t('confirm'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await AppDataService.clearAll(preserve: const {'scripts/python'});
      await widget.scriptService.ensureLayoutDirs();
      await widget.scriptService.ensureRuntimeFiles();
      await widget.scriptService.runtimes.selectAuto();
      await widget.scriptService.runtimes.refreshManaged();
      await widget.scriptService.reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.t('dataCleared')),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.tn('clearFailed', {'error': '$e'})),
            backgroundColor: Colors.red,
          ),
        );
      }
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
}
