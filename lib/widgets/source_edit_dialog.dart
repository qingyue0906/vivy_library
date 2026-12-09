import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/source_service.dart';
import '../services/translations.dart';
import 'smooth_scroll.dart';
import 'source_attachment_picker_dialog.dart';
import 'source_binding_picker_dialog.dart';

/// 来源条目编辑对话框：编辑 [entry] 的副本，确认后以 Navigator.pop 返回
/// 新的 [SourceEntry]（由调用方负责持久化）。
///
/// ## 附件的添加是"延迟落盘"的
///
/// 这里与来源管理页的附件面板**刻意不同**：管理页是磁盘扫描式的附件仓库，
/// 拖进去/选中就立刻复制（所见即所得）；而本对话框是一个"编辑中的草稿"，
/// 用户完全可能选错了文件或者直接点取消。所以本页选/拖入的附件只是**暂存**，
/// 只有点了「保存」才会真正复制进 `.source/files/`，取消则不留痕。
///
/// 待导入项以绝对路径存在 [_pendingPaths] 里，chip 上用 `Icons.upload_file`
/// 区分于已导入项。
///
/// 附件有两种加进来的方式：「添加附件」从磁盘选/拖入（延迟落盘，见上），
/// 「已有附件」则从 `.source/files/` 里**已经存在**的附件中挑 —— 后者只挂
/// 引用、不复制任何文件，用于多个条目共用同一份附件。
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

  /// 已经存在于 `.source/files/` 的附件（`.source/` 相对路径）。
  late List<String> _attachments;

  /// 已选/已拖入、但**尚未复制**的外部文件绝对路径。保存时才落盘。
  final List<String> _pendingPaths = [];

  bool _isSaving = false;

  /// 保存时导入附件失败的提示（失败时对话框保持打开，待导入项也留着可重试）。
  String? _saveError;

  /// 是否有文件正被拖到附件区上方（用于高亮，样式与快捷创建项目一致）。
  bool _attachDragOver = false;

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
    final cs = Theme.of(context).colorScheme;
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
                _buildAttachmentSection(),
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actions: [
        if (_saveError != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              _saveError!,
              style: TextStyle(fontSize: 11, color: cs.error),
            ),
          ),
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(Strings.t('save'), style: const TextStyle(fontSize: 12)),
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

  /// 「附件」区块：可增删，并支持把文件直接拖进来。
  ///
  /// 拖入高亮与 `create_item_dialog.dart` 的「导入文件」区保持一致
  /// （primary 描边 + 8% 淡底、描边变粗）。拖拽状态放在本组件自己的
  /// State 里，与来源管理页的附件面板互不影响。
  ///
  /// **本区块只暂存、不落盘**：选/拖进来的文件先记为"待导入"，
  /// 点「保存」时才真正复制进 `.source/files/`（见 [_save]）。
  ///
  /// 只收文件：拖入文件夹时 `filterImportableFiles` 会把它过滤掉，
  /// 避免"拖了没反应"的静默失败（附件以单文件为语义，不做目录展开）。
  Widget _buildAttachmentSection() {
    final cs = Theme.of(context).colorScheme;
    return DropTarget(
      onDragEntered: (_) => setState(() => _attachDragOver = true),
      onDragExited: (_) => setState(() => _attachDragOver = false),
      onDragDone: (detail) {
        setState(() => _attachDragOver = false);
        _stagePaths(detail.files.map((f) => f.path).toList());
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _attachDragOver ? cs.primary.withValues(alpha: 0.08) : null,
          border: Border.all(
            color: _attachDragOver ? cs.primary : cs.outlineVariant,
            width: _attachDragOver ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  Strings.t('srcAttachments'),
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
                const Spacer(),
                _compactOutlinedButton(
                  onPressed: _isSaving ? null : _pickAttachments,
                  icon: Icons.attach_file,
                  label: Strings.t('srcAddAttachment'),
                ),
                const SizedBox(width: 6),
                // 挑仓库里已有的附件：只挂引用，不复制文件。
                _compactOutlinedButton(
                  onPressed: _isSaving ? null : _pickExistingAttachments,
                  icon: Icons.inventory_2_outlined,
                  label: Strings.t('srcAddExistingAttachment'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _buildAttachmentChips(cs),
            const SizedBox(height: 2),
            Text(
              Strings.t('srcDropAttachHint'),
              style: TextStyle(
                fontSize: 10,
                color: cs.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 附件区标题行上并排的两个小按钮（尺寸与关联文件区的按钮对齐）。
  Widget _compactOutlinedButton({
    required VoidCallback? onPressed,
    required IconData icon,
    required String label,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        minimumSize: const Size(0, 26),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  /// 附件 chips：已导入的（`.source/` 相对路径）+ 待导入的（外部绝对路径）。
  ///
  /// 待导入项带 `Icons.upload_file` 图标，与已导入项一眼可分。
  Widget _buildAttachmentChips(ColorScheme cs) {
    if (_attachments.isEmpty && _pendingPaths.isEmpty) {
      return Text(
        Strings.t('srcNoAttachment'),
        style: TextStyle(
          fontSize: 11,
          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final rel in _attachments)
          _attachmentChip(
            cs: cs,
            label: rel,
            pending: false,
            onRemove: () => setState(() => _attachments.remove(rel)),
          ),
        for (final abs in _pendingPaths)
          _attachmentChip(
            cs: cs,
            label: _basename(abs),
            pending: true,
            onRemove: () => setState(() => _pendingPaths.remove(abs)),
          ),
      ],
    );
  }

  Widget _attachmentChip({
    required ColorScheme cs,
    required String label,
    required bool pending,
    required VoidCallback onRemove,
  }) {
    return InputChip(
      avatar: pending
          ? Icon(Icons.upload_file, size: 13, color: cs.primary)
          : null,
      label: Text(
        label,
        style: const TextStyle(fontSize: 11),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      deleteIcon: Icon(Icons.close, size: 13, color: cs.onSurfaceVariant),
      onDeleted: onRemove,
    );
  }

  static String _basename(String path) =>
      path.replaceAll('\\', '/').split('/').last;

  /// 单行/多行输入框（统一的标签 + 边框样式）。
  ///
  /// 只读的纯标签（如区块标题）不走这里 —— 它们各自有独立的排版，
  /// 见 [_buildBindingSection] 与 [_buildAttachmentSection]。
  Widget _buildField(
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
    String? hint,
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
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            hintText: hint,
            hintStyle: TextStyle(
              fontSize: 11,
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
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
        style: TextStyle(
          fontSize: 11,
          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final v in values)
          InputChip(
            avatar: dirAware && _looksLikeDir(v)
                ? Icon(
                    Icons.folder,
                    size: 13,
                    color: cs.primary.withValues(alpha: 0.8),
                  )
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

  /// 「添加附件」按钮：只挑选，不复制。
  Future<void> _pickAttachments() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    _stagePaths(result.paths.whereType<String>().toList());
  }

  /// 「已有附件」按钮：从 `.source/files/` 里已有的附件中挑（**引用**，不复制）。
  ///
  /// 与 [_pickAttachments] 的区别：那个把外部文件复制进来（且要等保存才落盘），
  /// 这个只是把仓库里已存在的相对路径挂到本条目上，不产生任何新文件，
  /// 因此也**不需要**经过 [_pendingPaths]。
  Future<void> _pickExistingAttachments() async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (_) => SourceAttachmentPickerDialog(
        itemPath: widget.itemPath,
        exclude: _attachments,
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      for (final rel in result) {
        // 理论上 picker 已排除，这里再挡一次，避免 chip 重复
        if (!_attachments.contains(rel)) _attachments.add(rel);
      }
    });
  }

  /// 把一批外部路径记为"待导入"。
  ///
  /// 「点击按钮选择」与「拖入文件」共用这一条路径，保证两个入口的过滤规则
  /// 与去重行为完全一致。**这里不碰磁盘** —— 真正复制发生在 [_save]。
  /// 目录会在 [SourceService.filterImportableFiles] 里被过滤掉。
  void _stagePaths(List<String> paths) {
    final files = SourceService.filterImportableFiles(paths);
    if (files.isEmpty) return;
    setState(() {
      for (final f in files) {
        if (!_pendingPaths.contains(f)) _pendingPaths.add(f);
      }
    });
  }

  /// 保存：先把待导入的附件逐个落盘，再带着最终的附件清单关闭对话框。
  ///
  /// **逐个**导入而不是一次性传入，是为了在一部分失败时能准确知道是哪些
  /// 失败：成功的已经落盘、立刻从待导入里摘掉；失败的留在待导入里等重试，
  /// 这样重试不会给已成功的那些再造一份 ` (1)` 副本。
  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final attachments = List.of(_attachments);
    final failed = <String>[];
    for (final src in List.of(_pendingPaths)) {
      final imported = await SourceService.importAttachments(widget.itemPath, [
        src,
      ]);
      if (imported.isEmpty) {
        failed.add(src);
      } else {
        attachments.addAll(imported);
        _pendingPaths.remove(src);
      }
    }
    if (!mounted) return;

    if (failed.isNotEmpty) {
      // 保持对话框打开，让用户能看到还剩哪些没导入、可以直接重试；
      // 已经成功的那部分照常显示出来（它们确实已经进 files/ 了）。
      setState(() {
        _isSaving = false;
        _attachments = attachments;
        _saveError = Strings.t('srcImportFailed');
      });
      return;
    }

    _attachments = attachments;
    final edited = widget.entry.copyWith(
      files: List.of(_files),
      platformUrl: _platformCtrl.text.trim(),
      downloadUrl: _downloadCtrl.text.trim(),
      processing: _processingCtrl.text.trim(),
      note: _noteCtrl.text.trim(),
      attachments: List.of(attachments),
    );
    Navigator.pop(context, edited);
  }
}
