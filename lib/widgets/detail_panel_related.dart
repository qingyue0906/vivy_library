part of 'detail_panel.dart';

extension _DetailPanelRelated on _DetailPanelBodyState {
  Widget _relatedContent(BuildContext context, double c, ColorScheme cs) {
    final sections = <Widget>[];
    var subprojectsLoading = false;
    var subprojectsKnown = false;
    if (_isItem) {
      final item = widget.item!;
      final info = widget.effectiveInfo ?? item.info;
      // 出链：本项目 references 指向的其他项目。
      if (info.references.isNotEmpty) {
        sections.add(_buildReferencesSection(context, c, cs, info.references));
      }
      // 入链：库内哪些项目的 references 指向本项目（不含自身）。
      final referrers = _referrersOfSelected();
      if (referrers.isNotEmpty) {
        if (sections.isNotEmpty) sections.add(SizedBox(height: 14 * c));
        sections.add(_buildReferrersSection(context, c, cs, referrers));
      }

      final st = widget.state;
      if (st != null && st.isSnapshotMode) {
        subprojectsKnown = true;
        if (item.subprojects.isNotEmpty) {
          if (sections.isNotEmpty) sections.add(SizedBox(height: 14 * c));
          sections.add(
            _buildSubprojectsSection(
              context,
              c,
              cs,
              item.subprojects,
              item.subprojectsTruncated,
            ),
          );
        }
      } else if (st == null) {
        subprojectsKnown = true;
      } else {
        final load = st.subprojectsOf(item.path);
        if (load == null || (load.loading && !load.loaded)) {
          subprojectsLoading = true;
        } else {
          subprojectsKnown = true;
          if (load.error != null) {
            if (sections.isNotEmpty) sections.add(SizedBox(height: 14 * c));
            sections.add(
              _hintCard(
                context,
                c,
                cs,
                Strings.tn('subprojectsLoadFailed', {'error': load.error!}),
              ),
            );
          } else if (load.entries.isNotEmpty) {
            if (sections.isNotEmpty) sections.add(SizedBox(height: 14 * c));
            sections.add(
              _buildSubprojectsSection(
                context,
                c,
                cs,
                load.entries,
                load.truncated,
              ),
            );
          }
        }
      }
    }

    if (subprojectsLoading) {
      if (sections.isNotEmpty) sections.add(SizedBox(height: 14 * c));
      sections.add(_buildSubprojectsLoading(c, cs));
    }
    if (sections.isEmpty && subprojectsKnown) {
      return _hintCard(context, c, cs, Strings.t('noReferencesOrSubprojects'));
    }
    if (sections.isEmpty) {
      return _hintCard(context, c, cs, Strings.t('noRelated'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: sections,
    );
  }

  /// 反向关联：当前选中项目被哪些项目引用（不含自身），按标题排序。
  List<LibraryItem> _referrersOfSelected() {
    final st = widget.state;
    final it = widget.item;
    if (st == null || it == null) return const [];
    final uuid = it.info.uuid;
    if (uuid == null || uuid.isEmpty) return const [];
    final result = st
        .itemsReferencing(uuid)
        .where((r) => r.path != it.path)
        .toList();
    if (result.length > 1) {
      result.sort(
        (a, b) => _referrerTitle(st, a).compareTo(_referrerTitle(st, b)),
      );
    }
    return result;
  }

  String _referrerTitle(LibraryState st, LibraryItem ref) {
    final title = st.effectiveInfo(ref).title.trim();
    if (title.isNotEmpty) return title;
    return ref.folderName;
  }

  /// "被关联"区块：显示反向引用本项目的项目列表，点击跳转选中引用者。
  Widget _buildReferrersSection(
    BuildContext context,
    double c,
    ColorScheme cs,
    List<LibraryItem> referrers,
  ) {
    final st = widget.state!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 6 * c),
          child: Text(
            Strings.t('referencedBy'),
            style: TextStyle(
              fontSize: 11 * c,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        Wrap(
          spacing: 6 * c,
          runSpacing: 4 * c,
          children: referrers.map((ref) {
            final eff = st.effectiveInfo(ref);
            final title = _referrerTitle(st, ref);
            final type = eff.type;
            final color = type.isNotEmpty
                ? _typeColor(type)
                : _chipColor(title);
            final refUuid = ref.info.uuid;
            return ActionChip(
              label: Text(title, style: TextStyle(fontSize: 11 * c)),
              avatar: Icon(
                type.isNotEmpty ? _typeIcon(type) : Icons.link,
                size: 12 * c,
                color: color,
              ),
              backgroundColor: color.withValues(alpha: 0.16),
              labelStyle: TextStyle(fontSize: 11 * c, color: color),
              // 引用者理论上编辑过 info（uuid 已生成）才可能写出 references；
              // 无 uuid 的极端情况禁用点击，避免跳转无目标。
              onPressed: (refUuid == null || refUuid.isEmpty)
                  ? null
                  : () => st.selectByUuid(refUuid),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.symmetric(horizontal: 4 * c),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ===== 通用小组件 =====

  Widget _buildReferencesSection(
    BuildContext context,
    double c,
    ColorScheme cs,
    List<String> references,
  ) {
    final st = widget.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, c, cs, Strings.t('referenceSection')),
        Wrap(
          spacing: 6 * c,
          runSpacing: 4 * c,
          children: references.map((uuid) {
            final item = st?.itemByUuid(uuid);
            final broken = item == null;
            final eff = item == null ? null : st?.effectiveInfo(item);
            final shortUuid = uuid.length > 8 ? uuid.substring(0, 8) : uuid;
            final label = broken
                ? '${Strings.t('referenceBroken')} ($shortUuid)'
                : (eff?.title.trim().isNotEmpty == true
                      ? eff!.title.trim()
                      : item.folderName);
            final type = broken ? '' : (eff?.type ?? '');
            final color = broken
                ? cs.error
                : (type.isNotEmpty ? _typeColor(type) : _chipColor(label));
            final chip = ActionChip(
              label: Text(label, style: TextStyle(fontSize: 11 * c)),
              avatar: Icon(
                broken
                    ? Icons.link_off
                    : (type.isNotEmpty ? _typeIcon(type) : Icons.link),
                size: 12 * c,
                color: color,
              ),
              backgroundColor: color.withValues(alpha: 0.16),
              labelStyle: TextStyle(fontSize: 11 * c, color: color),
              tooltip: broken ? uuid : null,
              onPressed: broken
                  ? null
                  : () => widget.onReferenceTap?.call(uuid),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.symmetric(horizontal: 4 * c),
            );
            return chip;
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildSubprojectsSection(
    BuildContext context,
    double c,
    ColorScheme cs,
    List<SubprojectEntry> entries,
    bool truncated,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, c, cs, Strings.t('subprojects')),
        Wrap(
          spacing: 6 * c,
          runSpacing: 4 * c,
          children: entries.map((entry) {
            final type = entry.type.trim();
            final color = type.isNotEmpty
                ? _typeColor(type)
                : _chipColor(entry.title);
            return ActionChip(
              label: Text(entry.title, style: TextStyle(fontSize: 11 * c)),
              avatar: Icon(
                type.isNotEmpty ? _typeIcon(type) : Icons.folder_open,
                size: 12 * c,
                color: color,
              ),
              backgroundColor: color.withValues(alpha: 0.16),
              labelStyle: TextStyle(fontSize: 11 * c, color: color),
              tooltip: entry.relativePath,
              onPressed: widget.onSubprojectTap == null
                  ? null
                  : () => widget.onSubprojectTap!(entry),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.symmetric(horizontal: 4 * c),
            );
          }).toList(),
        ),
        if (truncated) ...[
          SizedBox(height: 4 * c),
          Text(
            Strings.tn('subprojectsTruncated', {
              'n': '${SubprojectService.defaultLimit}',
            }),
            style: TextStyle(fontSize: 10 * c, color: cs.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  Widget _buildSubprojectsLoading(double c, ColorScheme cs) {
    return Row(
      children: [
        SizedBox(
          width: 12 * c,
          height: 12 * c,
          child: CircularProgressIndicator(
            strokeWidth: 1.5,
            color: cs.onSurfaceVariant,
          ),
        ),
        SizedBox(width: 6 * c),
        Text(
          Strings.t('subprojectsLoading'),
          style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Text(
        Strings.t('selectHint'),
        textAlign: TextAlign.center,
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12 * c),
      ),
    );
  }
}
