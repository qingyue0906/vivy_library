part of 'settings_page.dart';

extension _SettingsPageTheme on _SettingsPageState {
  Widget _buildThemeTab() {
    final cs = Theme.of(context).colorScheme;
    final hasBg = _bgSettings.path != null;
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
                  _sectionHeader(Strings.t('themeSection')),
                  const SizedBox(height: 4),
                  _buildThemeOption(
                    Strings.t('followSystem'),
                    ThemeMode.system,
                  ),
                  _buildThemeOption(Strings.t('light'), ThemeMode.light),
                  _buildThemeOption(Strings.t('dark'), ThemeMode.dark),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _sectionCard(child: _buildAccentSection()),
            const SizedBox(height: 16),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader(Strings.t('customBg')),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickBackgroundImage,
                        icon: const Icon(Icons.image, size: 16),
                        label: Text(
                          Strings.t('selectBg'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (hasBg) ...[
                        OutlinedButton.icon(
                          onPressed: _clearBackground,
                          icon: Icon(
                            Icons.delete_outline,
                            size: 16,
                            color: Colors.red.shade700,
                          ),
                          label: Text(
                            Strings.t('clearBg'),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.red.shade700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (hasBg) ...[
                    const SizedBox(height: 4),
                    Text(
                      _bgSettings.path!.replaceAll('\\', '/').split('/').last,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    Strings.t('panelOpacity'),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  _buildOpacitySlider(
                    Strings.t('leftPanel'),
                    _bgSettings.leftOpacity,
                    hasBg,
                    (v) {
                      _updateBackgroundSettings(
                        _bgSettings.copyWith(leftOpacity: v),
                      );
                    },
                  ),
                  _buildOpacitySlider(
                    Strings.t('middlePanel'),
                    _bgSettings.middleOpacity,
                    hasBg,
                    (v) {
                      _updateBackgroundSettings(
                        _bgSettings.copyWith(middleOpacity: v),
                      );
                    },
                  ),
                  _buildOpacitySlider(
                    Strings.t('rightPanel'),
                    _bgSettings.rightOpacity,
                    hasBg,
                    (v) {
                      _updateBackgroundSettings(
                        _bgSettings.copyWith(rightOpacity: v),
                      );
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

  Widget _buildOpacitySlider(
    String label,
    double value,
    bool enabled,
    ValueChanged<double> onChanged,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 70,
              child: Text(
                label,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  value: value,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  onChangeStart: enabled
                      ? (_) => _bgSliderPressed = true
                      : null,
                  onChangeEnd: enabled
                      ? (_) {
                          _bgSliderPressed = false;
                          _flushBgSave();
                        }
                      : null,
                  onChanged: enabled
                      ? (v) {
                          // 纯点中手柄不拖动时值不变，跳过避免无谓保存。
                          if (v == value) return;
                          onChanged(v);
                        }
                      : null,
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '${(value * 100).round()}%',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickBackgroundImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      dialogTitle: Strings.t('selectBgTitle'),
    );
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;
    _refresh(() {
      _bgSettings = _bgSettings.copyWith(path: path);
    });
    _saveBackground();
  }

  void _clearBackground() {
    _refresh(() {
      _bgSettings = _bgSettings.copyWith(clearPath: true);
    });
    _saveBackground();
  }

  /// 选择/清除背景等按钮路径：立即保存并应用，同时清掉滑杆未决状态。
  void _saveBackground() {
    _bgSaveDebounce?.cancel();
    _bgSaveDebounce = null;
    _bgHoldReschedules = 0;
    _bgSaveDirty = false;
    _bgPreviewPending = false;
    SettingsService.saveBackgroundSettings(_bgSettings);
    widget.onBackgroundChanged(_bgSettings);
  }

  void _setAccent(Color? color) {
    _refresh(() => _accentColor = color);
    SettingsService.saveAccentColor(color);
    widget.onAccentChanged(color);
  }

  Widget _buildAccentSection() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(Strings.t('accentColor')),
        const SizedBox(height: 4),
        Text(
          Strings.t('accentColorDesc'),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (labelKey, color) in _accentPresets)
              _buildAccentSwatch(
                label: Strings.t(labelKey),
                color: color,
                selected: _accentColor == color,
                onTap: () => _setAccent(color),
              ),
            _buildCustomAccentSwatch(cs),
          ],
        ),
      ],
    );
  }

  Widget _buildAccentSwatch({
    required String label,
    required Color? color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final swatch = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.primaryContainer,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black26, width: 1),
      ),
      child: color == null
          ? Icon(
              Icons.auto_awesome,
              size: 16,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            )
          : null,
    );
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 3,
            ),
          ),
          child: swatch,
        ),
      ),
    );
  }

  Widget _buildCustomAccentSwatch(ColorScheme cs) {
    final selected =
        _accentColor != null &&
        !_accentPresets.any((p) => p.$2 == _accentColor);
    return Tooltip(
      message: Strings.t('customColor'),
      child: InkWell(
        onTap: () => _openColorPicker(cs),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? cs.primary : Colors.transparent,
              width: 3,
            ),
          ),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black12, width: 1),
              // 彩色渐变环示意"自定义"。
              gradient: const SweepGradient(
                colors: [
                  Colors.red,
                  Colors.orange,
                  Colors.yellow,
                  Colors.green,
                  Colors.teal,
                  Colors.blue,
                  Colors.indigo,
                  Colors.purple,
                  Colors.red,
                ],
              ),
            ),
            child: Center(
              child: Icon(Icons.add, size: 16, color: cs.onSurface),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openColorPicker(ColorScheme cs) async {
    // 自定义色块被选中时以其作为初始值，否则回退到当前强调色或蓝。
    final initial =
        _accentColor ??
        (cs.brightness == Brightness.dark
            ? const Color(0xFF007ACC)
            : Colors.deepPurple);
    final picked = await showDialog<Color>(
      context: context,
      builder: (ctx) => _ColorPickerDialog(initialColor: initial),
    );
    if (picked != null) _setAccent(picked);
  }

  Widget _buildThemeOption(String label, ThemeMode mode) {
    final cs = Theme.of(context).colorScheme;
    final selected = _themeMode == mode;
    return InkWell(
      onTap: () {
        _refresh(() => _themeMode = mode);
        SettingsService.saveThemeMode(mode);
        widget.onThemeChanged(mode);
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
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _ColorPickerDialog extends StatefulWidget {
  final Color initialColor;
  const _ColorPickerDialog({required this.initialColor});

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late Color _pickerColor;
  final _rCtrl = TextEditingController();
  final _gCtrl = TextEditingController();
  final _bCtrl = TextEditingController();
  final _rFocus = FocusNode();
  final _gFocus = FocusNode();
  final _bFocus = FocusNode();

  int to255(double v) => (v * 255.0).round().clamp(0, 255);
  Color combine(int r, int g, int b) => Color.fromARGB(255, r, g, b);

  @override
  void initState() {
    super.initState();
    _pickerColor = widget.initialColor;
    _rCtrl.text = to255(_pickerColor.r).toString();
    _gCtrl.text = to255(_pickerColor.g).toString();
    _bCtrl.text = to255(_pickerColor.b).toString();
  }

  @override
  void dispose() {
    _rCtrl.dispose();
    _gCtrl.dispose();
    _bCtrl.dispose();
    _rFocus.dispose();
    _gFocus.dispose();
    _bFocus.dispose();
    super.dispose();
  }

  void _syncFields(Color c) {
    if (!_rFocus.hasFocus) _rCtrl.text = to255(c.r).toString();
    if (!_gFocus.hasFocus) _gCtrl.text = to255(c.g).toString();
    if (!_bFocus.hasFocus) _bCtrl.text = to255(c.b).toString();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(Strings.t('pickColor'), style: const TextStyle(fontSize: 14)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ColorPicker(
              pickerColor: _pickerColor,
              onColorChanged: (c) {
                setState(() => _pickerColor = c);
                _syncFields(c);
              },
              enableAlpha: false,
              labelTypes: const [],
              pickerAreaBorderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _rgbField(
                  'R',
                  _rCtrl,
                  _rFocus,
                  (v) => _pickerColor = combine(
                    v,
                    to255(_pickerColor.g),
                    to255(_pickerColor.b),
                  ),
                ),
                const SizedBox(width: 8),
                _rgbField(
                  'G',
                  _gCtrl,
                  _gFocus,
                  (v) => _pickerColor = combine(
                    to255(_pickerColor.r),
                    v,
                    to255(_pickerColor.b),
                  ),
                ),
                const SizedBox(width: 8),
                _rgbField(
                  'B',
                  _bCtrl,
                  _bFocus,
                  (v) => _pickerColor = combine(
                    to255(_pickerColor.r),
                    to255(_pickerColor.g),
                    v,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _pickerColor),
          child: Text(Strings.t('ok'), style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _rgbField(
    String label,
    TextEditingController ctrl,
    FocusNode focus,
    void Function(int) onValid,
  ) {
    return Expanded(
      child: Row(
        children: [
          SizedBox(
            width: 14,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: ctrl,
              focusNode: focus,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 3,
              decoration: const InputDecoration(
                isDense: true,
                counterText: '',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
              ),
              onChanged: (s) {
                final v = (int.tryParse(s) ?? 0).clamp(0, 255);
                onValid(v);
                setState(() {});
              },
            ),
          ),
        ],
      ),
    );
  }
}
