part of 'create_item_dialog.dart';

extension _CreateItemDialogFields on _CreateItemDialogState {
  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
    bool isError = false,
  }) {
    final cs = Theme.of(context).colorScheme;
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
        TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: const TextStyle(fontSize: 11),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(
                color: isError ? cs.error : cs.outlineVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAutoField(
    String label,
    TextEditingController controller,
    List<String> options,
  ) {
    final cs = Theme.of(context).colorScheme;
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
        Autocomplete<String>(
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
              style: const TextStyle(fontSize: 11),
              onChanged: (v) => controller.text = v,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onSubmitted: (_) => onSubmitted(),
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
                                    fontSize: 11,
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
        ),
      ],
    );
  }

  Widget _buildRowFields(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Expanded(child: right),
      ],
    );
  }

  Widget _buildRatingSlider(BuildContext context, double c, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 2 * c),
          child: Text(
            '${Strings.t("rating")}: ${_rating / 2} / 5',
            style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
          ),
        ),
        Slider(
          value: _rating.toDouble(),
          min: 0,
          max: 10,
          divisions: 10,
          onChanged: (v) => _refresh(() => _rating = v.round()),
        ),
      ],
    );
  }

  Widget _buildChipSection({
    required String label,
    required List<String> values,
    required bool showInput,
    required TextEditingController inputCtrl,
    required List<String> suggestions,
    required ValueChanged<List<String>> onChanged,
    required ValueChanged<bool> onShowInputChanged,
  }) {
    final cs = Theme.of(context).colorScheme;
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
      onSelected: (selection) => onAdd(selection),
      fieldViewBuilder: (context, acController, focusNode, onSubmitted) {
        return Container(
          width: 140,
          height: 28,
          alignment: Alignment.centerLeft,
          child: TextField(
            controller: acController,
            focusNode: focusNode,
            autofocus: true,
            style: const TextStyle(fontSize: 11),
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
              if (text.isNotEmpty) onAdd(text);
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

  Widget _buildStarField(BuildContext context, double c, ColorScheme cs) {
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

  Widget _buildAdvancedToggle(BuildContext context, ColorScheme cs) {
    return InkWell(
      onTap: () => _refresh(() => _showAdvanced = !_showAdvanced),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              _showAdvanced ? Icons.expand_less : Icons.expand_more,
              size: 14,
              color: cs.onSurfaceVariant,
            ),
            SizedBox(width: 4),
            Text(
              Strings.t('advanced'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDefineField(BuildContext context, ColorScheme cs) {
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
        DropdownButtonFormField<String>(
          initialValue: _define,
          items: ['item', 'dir', 'hide']
              .map(
                (v) => DropdownMenuItem(
                  value: v,
                  child: Text(v, style: const TextStyle(fontSize: 11)),
                ),
              )
              .toList(),
          onChanged: (v) => _refresh(() => _define = v ?? 'item'),
          isDense: true,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
          ),
        ),
      ],
    );
  }

  Widget _buildReferenceSection(
    BuildContext context,
    double c,
    ColorScheme cs,
  ) {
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
          onChanged: (list) => _refresh(() => _references = list),
        ),
      ],
    );
  }
}
