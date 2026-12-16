import 'package:flutter/material.dart';

import '../services/script_service.dart';
import '../services/translations.dart';
import 'app_context_menu.dart';

/// 构造右键菜单中的“脚本”二级菜单项。
///
/// 没有可用脚本时返回空列表（不出现分隔线）；有脚本时返回
/// 分隔线 + 一个“脚本”子菜单项，脚本列表收在二级菜单里。
List<Widget> buildScriptContextMenuItems({
  required BuildContext context,
  required AppContextMenuMetrics metrics,
  required ScriptService scriptService,
  required void Function(ScriptEntry script) onRun,
}) {
  final scripts = scriptService.scripts.where((s) => s.enabled).toList();
  if (scripts.isEmpty) return const [];
  return [
    appContextMenuDivider(context, metrics),
    appContextMenuSubmenu(
      metrics: metrics,
      icon: Icons.code,
      label: Strings.t('scripts'),
      children: [
        for (final script in scripts)
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.code,
            label: script.name,
            tooltip: scriptService.readDescriptionSync(script),
            onPressed: () => onRun(script),
          ),
      ],
    ),
  ];
}
