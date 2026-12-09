part of 'detail_panel.dart';

extension _DetailPanelOverview on _DetailPanelBodyState {
  Widget _tintedPlaceholder(
    double c,
    ColorScheme cs,
    Color tint,
    IconData icon,
  ) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withValues(alpha: 0.22), tint.withValues(alpha: 0.07)],
        ),
      ),
      child: Center(
        child: Icon(icon, size: 52 * c, color: tint.withValues(alpha: 0.75)),
      ),
    );
  }

  /// 标题下方的信息行：类型 / 评分（星标+数值）/ 分级。
  Widget _buildInfoChips(double c, ColorScheme cs) {
    final chips = <Widget>[];
    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      if (info.type.isNotEmpty) {
        chips.add(
          _infoChip(
            c: c,
            cs: cs,
            icon: _typeIcon(info.type),
            label: info.type,
            color: _typeColor(info.type),
          ),
        );
      }
      if (info.rating > 0) {
        final stars = (info.rating / 2).clamp(0, 5);
        chips.add(
          _infoChip(
            c: c,
            cs: cs,
            icon: Icons.star_rounded,
            label: '${stars.toStringAsFixed(1)} / 5',
            color: Colors.amber.shade600,
          ),
        );
      }
      if (info.contentRating.isNotEmpty) {
        chips.add(
          _infoChip(
            c: c,
            cs: cs,
            icon: Icons.shield_outlined,
            label: info.contentRating,
            color: cs.onSurfaceVariant,
          ),
        );
      }
    } else if (_isFolder) {
      chips.add(
        _infoChip(
          c: c,
          cs: cs,
          icon: Icons.folder_outlined,
          label: Strings.t('folderLabel'),
          color: Colors.amber.shade600,
        ),
      );
    } else if (_isFile) {
      final f = widget.file!;
      chips.add(
        _infoChip(
          c: c,
          cs: cs,
          icon: _fileIcon(f.extension),
          label: f.extension.isNotEmpty
              ? '.${f.extension}'
              : Strings.t('noExt'),
          color: _fileColor(f.extension),
        ),
      );
    }
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6 * c,
      runSpacing: 6 * c,
      alignment: WrapAlignment.center,
      children: chips,
    );
  }

  Widget _infoChip({
    required double c,
    required ColorScheme cs,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8 * c, vertical: 3 * c),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4 * c),
        border: Border.all(color: color.withValues(alpha: 0.25), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12 * c, color: color),
          SizedBox(width: 4 * c),
          Text(
            label,
            style: TextStyle(
              fontSize: 11 * c,
              fontWeight: FontWeight.w500,
              color: cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _overviewContent(BuildContext context, double c, ColorScheme cs) {
    final children = <Widget>[];

    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      if (info.description.isNotEmpty) {
        children.add(_descriptionCard(context, c, cs, info.description));
        children.add(SizedBox(height: 10 * c));
      }
      if ((info.creator ?? '').isNotEmpty) {
        children.add(
          _metaLine(
            context,
            c,
            cs,
            Strings.t('creator'),
            info.creator ?? '',
            color: cs.primary,
          ),
        );
      }
      if (info.classes.isNotEmpty) {
        children.add(_sectionTitle(context, c, cs, Strings.t('classLabel')));
        children.add(_chipWrap(context, c, cs, info.classes, 'class'));
        children.add(SizedBox(height: 8 * c));
      }
      if (info.tags.isNotEmpty) {
        children.add(_sectionTitle(context, c, cs, Strings.t('tags')));
        children.add(_chipWrap(context, c, cs, info.tags, 'tags'));
        children.add(SizedBox(height: 8 * c));
      }
    } else if (_isFolder) {
      final info = widget.folder!.info;
      if (info != null && info.description.isNotEmpty) {
        children.add(_descriptionCard(context, c, cs, info.description));
      } else {
        children.add(
          _hintCard(
            context,
            c,
            cs,
            '${widget.folder!.subDirs.length} 个子文件夹 · ${widget.folder!.items.length} 个项目',
          ),
        );
      }
    } else if (_isFile) {
      children.add(
        _hintCard(
          context,
          c,
          cs,
          '${widget.file!.extension.isNotEmpty ? '.${widget.file!.extension}' : Strings.t('noExt')} · ${formatFileSize(widget.file!.sizeInBytes)}',
        ),
      );
    }

    if (children.isEmpty) {
      return _hintCard(context, c, cs, Strings.t('noItems'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
