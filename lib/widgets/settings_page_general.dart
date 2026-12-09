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
        'version': '0.1.0',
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

      final scriptsMeta = widget.scriptService.scripts
          .map((s) => s.toJson())
          .toList();
      final scriptsBytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(scriptsMeta),
      );
      archive.addFile(
        ArchiveFile('scripts.json', scriptsBytes.length, scriptsBytes),
      );

      final scriptsDir = _resolveScriptsDir();
      final scriptsFolder = Directory(scriptsDir);
      if (await scriptsFolder.exists()) {
        await for (final f in scriptsFolder.list()) {
          if (f is File && f.path.endsWith('.py')) {
            final bytes = await f.readAsBytes();
            final name = _basename(f.path);
            archive.addFile(ArchiveFile('scripts/$name', bytes.length, bytes));
          }
        }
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(Strings.t('fileNotExist')),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }

      final zipBytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);

      String? dataJson;
      String? scriptsMetaJson;
      for (final entry in archive) {
        if (entry.isFile) {
          if (entry.name == 'settings.json') {
            dataJson = utf8.decode(entry.content);
          } else if (entry.name == 'scripts.json') {
            scriptsMetaJson = utf8.decode(entry.content);
          }
        }
      }

      if (dataJson == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(Strings.t('invalidImportFile')),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      final data = jsonDecode(dataJson) as Map;
      if (data['settings'] != null) {
        final importedSettings = data['settings'] as Map<String, dynamic>;
        await AppDataService.saveSettings(importedSettings);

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

      if (scriptsMetaJson != null) {
        final scriptsList = (jsonDecode(scriptsMetaJson) as List)
            .map((e) => ScriptEntry.fromJson(e as Map<String, dynamic>))
            .toList();
        final scriptsDirPath = _resolveScriptsDir();
        await Directory(scriptsDirPath).create(recursive: true);
        for (final entry in archive) {
          if (entry.isFile && entry.name.startsWith('scripts/')) {
            final fileName = entry.name.substring('scripts/'.length);
            if (fileName.isNotEmpty) {
              await File(
                '$scriptsDirPath/$fileName',
              ).writeAsBytes(entry.content);
            }
          }
        }
        await widget.scriptService.replaceAllScripts(scriptsList);
      }

      if (mounted) _refresh(() {});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.t('dataImported')),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.tn('importFailed', {'error': '$e'})),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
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
      await AppDataService.clearAll();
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
}
