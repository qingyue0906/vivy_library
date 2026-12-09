import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../providers/library_state.dart';
import '../services/translations.dart';
import 'reference_picker_dialog.dart';

/// 项目引用编辑器。
///
/// 正常方式：打开项目选择器多选；兼容方式：手动输入一个 UUID。
/// 数据层只保存 uuid 列表。
class ReferenceEditor extends StatefulWidget {
  final LibraryState state;
  final List<String> references;
  final ValueChanged<List<String>> onChanged;
  final String? currentItemPath;

  const ReferenceEditor({
    super.key,
    required this.state,
    required this.references,
    required this.onChanged,
    this.currentItemPath,
  });

  @override
  State<ReferenceEditor> createState() => _ReferenceEditorState();
}

class _ReferenceEditorState extends State<ReferenceEditor> {
  final _manualCtrl = TextEditingController();

  @override
  void dispose() {
    _manualCtrl.dispose();
    super.dispose();
  }

  String _labelOf(String uuid) {
    final item = widget.state.itemByUuid(uuid);
    if (item == null) return uuid;
    final title = widget.state.effectiveInfo(item).title.trim();
    return title.isNotEmpty ? title : item.folderName;
  }

  void _addReferences(Iterable<String> values) {
    final result = <String>[...widget.references];
    final seen = result.toSet();
    var changed = false;
    for (final raw in values) {
      final uuid = raw.trim();
      if (uuid.isEmpty || !seen.add(uuid)) continue;
      result.add(uuid);
      changed = true;
    }
    if (changed) widget.onChanged(result);
  }

  void _removeReference(String uuid) {
    widget.onChanged(widget.references.where((e) => e != uuid).toList());
  }

  Future<void> _openPicker() async {
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => ReferencePickerDialog(
        state: widget.state,
        items: widget.state.allItems,
        excludedUuids: widget.references.toSet(),
        excludePath: widget.currentItemPath,
      ),
    );
    if (picked != null && picked.isNotEmpty) _addReferences(picked);
  }

  void _addManual() {
    final value = _manualCtrl.text.trim();
    if (value.isEmpty) return;
    if (!Uuid.isValidUUID(fromString: value)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Strings.t('referenceUuidInvalid'))),
      );
      return;
    }
    if (widget.references.contains(value)) {
      _manualCtrl.clear();
      return;
    }
    _addReferences([value]);
    _manualCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.references.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: widget.references.map((uuid) {
              final item = widget.state.itemByUuid(uuid);
              final broken = item == null;
              final color = broken ? cs.error : cs.primary;
              final shortUuid = uuid.length > 8 ? uuid.substring(0, 8) : uuid;
              return InputChip(
                label: Text(
                  broken
                      ? '${Strings.t('referenceBroken')} ($shortUuid)'
                      : _labelOf(uuid),
                  style: TextStyle(fontSize: 11, color: color),
                ),
                avatar: Icon(
                  broken ? Icons.link_off : Icons.link,
                  size: 13,
                  color: color,
                ),
                backgroundColor: color.withValues(alpha: 0.12),
                deleteIcon: Icon(Icons.close, size: 14, color: color),
                onDeleted: () => _removeReference(uuid),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                labelPadding: const EdgeInsets.only(left: 4, right: 2),
              );
            }).toList(),
          ),
        if (widget.references.isNotEmpty) const SizedBox(height: 6),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _openPicker,
              icon: const Icon(Icons.add_link, size: 14),
              label: Text(
                Strings.t('addReference'),
                style: const TextStyle(fontSize: 11),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _manualCtrl,
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurface,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: Strings.t('manualUuidHint'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onSubmitted: (_) => _addManual(),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: Strings.t('addReference'),
              icon: const Icon(Icons.add_circle_outline, size: 18),
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: _addManual,
            ),
          ],
        ),
      ],
    );
  }
}
