import 'package:flutter/material.dart';

import '../services/scripts/script_service.dart';
import '../services/translations.dart';
import 'app_context_menu.dart';
import 'scripts/script_icon.dart';

/// 构造右键菜单中的“脚本”二级菜单项。
///
/// 没有匹配脚本时返回空列表（不出现分隔线）；有脚本时返回
/// 分隔线 + “脚本”子菜单。
List<Widget> buildScriptContextMenuItems({
  required BuildContext context,
  required AppContextMenuMetrics metrics,
  required ScriptService scriptService,
  required ScriptMenuLocation location,
  required ScriptTargetKind targetKind,
  List<String> itemTypes = const [],
  List<String> fileExtensions = const [],
  required void Function(InstalledScript script) onRun,
}) {
  if (location == ScriptMenuLocation.toolbar) return const [];
  final language = Strings.languageTag;
  final scripts = scriptService.scriptsForMenu(
    location: location,
    kind: targetKind,
    itemTypes: itemTypes,
    fileExtensions: fileExtensions,
    language: language,
  );
  if (scripts.isEmpty) return const [];
  return [
    appContextMenuDivider(context, metrics),
    appContextMenuSubmenu(
      metrics: metrics,
      icon: Icons.extension_outlined,
      label: Strings.t('scripts'),
      children: [
        for (final script in scripts)
          appContextMenuItem(
            metrics: metrics,
            iconWidget: ScriptIcon(
              icon: script.manifest.icon,
              packageDir: script.packageDir,
              size: metrics.iconSize,
            ),
            label: script.manifest.displayName(language),
            tooltip: script.manifest.displayDescription(language),
            onPressed: () => onRun(script),
          ),
      ],
    ),
  ];
}
