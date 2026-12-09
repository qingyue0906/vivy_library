part of 'detail_panel.dart';

extension _DetailPanelMetadata on _DetailPanelBodyState {
  Widget _metadataContent(BuildContext context, double c, ColorScheme cs) {
    final rows = <Widget>[];

    if (_isItem) {
      final info = widget.effectiveInfo ?? widget.item!.info;
      rows.add(
        _copyableRow(context, c, cs, Strings.t('creator'), info.creator ?? ''),
      );
      rows.add(_copyableRow(context, c, cs, Strings.t('type'), info.type));
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('contentRating'),
          info.contentRating,
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('rating'),
          '${(info.rating / 2).toStringAsFixed(1)} / 5',
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('classLabel'),
          info.classes.join(', '),
        ),
      );
      rows.add(
        _copyableRow(context, c, cs, Strings.t('tags'), info.tags.join(', ')),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('category'),
          widget.item!.category,
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('size'),
          formatFileSize(widget.item!.sizeInBytes),
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('modifiedTime'),
          formatDateTime(widget.item!.modifiedTime),
        ),
      );
      rows.add(
        _copyableRow(context, c, cs, Strings.t('path'), widget.item!.path),
      );
      final uuid = widget.item!.info.uuid;
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('uuid'),
          uuid == null || uuid.isEmpty ? '—' : uuid,
        ),
      );
    } else if (_isFolder) {
      final info = widget.folder!.info;
      if (info != null) {
        rows.add(
          _copyableRow(
            context,
            c,
            cs,
            Strings.t('creator'),
            info.creator ?? '',
          ),
        );
        rows.add(_copyableRow(context, c, cs, Strings.t('type'), info.type));
        rows.add(
          _copyableRow(
            context,
            c,
            cs,
            Strings.t('contentRating'),
            info.contentRating,
          ),
        );
        rows.add(
          _copyableRow(
            context,
            c,
            cs,
            Strings.t('rating'),
            '${(info.rating / 2).toStringAsFixed(1)} / 5',
          ),
        );
      }
      rows.add(
        _copyableRow(context, c, cs, Strings.t('path'), widget.folder!.path),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('size'),
          formatFileSize(widget.folder!.sizeInBytes),
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('subfolderCount'),
          '${widget.folder!.subDirs.length}',
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('directItemCount'),
          '${widget.folder!.items.length}',
        ),
      );
    } else if (_isFile) {
      final f = widget.file!;
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('extension'),
          f.extension.isNotEmpty ? '.${f.extension}' : Strings.t('noExt'),
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('size'),
          formatFileSize(f.sizeInBytes),
        ),
      );
      rows.add(
        _copyableRow(
          context,
          c,
          cs,
          Strings.t('modifiedTime'),
          formatDateTime(f.modifiedTime),
        ),
      );
      rows.add(_copyableRow(context, c, cs, Strings.t('path'), f.path));
    }

    return Column(children: rows);
  }

  /// "文件"标签页内容：仅在 item 且底部文件面板关闭时存在，
  /// 直接显示嵌入的文件浏览区（信息行与"元数据"标签页重复，已移除）。
  /// 空状态时不再包 Column+SizedBox，避免在 SliverFillRemaining 的
  /// 紧高度约束下出现 4px 溢出。
}
