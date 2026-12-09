import 'package:flutter/material.dart';

import '../models/library_item.dart';
import '../providers/library_state.dart';
import '../services/translations.dart';
import 'smooth_scroll.dart';

/// 多选引用目标对话框：按标题/路径/类型搜索主库项目。
class ReferencePickerDialog extends StatefulWidget {
  final LibraryState state;
  final List<LibraryItem> items;
  final Set<String> excludedUuids;
  final String? excludePath;

  const ReferencePickerDialog({
    super.key,
    required this.state,
    required this.items,
    this.excludedUuids = const {},
    this.excludePath,
  });

  @override
  State<ReferencePickerDialog> createState() => _ReferencePickerDialogState();
}

class _ReferencePickerDialogState extends State<ReferencePickerDialog> {
  final _searchCtrl = TextEditingController();
  final Set<String> _selectedPaths = {};
  bool _saving = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<LibraryItem> get _candidates {
    final query = _searchCtrl.text.trim().toLowerCase();
    return widget.items.where((item) {
      if (item.path == widget.excludePath) return false;
      final uuid = item.info.uuid?.trim() ?? '';
      if (uuid.isNotEmpty && widget.excludedUuids.contains(uuid)) {
        return false;
      }
      if (query.isEmpty) return true;
      final title = item.info.title.toLowerCase();
      final folder = item.folderName.toLowerCase();
      final type = item.info.type.toLowerCase();
      final path = item.path.toLowerCase();
      final tags = item.info.tags.join(' ').toLowerCase();
      final classes = item.info.classes.join(' ').toLowerCase();
      return title.contains(query) ||
          folder.contains(query) ||
          type.contains(query) ||
          path.contains(query) ||
          tags.contains(query) ||
          classes.contains(query);
    }).toList()..sort(
      (a, b) => _titleOf(a).toLowerCase().compareTo(_titleOf(b).toLowerCase()),
    );
  }

  String _titleOf(LibraryItem item) {
    final title = item.info.title.trim();
    return title.isNotEmpty ? title : item.folderName;
  }

  Future<void> _confirm() async {
    if (_selectedPaths.isEmpty || _saving) return;
    setState(() => _saving = true);
    final uuids = <String>{};
    for (final path in _selectedPaths) {
      LibraryItem? item;
      for (final candidate in widget.items) {
        if (candidate.path == path) {
          item = candidate;
          break;
        }
      }
      if (item == null) continue;
      final existing = item.info.uuid?.trim() ?? '';
      if (existing.isNotEmpty) {
        uuids.add(existing);
        continue;
      }
      final generated = await widget.state.ensureItemUuid(item.path);
      if (generated != null && generated.isNotEmpty) uuids.add(generated);
    }
    if (!mounted) return;
    Navigator.pop(context, uuids);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final candidates = _candidates;
    return AlertDialog(
      title: Text(
        Strings.t('referencePickerTitle'),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _searchCtrl,
              style: TextStyle(fontSize: 12, color: cs.onSurface),
              decoration: InputDecoration(
                isDense: true,
                hintText: Strings.t('referenceSearchHint'),
                prefixIcon: const Icon(Icons.search, size: 16),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? Center(
                      child: Text(
                        Strings.t('referenceNoCandidates'),
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : SmoothScroll(
                      builder: (context, controller, physics) =>
                          ListView.builder(
                            controller: controller,
                            physics: physics,
                            itemCount: candidates.length,
                            itemBuilder: (context, index) {
                              final item = candidates[index];
                              final selected = _selectedPaths.contains(
                                item.path,
                              );
                              final title = _titleOf(item);
                              final type = item.info.type.trim();
                              final hasUuid =
                                  (item.info.uuid?.trim().isNotEmpty ?? false);
                              return CheckboxListTile(
                                value: selected,
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                onChanged: _saving
                                    ? null
                                    : (v) => setState(() {
                                        if (v == true) {
                                          _selectedPaths.add(item.path);
                                        } else {
                                          _selectedPaths.remove(item.path);
                                        }
                                      }),
                                title: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurface,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    if (type.isNotEmpty) type,
                                    item.path,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                secondary: hasUuid
                                    ? const SizedBox.shrink()
                                    : Tooltip(
                                        message: Strings.t(
                                          'referenceWillGenUuid',
                                        ),
                                        child: Icon(
                                          Icons.info_outline,
                                          size: 14,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                              );
                            },
                          ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: _saving || _selectedPaths.isEmpty ? null : _confirm,
          child: _saving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  Strings.tn('referenceAddCount', {
                    'n': '${_selectedPaths.length}',
                  }),
                  style: const TextStyle(fontSize: 12),
                ),
        ),
      ],
    );
  }
}
