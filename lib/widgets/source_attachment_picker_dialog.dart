import 'package:flutter/material.dart';

import '../services/source_service.dart';
import '../services/translations.dart';
import 'smooth_scroll.dart';

/// 从 `.source/files/` 里**已有的附件**中挑选：引用它，而不是再复制一份。
///
/// 与 SourceBindingPickerDialog（挑项目内的文件/文件夹）并列 —— 这里挑的是
/// 附件仓库里的文件，用于"多个条目共用同一份附件"：例如两条来源都用到同一张
/// 说明截图时，不必再从磁盘导入一次（那会多出一份 ` (1)` 副本）。
///
/// 确认后以 `Navigator.pop` 返回 `.source/` 相对路径列表（形如 `files/页面.mhtml`）；
/// 取消返回 null，调用方据此区分"没选"与"选了空"。
class SourceAttachmentPickerDialog extends StatefulWidget {
  final String itemPath;

  /// 已挂在本条目上的附件（`.source/` 相对路径），不出现在候选里。
  final List<String> exclude;

  const SourceAttachmentPickerDialog({
    super.key,
    required this.itemPath,
    this.exclude = const [],
  });

  @override
  State<SourceAttachmentPickerDialog> createState() =>
      _SourceAttachmentPickerDialogState();
}

class _SourceAttachmentPickerDialogState
    extends State<SourceAttachmentPickerDialog> {
  List<String> _candidates = const [];
  final Set<String> _checked = {};

  @override
  void initState() {
    super.initState();
    // 同步扫描，首帧就有内容（不设 loading 态）：附件仓库是本地目录，
    // 几十毫秒的事，没必要转圈。同步也是本项目的既定做法，见
    // [SourceService.listAttachmentRels] 的说明。
    final excluded = widget.exclude.toSet();
    _candidates = SourceService.listAttachmentRels(
      widget.itemPath,
    ).where((rel) => !excluded.contains(rel)).toList(growable: false);
  }

  /// 列表里显示的名字：去掉 `files/` 前缀（子目录保留，便于区分同名文件）。
  static String _displayName(String rel) =>
      rel.startsWith('${SourceService.filesDirName}/')
      ? rel.substring(SourceService.filesDirName.length + 1)
      : rel;

  void _toggle(String rel) {
    setState(() {
      if (!_checked.remove(rel)) _checked.add(rel);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Text(
        Strings.t('srcPickAttachmentTitle'),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 520,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Strings.t('srcPickAttachmentHint'),
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _candidates.isEmpty
                  ? Center(
                      child: Text(
                        Strings.t('srcPickAttachmentEmpty'),
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : SmoothScroll(
                      builder: (context, controller, physics) => ListView(
                        controller: controller,
                        physics: physics,
                        padding: EdgeInsets.zero,
                        children: [
                          for (final rel in _candidates) _buildRow(rel, cs),
                        ],
                      ),
                    ),
            ),
            // 已选摘要：让用户确认自己勾了什么
            if (_checked.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${Strings.t('srcPicked')} (${_checked.length})：'
                '${_checked.map(_displayName).join('、')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: () {
            final out = _checked.toList()..sort();
            Navigator.pop(context, out);
          },
          child: Text(Strings.t('ok'), style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _buildRow(String rel, ColorScheme cs) {
    final checked = _checked.contains(rel);
    return InkWell(
      onTap: () => _toggle(rel),
      hoverColor: cs.onSurface.withValues(alpha: 0.05),
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 8, top: 4, bottom: 4),
        child: Row(
          children: [
            Checkbox(
              value: checked,
              onChanged: (_) => _toggle(rel),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(color: cs.outline),
            ),
            Icon(Icons.attach_file, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _displayName(rel),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
