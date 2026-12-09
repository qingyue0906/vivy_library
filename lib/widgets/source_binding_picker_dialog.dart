import 'dart:io';

import 'package:flutter/material.dart';

import '../services/source_service.dart';
import '../services/translations.dart';
import '../services/version_service.dart';
import 'smooth_scroll.dart';

/// 项目内关联项选择对话框：递归展示项目文件夹的全部层级，
/// **文件夹与文件都可勾选**（`SourceEntry.files` 里两者共用一套路径语义：
/// 绑定文件夹即"包含它的全部子文件"，见 [SourceService.bindingCovers]）。
///
/// 确认后以 `Navigator.pop` 返回所选的项目内相对路径列表（`/` 分隔）。
/// 取消返回 null，调用方据此区分"没选"与"选了空"。
class SourceBindingPickerDialog extends StatefulWidget {
  final String itemPath;

  /// 已关联的路径（打开时预勾选）。
  final List<String> selected;

  const SourceBindingPickerDialog({
    super.key,
    required this.itemPath,
    this.selected = const [],
  });

  @override
  State<SourceBindingPickerDialog> createState() =>
      _SourceBindingPickerDialogState();
}

/// 扫描结果的一棵树。
class _TreeNode {
  /// 项目内相对路径（`/` 分隔）。
  final String rel;
  final String name;
  final bool isDir;
  final List<_TreeNode> children;

  _TreeNode({
    required this.rel,
    required this.name,
    required this.isDir,
    this.children = const [],
  });
}

class _SourceBindingPickerDialogState extends State<SourceBindingPickerDialog> {
  bool _loading = true;
  List<_TreeNode> _roots = const [];

  /// 当前勾选的路径集合（只放"用户显式勾的"，不含被父级包含的）。
  late Set<String> _checked;

  /// 展开的目录集合。
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _checked = widget.selected.toSet();
    _scan();
  }

  /// 扫描项目文件树。
  ///
  /// **同步实现**（`existsSync` / `listSync`），与 `FileBrowserPanel._getRawList`
  /// 的做法一致。这里刻意不用异步版本：`await for (dir.list())` 的事件投递
  /// 依赖真实事件循环，在 widget 测试的假时钟环境里会让 Future 无法推进
  /// （表现为 spinner 永远转、扫描永不完成）。本页是用户点击打开的一次性
  /// 操作，同步扫描的耗时（本地目录几十毫秒）完全可接受。
  void _scan() {
    final roots = _scanDir(widget.itemPath, '');
    if (!mounted) return;
    setState(() {
      _roots = roots;
      _loading = false;
      // 默认全部收起（项目层级深、文件夹多时全部展开会很乱）。
      // 只把「已勾选项的父路径」展开，让预勾选的深层文件一眼可见。
      _expanded.addAll(_ancestorsOfChecked());
    });
  }

  /// 已勾选项中、位于项目子目录内的那些，其各级父目录路径。
  ///
  /// 例：勾了 `sub/inner/c.txt` → 返回 `{sub, sub/inner}`。
  Set<String> _ancestorsOfChecked() {
    final out = <String>{};
    for (final c in _checked) {
      final parts = c.split('/');
      for (var i = 1; i < parts.length; i++) {
        out.add(parts.sublist(0, i).join('/'));
      }
    }
    return out;
  }

  /// 递归扫描 [abs] 目录。返回按"文件夹优先 + 名称升序"排好的节点列表。
  ///
  /// 跳过 `.source/`：它是来源功能自身的元数据目录，不是项目内容。
  List<_TreeNode> _scanDir(String abs, String relPrefix) {
    final dir = Directory(abs);
    if (!dir.existsSync()) return const [];
    final entries = <FileSystemEntity>[];
    try {
      entries.addAll(
        dir
            .listSync(followLinks: false)
            .where((e) => e is File || e is Directory),
      );
    } catch (_) {
      return const [];
    }

    final dirs = <_TreeNode>[];
    final files = <_TreeNode>[];

    for (final e in entries) {
      final name = e.path.split(Platform.pathSeparator).last;
      if (name.isEmpty) continue;
      // 隐藏的元数据目录不入树
      if (name == SourceService.sourceDirName ||
          name == VersionService.versionDirName) {
        continue;
      }
      final rel = relPrefix.isEmpty ? name : '$relPrefix/$name';
      if (e is Directory) {
        dirs.add(
          _TreeNode(
            rel: rel,
            name: name,
            isDir: true,
            children: _scanDir(e.path, rel),
          ),
        );
      } else {
        files.add(_TreeNode(rel: rel, name: name, isDir: false));
      }
    }

    int byName(_TreeNode a, _TreeNode b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    dirs.sort(byName);
    files.sort(byName);
    return [...dirs, ...files];
  }

  /// 某路径是否被父级关联项覆盖（勾了 `sub` 就没必要再勾 `sub/a.mp4`）。
  bool _coveredByParent(String rel) =>
      _checked.any((c) => c != rel && SourceService.bindingCovers(c, rel));

  void _toggle(String rel) {
    setState(() {
      if (_checked.contains(rel)) {
        _checked.remove(rel);
      } else {
        // 勾一个目录/文件时，清掉它下面已被覆盖的冗余项
        _checked.removeWhere(
          (c) => c != rel && SourceService.bindingCovers(rel, c),
        );
        _checked.add(rel);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Text(
        Strings.t('srcPickBindingTitle'),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 520,
        height: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Strings.t('srcPickBindingHint'),
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _roots.isEmpty
                        ? Center(
                            child: Text(
                              Strings.t('srcPickBindingEmpty'),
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
                                for (final n in _roots) ..._buildNode(n, 0, cs),
                              ],
                            ),
                          ),
                  ),
                  // 已选摘要：让用户确认自己勾了什么
                  if (_checked.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${Strings.t('srcPicked')} (${_checked.length})：'
                      '${_checked.join('、')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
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

  /// 递归渲染一个节点及其子项。返回扁平的 widget 列表（配合外层 ListView）。
  List<Widget> _buildNode(_TreeNode node, int depth, ColorScheme cs) {
    final out = <Widget>[(_buildRow(node, depth, cs))];
    if (node.isDir && _expanded.contains(node.rel)) {
      for (final child in node.children) {
        out.addAll(_buildNode(child, depth + 1, cs));
      }
      if (node.children.isEmpty) {
        out.add(
          Padding(
            padding: EdgeInsets.only(
              left: 22.0 + depth * 14,
              top: 2,
              bottom: 2,
            ),
            child: Text(
              Strings.t('srcEmptyFolder'),
              style: TextStyle(
                fontSize: 10,
                fontStyle: FontStyle.italic,
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
        );
      }
    }
    return out;
  }

  Widget _buildRow(_TreeNode node, int depth, ColorScheme cs) {
    // 被父级已选项覆盖 → 显示为"间接选中"，点击无效果（避免产生冗余绑定）
    final indirect = _coveredByParent(node.rel);
    final checked = _checked.contains(node.rel) || indirect;
    final expanded = _expanded.contains(node.rel);

    return InkWell(
      onTap: indirect ? null : () => _toggle(node.rel),
      hoverColor: cs.onSurface.withValues(alpha: 0.05),
      child: Padding(
        padding: EdgeInsets.only(
          left: 4.0 + depth * 14,
          right: 8,
          top: 5,
          bottom: 5,
        ),
        child: Row(
          children: [
            // 目录的展开箭头（占位保证同级对齐）
            if (node.isDir)
              InkWell(
                onTap: () => setState(() {
                  if (expanded) {
                    _expanded.remove(node.rel);
                  } else {
                    _expanded.add(node.rel);
                  }
                }),
                borderRadius: BorderRadius.circular(3),
                child: Padding(
                  padding: const EdgeInsets.all(1),
                  child: Icon(
                    expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            else
              const SizedBox(width: 16),
            SizedBox(
              width: 22,
              child: Checkbox(
                value: checked,
                // 间接选中（父级已包含）不让单独改，避免冗余
                onChanged: indirect ? null : (_) => _toggle(node.rel),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(color: cs.outline),
              ),
            ),
            Icon(
              node.isDir ? Icons.folder : Icons.insert_drive_file,
              size: 14,
              color: node.isDir
                  ? cs.primary.withValues(alpha: 0.8)
                  : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: indirect
                      ? cs.onSurfaceVariant.withValues(alpha: 0.6)
                      : cs.onSurface,
                ),
              ),
            ),
            if (indirect)
              Text(
                Strings.t('srcIncludedByParent'),
                style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}
