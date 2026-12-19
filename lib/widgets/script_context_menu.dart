import 'package:flutter/material.dart';

import '../services/scripts/script_service.dart';
import '../services/translations.dart';
import 'app_context_menu.dart';
import 'scripts/script_icon.dart';

/// 构造右键菜单中的“脚本”二级菜单项。
///
/// 一个脚本的每个动作都是独立菜单项，标题/图标/tooltip 取动作定义及位置级覆盖。
/// 没有匹配菜单项时返回空列表（不出现分隔线）；有时返回
/// 分隔线 + “脚本”子菜单。
List<Widget> buildScriptContextMenuItems({
  required BuildContext context,
  required AppContextMenuMetrics metrics,
  required ScriptService scriptService,
  required ScriptMenuLocation location,
  required ScriptTargetKind targetKind,
  List<String> itemTypes = const [],
  List<String> fileExtensions = const [],
  required void Function(ScriptMenuItem item) onRun,
}) {
  if (location == ScriptMenuLocation.toolbar) return const [];
  final language = Strings.languageTag;
  final items = scriptService.menuItemsForMenu(
    location: location,
    kind: targetKind,
    itemTypes: itemTypes,
    fileExtensions: fileExtensions,
    language: language,
  );
  if (items.isEmpty) return const [];
  return [
    appContextMenuDivider(context, metrics),
    appContextMenuSubmenu(
      metrics: metrics,
      icon: Icons.extension_outlined,
      label: Strings.t('scripts'),
      children: [
        for (final item in items)
          appContextMenuItem(
            metrics: metrics,
            iconWidget: ScriptIcon(
              icon: item.icon,
              packageDir: item.script.packageDir,
              size: metrics.iconSize,
            ),
            label: item.label(language),
            tooltip: item.description(language),
            onPressed: () => onRun(item),
          ),
      ],
    ),
  ];
}
