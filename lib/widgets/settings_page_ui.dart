part of 'settings_page.dart';

extension _SettingsPageUi on _SettingsPageState {
  Widget _buildUiTab() {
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
                  _sectionHeader(Strings.t('gridSettings')),
                  const SizedBox(height: 12),
                  _buildSliderField(
                    Strings.t('minCardWidth'),
                    _gridSettings.minCardWidth,
                    80,
                    300,
                    (v) => _updateGridSettingsOnSlider(
                      _gridSettings.copyWith(minCardWidth: v),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildSliderField(
                    Strings.t('maxCardWidth'),
                    _gridSettings.maxCardWidth,
                    120,
                    400,
                    (v) => _updateGridSettingsOnSlider(
                      _gridSettings.copyWith(maxCardWidth: v),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildAspectRatioSelector(),
                  const SizedBox(height: 16),
                  _buildItemsPerRowFields(),
                  const SizedBox(height: 16),
                  _buildCompactLevelSlider(),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('dateGrouping')),
                  const SizedBox(height: 12),
                  _buildSwitchRow(
                    labelKey: 'mergeDateGroups',
                    hintKey: 'mergeDateGroupsHint',
                    value: _mergeDateGroups,
                    onChanged: (v) {
                      _refresh(() => _mergeDateGroups = v);
                      widget.onMergeDateGroupsChanged(v);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('gifDisplayMode')),
                  const SizedBox(height: 12),
                  _buildGifModeSelector(
                    Strings.t('cardGifMode'),
                    _gridSettings.cardGifMode,
                    (v) => _updateGridSettings(
                      _gridSettings.copyWith(cardGifMode: v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildGifModeSelector(
                    Strings.t('fileGifMode'),
                    _gridSettings.fileGifMode,
                    (v) => _updateGridSettings(
                      _gridSettings.copyWith(fileGifMode: v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('r18PreviewSection')),
                  const SizedBox(height: 4),
                  Text(
                    Strings.t('r18PreviewHint'),
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildR18UnlockModeSelector(),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('panelAndTab')),
                  const SizedBox(height: 12),
                  _buildSwitchRow(
                    labelKey: 'showBottomFilePanel',
                    hintKey: 'showBottomFilePanelHint',
                    value: _gridSettings.showBottomFilePanel,
                    onChanged: (v) => _updateGridSettings(
                      _gridSettings.copyWith(showBottomFilePanel: v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildSwitchRow(
                    labelKey: 'keepDetailTabOnSelection',
                    hintKey: 'keepDetailTabOnSelectionHint',
                    value: _gridSettings.keepDetailTabOnSelection,
                    onChanged: (v) => _updateGridSettings(
                      _gridSettings.copyWith(keepDetailTabOnSelection: v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildSwitchRow(
                    labelKey: 'dragSelectQuickSwitch',
                    hintKey: 'dragSelectQuickSwitchHint',
                    value: _gridSettings.dragSelectQuickSwitch,
                    onChanged: (v) => _updateGridSettings(
                      _gridSettings.copyWith(dragSelectQuickSwitch: v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('playlistSection')),
                  const SizedBox(height: 12),
                  _buildSwitchRow(
                    labelKey: 'collapseSingleFileFolders',
                    hintKey: 'collapseSingleFileFoldersHint',
                    value: _collapseSingleFolders,
                    onChanged: (v) {
                      _refresh(() => _collapseSingleFolders = v);
                      SettingsService.saveCollapseSingleFileFolders(v);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchRow({
    required String labelKey,
    required String hintKey,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(Strings.t(labelKey), style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                Strings.t(hintKey),
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Transform.scale(
          scale: 0.75,
          child: Switch(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  Widget _buildCompactLevelSlider() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              Strings.t('compactLevel'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            Text(
              '${(_gridSettings.compactLevel * 100).round()}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: (_gridSettings.compactLevel * 100).clamp(85.0, 125.0),
            min: 85,
            max: 125,
            divisions: 8,
            onChangeStart: (_) => _gridSliderPressed = true,
            onChangeEnd: (_) {
              _gridSliderPressed = false;
              _flushGridSave();
            },
            onChanged: (v) {
              // 纯点中手柄不拖动时值不变，跳过避免无谓保存
              // （compactLevel 经 /100 往返，用误差容差比较）。
              if ((v - _gridSettings.compactLevel * 100).abs() < 0.001) {
                return;
              }
              _updateGridSettingsOnSlider(
                _gridSettings.copyWith(compactLevel: v / 100),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildGifModeSelector(
    String label,
    GifDisplayMode current,
    ValueChanged<GifDisplayMode> onChanged,
  ) {
    final labels = {
      GifDisplayMode.unlimited: Strings.t('gifUnlimited'),
      GifDisplayMode.hover: Strings.t('gifHover'),
      GifDisplayMode.static: Strings.t('gifStatic'),
    };
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: DropdownButton<GifDisplayMode>(
              value: current,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: TextStyle(fontSize: 12, color: cs.onSurface),
              items: GifDisplayMode.values
                  .map(
                    (mode) => DropdownMenuItem(
                      value: mode,
                      child: Text(
                        labels[mode]!,
                        style: TextStyle(fontSize: 12, color: cs.onSurface),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildR18UnlockModeSelector() {
    final labels = {
      R18UnlockMode.always: Strings.t('r18UnlockAlways'),
      R18UnlockMode.hover: Strings.t('r18UnlockHover'),
      R18UnlockMode.click: Strings.t('r18UnlockClick'),
    };
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 90,
          child: Text(
            Strings.t('r18UnlockMode'),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: DropdownButton<R18UnlockMode>(
              value: _gridSettings.r18UnlockMode,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: TextStyle(fontSize: 12, color: cs.onSurface),
              items: R18UnlockMode.values
                  .map(
                    (mode) => DropdownMenuItem(
                      value: mode,
                      child: Text(
                        labels[mode]!,
                        style: TextStyle(fontSize: 12, color: cs.onSurface),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  _updateGridSettings(_gridSettings.copyWith(r18UnlockMode: v));
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSliderField(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label: ${value.toInt()}px',
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: ((max - min) / 10).round(),
          onChangeStart: (_) => _gridSliderPressed = true,
          onChangeEnd: (_) {
            _gridSliderPressed = false;
            _flushGridSave();
          },
          onChanged: (v) {
            // 纯点中手柄不拖动时值不变，跳过避免无谓保存。
            if (v == value) return;
            onChanged(v);
          },
        ),
      ],
    );
  }

  Widget _buildAspectRatioSelector() {
    final cs = Theme.of(context).colorScheme;
    const ratios = ['1:1', '4:3', '3:2', '16:9'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          Strings.t('aspectRatio'),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Row(
          children: ratios.map((r) {
            final selected = _gridSettings.aspectRatio == r;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(r, style: const TextStyle(fontSize: 11)),
                selected: selected,
                onSelected: (_) =>
                    _updateGridSettings(_gridSettings.copyWith(aspectRatio: r)),
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  /// 每行固定数量 / 每行最少数量 / 每行最多数量 三个数字输入框并排。
  /// 最少/最多只在自动模式（固定数量=0）生效，固定模式时置灰禁用。
  Widget _buildItemsPerRowFields() {
    final enabled = _gridSettings.itemsPerRow == 0;
    _syncNumberFields();
    return Wrap(
      spacing: 20,
      runSpacing: 12,
      children: [
        _buildNumberField(
          label: Strings.t('itemsPerRow'),
          controller: _itemsPerRowCtrl,
          enabled: true,
          onChanged: (n) => _updateGridSettings(
            _gridSettings.copyWith(itemsPerRow: n.clamp(0, 20)),
          ),
        ),
        _buildNumberField(
          label: Strings.t('itemsPerRowMin'),
          controller: _minItemsPerRowCtrl,
          enabled: enabled,
          onChanged: (n) {
            final min = n.clamp(1, 999);
            // 最少输入越过最多时自动抬高最多，保证 min <= max
            final max = min > _gridSettings.maxItemsPerRow
                ? min
                : _gridSettings.maxItemsPerRow;
            _updateGridSettings(
              _gridSettings.copyWith(minItemsPerRow: min, maxItemsPerRow: max),
            );
          },
        ),
        _buildNumberField(
          label: Strings.t('itemsPerRowMax'),
          controller: _maxItemsPerRowCtrl,
          enabled: enabled,
          onChanged: (n) => _updateGridSettings(
            _gridSettings.copyWith(maxItemsPerRow: n.clamp(1, 12)),
          ),
        ),
      ],
    );
  }

  /// 数字输入框：灰色小标签 + 数字文本框（与"每行固定数量"同款样式）。
  Widget _buildNumberField({
    required String label,
    required TextEditingController controller,
    required bool enabled,
    required ValueChanged<int> onChanged,
  }) {
    final labelColor = enabled
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : Theme.of(context).disabledColor;
    return Row(
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: labelColor)),
        const SizedBox(width: 8),
        SizedBox(
          width: 60,
          child: TextField(
            keyboardType: TextInputType.number,
            enabled: enabled,
            controller: controller,
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onChanged: (v) {
              // 空输入/非法输入保持原值
              final n = int.tryParse(v);
              if (n != null) onChanged(n);
            },
          ),
        ),
      ],
    );
  }
}
