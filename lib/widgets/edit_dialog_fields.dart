part of 'edit_dialog.dart';

extension _EditDialogFields on _EditDialogState {
  Widget _buildAutoField({
    required String label,
    required TextEditingController controller,
    required List<String> options,
    bool isBatch = false,
    bool checked = false,
    ValueChanged<bool>? onCheckedChanged,
    String? id,
  }) {
    final cs = Theme.of(context).colorScheme;

    final content = Autocomplete<String>(
      initialValue: TextEditingValue(text: controller.text),
      optionsBuilder: (textEditingValue) {
        final text = textEditingValue.text.toLowerCase();
        if (text.isEmpty) return options;
        return options.where((o) => o.toLowerCase().contains(text));
      },
      onSelected: (selection) {
        controller.text = selection;
        controller.selection = TextSelection.collapsed(
          offset: selection.length,
        );
      },
      fieldViewBuilder: (context, acController, focusNode, onSubmitted) {
        return TextField(
          controller: acController,
          focusNode: focusNode,
          style: TextStyle(fontSize: 12, color: cs.onSurface),
          onChanged: (v) => controller.text = v,
          decoration: _inputDecoration(),
        );
      },
      optionsViewBuilder: (context, onSelected, opts) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            color: cs.surface,
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: (opts.length * 32).clamp(0, 160).toDouble(),
              child: SmoothScroll(
                builder: (context, scrollController, physics) =>
                    ListView.builder(
                      controller: scrollController,
                      physics: physics,
                      padding: EdgeInsets.zero,
                      itemCount: opts.length,
                      itemBuilder: (context, index) {
                        final option = opts.elementAt(index);
                        return InkWell(
                          onTap: () => onSelected(option),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              option,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
              ),
            ),
          ),
        );
      },
    );

    if (isBatch) {
      return _buildCheckableField(label, checked, content, id: id);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
        content,
      ],
    );
  }

  Widget _buildCheckableField(
    String label,
    bool checked,
    Widget child, {
    String? id,
  }) {
    final cs = Theme.of(context).colorScheme;
    final showLabel = label.isNotEmpty && id != _kRating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLabel)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 24,
              height: 32,
              child: Checkbox(
                value: checked,
                onChanged: (v) => _refresh(() {
                  if (id == _kDesc) {
                    _cbDesc = v ?? false;
                  } else if (id == _kCreator) {
                    _cbCreator = v ?? false;
                  } else if (id == _kRating) {
                    _cbRating = v ?? false;
                  } else if (id == _kType) {
                    _cbType = v ?? false;
                  } else if (id == _kContentRating) {
                    _cbContentRating = v ?? false;
                  } else if (id == _kDefine) {
                    _cbDefine = v ?? false;
                  } else if (id == _kPreview) {
                    _cbPreview = v ?? false;
                  } else if (id == _kStar) {
                    _cbStar = v ?? false;
                  }
                }),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ],
    );
  }

  Widget _buildRowFields(Widget left, Widget right) {
    return Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: 10),
        Expanded(child: right),
      ],
    );
  }

  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
        TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: TextStyle(fontSize: 12, color: cs.onSurface),
          decoration: _inputDecoration(),
        ),
      ],
    );
  }

  Widget _buildChipSection({
    required bool isClass,
    required String label,
    required List<String> values,
    required bool showInput,
    required List<String> suggestions,
    required TextEditingController inputCtrl,
    required ValueChanged<List<String>> onChanged,
    required ValueChanged<bool> onShowInputChanged,
    bool isBatch = false,
    bool checked = false,
    ValueChanged<bool>? onCheckedChanged,
    String mode = 'overwrite',
    ValueChanged<String>? onModeChanged,
  }) {
    final cs = Theme.of(context).colorScheme;

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...values.map(
              (v) => Chip(
                label: Text(
                  v,
                  style: TextStyle(fontSize: 11, color: cs.onSurface),
                ),
                deleteIcon: Icon(
                  Icons.close,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
                onDeleted: () =>
                    onChanged(values.where((x) => x != v).toList()),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                labelPadding: const EdgeInsets.only(left: 4, right: 2),
              ),
            ),
            if (showInput)
              _buildInlineChipInput(
                controller: inputCtrl,
                suggestions: suggestions,
                currentValues: values,
                onAdd: (v) {
                  final parts = v
                      .split(',')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList();
                  final newValues = List<String>.from(values);
                  var added = false;
                  for (final part in parts) {
                    if (!newValues.contains(part)) {
                      newValues.add(part);
                      added = true;
                    }
                  }
                  if (added) onChanged(newValues);
                  inputCtrl.clear();
                  onShowInputChanged(false);
                },
                onCancel: () {
                  inputCtrl.clear();
                  onShowInputChanged(false);
                },
              ),
            if (!showInput)
              ActionChip(
                avatar: Icon(Icons.add, size: 14, color: cs.primary),
                label: Text(
                  Strings.t('add'),
                  style: TextStyle(fontSize: 11, color: cs.primary),
                ),
                onPressed: () => onShowInputChanged(true),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
          ],
        ),
      ],
    );

    if (!isBatch) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
          content,
        ],
      );
    }

    // 批量模式
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 24,
              height: 32,
              child: Checkbox(
                value: checked,
                onChanged: (v) => _refresh(() {
                  if (isClass) {
                    _cbClass = v ?? false;
                  } else {
                    _cbTags = v ?? false;
                  }
                }),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Expanded(child: content),
          ],
        ),
        if (checked) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: _buildModeRadios(mode, (v) {
              _refresh(() {
                if (isClass) {
                  _classMode = v;
                } else {
                  _tagsMode = v;
                }
              });
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildInlineChipInput({
    required TextEditingController controller,
    required List<String> suggestions,
    required List<String> currentValues,
    required ValueChanged<String> onAdd,
    required VoidCallback onCancel,
  }) {
    final cs = Theme.of(context).colorScheme;

    return Autocomplete<String>(
      optionsBuilder: (textEditingValue) {
        final text = textEditingValue.text.toLowerCase();
        if (text.isEmpty) {
          return suggestions.where((s) => !currentValues.contains(s));
        }
        return suggestions.where(
          (s) => !currentValues.contains(s) && s.toLowerCase().contains(text),
        );
      },
      onSelected: (selection) {
        onAdd(selection);
      },
      fieldViewBuilder: (context, acController, focusNode, onSubmitted) {
        return Container(
          width: 140,
          height: 28,
          alignment: Alignment.centerLeft,
          child: TextField(
            controller: acController,
            focusNode: focusNode,
            autofocus: true,
            style: TextStyle(fontSize: 11, color: cs.onSurface),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              hintText: Strings.t('inputPlaceholder'),
              hintStyle: TextStyle(
                fontSize: 11,
                color: cs.onSurfaceVariant.withValues(alpha: 0.5),
              ),
              suffixIcon: IconButton(
                icon: Icon(Icons.check, size: 14, color: cs.primary),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                onPressed: () {
                  final text = acController.text.trim();
                  if (text.isNotEmpty) {
                    onAdd(text);
                  } else {
                    onCancel();
                  }
                },
              ),
            ),
            onSubmitted: (value) {
              final text = value.trim();
              if (text.isNotEmpty) {
                onAdd(text);
              }
            },
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, opts) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            color: cs.surface,
            elevation: 4,
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: (opts.length * 28).clamp(0, 140).toDouble(),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: opts.length,
                itemBuilder: (context, index) {
                  final option = opts.elementAt(index);
                  return InkWell(
                    onTap: () => onSelected(option),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        option,
                        style: TextStyle(fontSize: 11, color: cs.onSurface),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRatingSlider() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          Strings.tn('ratingValue', {'n': (_rating / 2).toStringAsFixed(1)}),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 32,
          child: Slider(
            value: _rating.toDouble(),
            min: 0,
            max: 10,
            divisions: 10,
            onChanged: (v) => _refresh(() => _rating = v.round()),
          ),
        ),
      ],
    );
  }

  Widget _buildAdvancedToggle() {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _refresh(() => _showAdvanced = !_showAdvanced),
        icon: Icon(
          _showAdvanced ? Icons.expand_less : Icons.chevron_right,
          size: 18,
        ),
        label: Text(
          Strings.t('advanced'),
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }

  Widget _buildDefineField(bool isBatch) {
    final cs = Theme.of(context).colorScheme;
    final content = DropdownButtonFormField<String>(
      initialValue: _define,
      isDense: true,
      style: TextStyle(fontSize: 12, color: cs.onSurface),
      decoration: _inputDecoration(),
      items: [
        DropdownMenuItem(value: 'item', child: Text(Strings.t('defineItem'))),
        DropdownMenuItem(value: 'dir', child: Text(Strings.t('defineDir'))),
        DropdownMenuItem(value: 'hide', child: Text(Strings.t('defineHide'))),
      ],
      onChanged: (v) => _refresh(() => _define = v ?? 'item'),
    );
    if (isBatch) {
      return _buildCheckableField(
        Strings.t('define'),
        _cbDefine,
        content,
        id: _kDefine,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            Strings.t('define'),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        content,
      ],
    );
  }

  Widget _buildPreviewField(bool isBatch) {
    if (isBatch) {
      return _buildCheckableField(
        Strings.t('preview'),
        _cbPreview,
        _buildField('', _previewCtrl),
        id: _kPreview,
      );
    }
    return _buildField(Strings.t('previewHint'), _previewCtrl);
  }

  Widget _buildStarField(bool isBatch) {
    final cs = Theme.of(context).colorScheme;
    final content = Align(
      alignment: Alignment.centerLeft,
      child: Transform.scale(
        scale: 0.75,
        child: Switch(
          value: _star,
          onChanged: (v) => _refresh(() => _star = v),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
    if (isBatch) {
      return _buildCheckableField(
        Strings.t('star'),
        _cbStar,
        content,
        id: _kStar,
      );
    }
    return Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(
            Strings.t('star'),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildReferenceSection() {
    // 引用只用于项目；文件夹的 references 不在详情面板展示。
    if (widget.folderTargets.isNotEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    if (!widget.isBatch) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              Strings.t('referenceSection'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
          ReferenceEditor(
            state: widget.state,
            references: _references,
            currentItemPath: widget.folderTargets.isEmpty
                ? widget.targets.first.path
                : null,
            onChanged: (list) => _refresh(() => _references = list),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 24,
              height: 32,
              child: Checkbox(
                value: _cbReferences,
                onChanged: (v) => _refresh(() => _cbReferences = v ?? false),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Expanded(
              child: Text(
                Strings.t('referenceSection'),
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (_cbReferences) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: _buildModeRadios(
              _referenceMode,
              (v) => _refresh(() => _referenceMode = v),
            ),
          ),
          const SizedBox(height: 4),
          ReferenceEditor(
            state: widget.state,
            references: _references,
            currentItemPath: widget.folderTargets.isEmpty
                ? widget.targets.first.path
                : null,
            onChanged: (list) => _refresh(() => _references = list),
          ),
        ],
      ],
    );
  }

  Widget _buildModeRadios(String currentMode, ValueChanged<String> onChanged) {
    return Row(
      children: [
        _buildRadio(
          Strings.t('overwrite'),
          'overwrite',
          currentMode,
          onChanged,
        ),
        const SizedBox(width: 8),
        _buildRadio(Strings.t('append'), 'append', currentMode, onChanged),
        const SizedBox(width: 8),
        _buildRadio(Strings.t('remove'), 'remove', currentMode, onChanged),
      ],
    );
  }

  Widget _buildRadio(
    String label,
    String value,
    String currentMode,
    ValueChanged<String> onChanged,
  ) {
    final cs = Theme.of(context).colorScheme;
    final selected = currentMode == value;
    return InkWell(
      onTap: () => onChanged(value),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? cs.primaryContainer.withValues(alpha: 0.4)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: selected ? cs.primary : cs.outlineVariant),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: selected ? cs.primary : cs.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration() {
    final cs = Theme.of(context).colorScheme;
    return InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
    );
  }
}
