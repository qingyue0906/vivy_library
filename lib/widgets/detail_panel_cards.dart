part of 'detail_panel.dart';

extension _DetailPanelCards on _DetailPanelBodyState {
  Widget _descriptionCard(
    BuildContext context,
    double c,
    ColorScheme cs,
    String text,
  ) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(10 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(4 * c),
      ),
      child: _buildUrlText(context, c, cs, text),
    );
  }

  Widget _hintCard(
    BuildContext context,
    double c,
    ColorScheme cs,
    String text,
  ) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(10 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(4 * c),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _sectionTitle(
    BuildContext context,
    double c,
    ColorScheme cs,
    String label,
  ) {
    return Padding(
      padding: EdgeInsets.only(bottom: 6 * c),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11 * c,
          fontWeight: FontWeight.w600,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _chipWrap(
    BuildContext context,
    double c,
    ColorScheme cs,
    List<String> values,
    String field,
  ) {
    return Wrap(
      spacing: 6 * c,
      runSpacing: 6 * c,
      children: values.map((v) {
        final color = _chipColor(v);
        return InputChip(
          label: Text(v),
          backgroundColor: color.withValues(alpha: 0.16),
          labelStyle: TextStyle(fontSize: 11 * c, color: color),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(horizontal: 6 * c),
          onPressed: widget.onSearchByQuery == null
              ? null
              : () => widget.onSearchByQuery!('$field:$v'),
        );
      }).toList(),
    );
  }

  Widget _metaLine(
    BuildContext context,
    double c,
    ColorScheme cs,
    String label,
    String value, {
    Color? color,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 6 * c),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56 * c,
            child: Text(
              label,
              style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(fontSize: 11 * c, color: color ?? cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  /// 可点击复制的字段行：点击整行把值复制到剪贴板并提示。
  Widget _copyableRow(
    BuildContext context,
    double c,
    ColorScheme cs,
    String label,
    String value,
  ) {
    final display = value.isEmpty ? '—' : value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(4 * c),
        onTap: () => _copy(context, value),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 5 * c, horizontal: 4 * c),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 56 * c,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11 * c,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  display,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
                ),
              ),
              SizedBox(width: 4 * c),
              Icon(Icons.copy, size: 13 * c, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  void _copy(BuildContext context, String value) {
    if (value.isEmpty) return;
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(Strings.t('copied')),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }
}
