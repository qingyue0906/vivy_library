part of 'source_manager_page.dart';

extension _SourceManagerEntries on _SourceManagerPageState {
  Widget _buildEntryCard(SourceEntry entry, double c, ColorScheme cs) {
    final referenced = entry.attachments.toSet().intersection(
      _attachments.map((a) => a.rel).toSet(),
    );
    return Container(
      padding: EdgeInsets.all(10 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8 * c),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildEntryFiles(entry, c, cs)),
              if (!_readOnly) ...[
                SizedBox(width: 4 * c),
                _entryAction(
                  c: c,
                  cs: cs,
                  icon: Icons.edit_outlined,
                  tooltip: Strings.t('edit'),
                  onTap: () => _editEntry(entry),
                ),
                _entryAction(
                  c: c,
                  cs: cs,
                  icon: Icons.delete_outline,
                  tooltip: Strings.t('delete'),
                  onTap: () => _deleteEntry(entry),
                  color: Colors.red.shade400,
                ),
              ],
            ],
          ),
          SizedBox(height: 6 * c),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.language,
            label: Strings.t('srcPlatform'),
            value: entry.platformUrl,
            canOpen: true,
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.download,
            label: Strings.t('srcDownload'),
            value: entry.downloadUrl,
            canOpen: entry.downloadUrl.trim().startsWith('http'),
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.build_outlined,
            label: Strings.t('srcProcessing'),
            value: entry.processing,
            canOpen: false,
          ),
          _buildUrlRow(
            c: c,
            cs: cs,
            icon: Icons.notes,
            label: Strings.t('srcNote'),
            value: entry.note,
            canOpen: false,
          ),
          if (referenced.isNotEmpty) ...[
            SizedBox(height: 4 * c),
            Wrap(
              spacing: 6 * c,
              runSpacing: 4 * c,
              children: [
                for (final rel in referenced)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    avatar: Icon(
                      Icons.attach_file,
                      size: 12 * c,
                      color: cs.onSurfaceVariant,
                    ),
                    label: Text(
                      rel.split('/').last,
                      style: TextStyle(fontSize: 10 * c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _openAttachmentRel(rel),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntryFiles(SourceEntry entry, double c, ColorScheme cs) {
    if (entry.files.isEmpty) {
      return Text(
        Strings.t('srcNoFileChip'),
        style: TextStyle(
          fontSize: 10 * c,
          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      );
    }
    return Wrap(
      spacing: 6 * c,
      runSpacing: 4 * c,
      children: [
        for (final f in entry.files)
          Container(
            padding: EdgeInsets.symmetric(horizontal: 6 * c, vertical: 2 * c),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4 * c),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 关联项可能是文件夹（代表包含其全部子文件），加图标区分。
                if (_bindingIsDir(f)) ...[
                  Icon(
                    Icons.folder,
                    size: 10 * c,
                    color: cs.primary.withValues(alpha: 0.8),
                  ),
                  SizedBox(width: 3 * c),
                ],
                // Wrap 的 chips 宽度无界，Text 不能直接 Flexible
                // （Row 里 Flexible 会去索取无界宽度）。用 ConstrainedBox 限宽。
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 220 * c),
                  child: Text(
                    f,
                    style: TextStyle(
                      fontSize: 10 * c,
                      color: cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 关联项是否指向目录（用文件系统实际判断；路径已失效时按"无扩展名"推断）。
  bool _bindingIsDir(String rel) {
    try {
      final abs = SourceService.resolveAbs(widget.item.path, rel);
      final type = FileSystemEntity.typeSync(abs);
      if (type == FileSystemEntityType.directory) return true;
      if (type == FileSystemEntityType.file) return false;
    } catch (_) {}
    return !rel.split('/').last.contains('.');
  }

  Widget _buildUrlRow({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String label,
    required String value,
    required bool canOpen,
  }) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: 4 * c),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2 * c),
            child: Icon(icon, size: 12 * c, color: cs.onSurfaceVariant),
          ),
          SizedBox(width: 6 * c),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurfaceVariant),
                ),
                SelectionArea(child: _buildUrlText(c, cs, value)),
              ],
            ),
          ),
          _entryAction(
            c: c,
            cs: cs,
            icon: Icons.copy,
            tooltip: Strings.t('srcCopy'),
            onTap: () => _copyText(value),
          ),
          if (canOpen)
            _entryAction(
              c: c,
              cs: cs,
              icon: Icons.open_in_new,
              tooltip: Strings.t('openInSystemBrowser'),
              onTap: () => _openUrl(value.trim()),
            ),
        ],
      ),
    );
  }

  Widget _entryAction({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? color,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4 * c),
        hoverColor: cs.onSurface.withValues(alpha: 0.08),
        child: Padding(
          padding: EdgeInsets.all(3 * c),
          child: Icon(icon, size: 13 * c, color: color ?? cs.onSurfaceVariant),
        ),
      ),
    );
  }

  // ====================== 附件栏 ======================
}
