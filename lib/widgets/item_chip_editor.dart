import 'package:flutter/material.dart';

import '../services/translations.dart';

/// 项目编辑/创建对话框共用的 chip 编辑区。
///
/// 只负责 chip 列表 + 输入框 + “添加”按钮；标签、批量勾选框等由调用方组合。
class ItemChipWrap extends StatelessWidget {
  final List<String> values;
  final bool showInput;
  final List<String> suggestions;
  final TextEditingController inputCtrl;
  final ValueChanged<List<String>> onChanged;
  final ValueChanged<bool> onShowInputChanged;

  const ItemChipWrap({
    super.key,
    required this.values,
    required this.showInput,
    required this.suggestions,
    required this.inputCtrl,
    required this.onChanged,
    required this.onShowInputChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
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
              ItemInlineChipInput(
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
}

/// chip 行内的自动补全输入框。
class ItemInlineChipInput extends StatelessWidget {
  final TextEditingController controller;
  final List<String> suggestions;
  final List<String> currentValues;
  final ValueChanged<String> onAdd;
  final VoidCallback onCancel;

  const ItemInlineChipInput({
    super.key,
    required this.controller,
    required this.suggestions,
    required this.currentValues,
    required this.onAdd,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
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
}
