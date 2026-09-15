import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/source_service.dart';
import '../services/translations.dart';
import 'smooth_scroll.dart';
import 'source_binding_picker_dialog.dart';

/// 来源条目编辑对话框：编辑 [entry] 的副本，确认后以 Navigator.pop 返回
/// 新的 [SourceEntry]（由调用方负责持久化）。
///
/// 附件"添加"会立即把外部文件复制进 `.source/files/`（导入即落盘）；
/// 即使最终取消编辑，文件也会留在 files/ 下（管理页的附件区按磁盘扫描，
/// 孤儿文件同样可见、可删）。
class SourceEditDialog extends StatefulWidget {
  final String itemPath;
  final SourceEntry entry;
  final bool isNew;

  const SourceEditDialog({
    super.key,
    required this.itemPath,
    required this.entry,
    required this.isNew,
  });

  @override
  State<SourceEditDialog> createState() => _SourceEditDialogState();
}

class _SourceEditDialogState extends State<SourceEditDialog> {
  late final TextEditingController _platformCtrl;
  late final TextEditingController _downloadCtrl;
  late final TextEditingController _processingCtrl;
  late final TextEditingController _noteCtrl;
  late List<String> _files;
  late List<String> _attachments;

  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _platformCtrl = TextEditingController(text: widget.entry.platformUrl);
    _downloadCtrl = TextEditingController(text: widget.entry.downloadUrl);
    _processingCtrl = TextEditingController(text: widget.entry.processing);
    _noteCtrl = TextEditingController(text: widget.entry.note);
    _files = List.of(widget.entry.files);
    _attachments = List.of(widget.entry.attachments);
  }

  @override
  void dispose() {
    _platformCtrl.dispose();
    _downloadCtrl.dispose();
    _processingCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Text(
        widget.isNew ? Strings.t('srcAddTitle') : Strings.t('srcEditTitle'),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 460,
        child: SmoothScroll(
          builder: (context, controller, physics) => SingleChildScrollView(
            controller: controller,
            physics: physics,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildBindingSection(),
                const SizedBox(height: 8),
                _buildField(Strings.t('srcPlatformUrl'), _platformCtrl),
                const SizedBox(height: 8),
                _buildField(
                  Strings.t('srcDownloadUrl'),
                  _downloadCtrl,
                  maxLines: 3,
                  hint: Strings.t('srcDownloadUrlHint'),
                ),
                const SizedBox(height: 8),
                _buildField(
                  Strings.t('srcProcessing'),
                  _processingCtrl,
                  maxLines: 3,
                  hint: Strings.t('srcProcessingHint'),
                ),
                const SizedBox(height: 8),
                _buildField(Strings.t('srcNote'), _noteCtrl, maxLines: 2),
                const SizedBox(height: 8),
                _buildField(Strings.t('srcAttachments'), null,
                    readOnlyList: true),
                const SizedBox(height: 4),
                _buildChipList(
                  values: _attachments,
                  emptyText: Strings.t('srcNoAttachment'),
                  onRemoved: (v) => setState(() => _attachments.remove(v)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isImporting ? null : _addAttachments,
                      icon: _isImporting
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.attach_file, size: 14),
                      label: Text(
                        Strings.t('srcAddAttachment'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(Strings.t('cancel'), style: const TextStyle(fontSize: 12)),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(Strings.t('save'), style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  /// 「关联文件」区块：可增删。关联项既可以是文件也可以是文件夹
  /// （文件夹代表"包含它的全部子文件"），因此文案与图标都按"路径"处理。
  Widget _buildBindingSection() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              Strings.t('srcFiles'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _pickBindings,
              icon: const Icon(Icons.add, size: 13),
              label: Text(
                Strings.t('srcAddBinding'),
                style: const TextStyle(fontSize: 11),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: const Size(0, 26),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _buildChipList(
          values: _files,
          emptyText: Strings.t('srcNoFileChip'),
          onRemoved: (v) => setState(() => _files.remove(v)),
          dirAware: true,
        ),
      ],
    );
  }

  /// 打开项目文件树勾选对话框。确认后把结果整体替换（对话框已预勾选
  /// 现有项，用户增删后返回的就是最终集合）。
  Future<void> _pickBindings() async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (_) => SourceBindingPickerDialog(
        itemPath: widget.itemPath,
        selected: _files,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _files
        ..clear()
        ..addAll(result);
    });
  }

  Widget _buildField(
    String label,
    TextEditingController? ctrl, {
    int maxLines = 1,
    String? hint,
    bool readOnlyList = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    if (readOnlyList || ctrl == null) {
      return Text(
        label,
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child:
                Text(label, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          ),
        TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: TextStyle(fontSize: 12, color: cs.onSurface),
          decoration: InputDecoration(
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            hintText: hint,
            hintStyle:
                TextStyle(fontSize: 11, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
          ),
        ),
      ],
    );
  }

  /// chips 列表（关联文件 / 附件共用）：chip 右侧小 × 移除。
  ///
  /// [dirAware] 为 true 时（关联文件用），对**看起来像目录**的路径加文件夹
  /// 图标 —— 关联项可能是文件夹，用户需要一眼区分。
  Widget _buildChipList({
    required List<String> values,
    required String emptyText,
    required ValueChanged<String> onRemoved,
    bool dirAware = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    if (values.isEmpty) {
      return Text(
        emptyText,
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final v in values)
          InputChip(
            avatar: dirAware && _looksLikeDir(v)
                ? Icon(Icons.folder,
                    size: 13, color: cs.primary.withValues(alpha: 0.8))
                : null,
            label: Text(
              v,
              style: const TextStyle(fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            deleteIcon: Icon(Icons.close, size: 13, color: cs.onSurfaceVariant),
            onDeleted: () => onRemoved(v),
          ),
      ],
    );
  }

  /// 推断项目内相对路径是否指向目录。
  ///
  /// 关联项本身只是字符串，没有 isDir 标记，因此用文件系统实际判断；
  /// 目录已不存在时退化为"没有扩展名即认为是目录"，保证 chip 上的图标
  /// 在源文件被移动后仍然合理。
  bool _looksLikeDir(String rel) {
    try {
      final abs = SourceService.resolveAbs(widget.itemPath, rel);
      final type = FileSystemEntity.typeSync(abs);
      if (type == FileSystemEntityType.directory) return true;
      if (type == FileSystemEntityType.file) return false;
    } catch (_) {}
    final name = rel.split('/').last;
    return !name.contains('.');
  }

  Future<void> _addAttachments() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    final paths = result.paths.whereType<String>().toList();
    if (paths.isEmpty) return;
    setState(() => _isImporting = true);
    final imported =
        await SourceService.importAttachments(widget.itemPath, paths);
    if (!mounted) return;
    setState(() {
      _isImporting = false;
      _attachments.addAll(imported);
    });
  }

  void _save() {
    final edited = widget.entry.copyWith(
      files: List.of(_files),
      platformUrl: _platformCtrl.text.trim(),
      downloadUrl: _downloadCtrl.text.trim(),
      processing: _processingCtrl.text.trim(),
      note: _noteCtrl.text.trim(),
      attachments: List.of(_attachments),
    );
    Navigator.pop(context, edited);
  }
}
