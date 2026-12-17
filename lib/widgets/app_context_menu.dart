import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 右键/上下文菜单的尺寸指标，对应原先 `showMenu` 的紧凑尺寸档位。
///
/// 网格区随 [CompactLevel] 缩放用 [AppContextMenuMetrics.compact]，
/// 文件浏览面板保持固定字号/行高用 [regular]。
class AppContextMenuMetrics {
  final double rowHeight;
  final double fontSize;
  final double iconSize;
  final double iconGap;
  final double minWidth;
  final double maxWidth;
  final double horizontalPadding;
  final double menuVerticalPadding;
  final double dividerVerticalPadding;

  const AppContextMenuMetrics({
    required this.rowHeight,
    required this.fontSize,
    required this.iconSize,
    required this.iconGap,
    required this.minWidth,
    required this.maxWidth,
    required this.horizontalPadding,
    required this.menuVerticalPadding,
    required this.dividerVerticalPadding,
  });

  /// 网格区菜单：行高 28、字号 11、图标 13、间距 6、最小宽 150，按缩放系数 c 缩放。
  AppContextMenuMetrics.compact(double c)
    : rowHeight = 28 * c,
      fontSize = 11 * c,
      iconSize = 13 * c,
      iconGap = 6 * c,
      minWidth = 150 * c,
      maxWidth = 260 * c,
      horizontalPadding = 10 * c,
      menuVerticalPadding = 4 * c,
      dividerVerticalPadding = 3 * c;

  /// 文件浏览面板菜单：沿用原先固定的行高 32、字号 12、图标 14、间距 8。
  static const AppContextMenuMetrics regular = AppContextMenuMetrics(
    rowHeight: 32,
    fontSize: 12,
    iconSize: 14,
    iconGap: 8,
    minWidth: 150,
    maxWidth: 280,
    horizontalPadding: 12,
    menuVerticalPadding: 4,
    dividerVerticalPadding: 3,
  );
}

/// 菜单面板样式（根菜单与子菜单共用），贴近原 PopupMenu 的观感。
MenuStyle appContextMenuStyle(AppContextMenuMetrics metrics) {
  return MenuStyle(
    minimumSize: WidgetStatePropertyAll(Size(metrics.minWidth, 0)),
    maximumSize: WidgetStatePropertyAll(
      Size(metrics.maxWidth, double.infinity),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(vertical: metrics.menuVerticalPadding),
    ),
    visualDensity: VisualDensity.standard,
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
  );
}

/// 单个菜单项的按钮样式：去掉 M3 MenuItemButton 默认的 48 高与大内边距，
/// 还原紧凑行高。
ButtonStyle appContextMenuItemStyle(AppContextMenuMetrics metrics) {
  return ButtonStyle(
    // 最小宽度放在每个菜单项上，确保 Material 面板本身的固有宽度不小于
    // minWidth；否则菜单外框够宽、绘制背景却更窄，子菜单翻到左侧时
    // 会按外框对齐，露出空白间隙。
    minimumSize: WidgetStatePropertyAll(
      Size(metrics.minWidth, metrics.rowHeight),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: metrics.horizontalPadding),
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    alignment: AlignmentDirectional.centerStart,
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
  );
}

Widget _menuItemRow(
  AppContextMenuMetrics metrics, {
  IconData? icon,
  Widget? iconWidget,
  required String label,
  required bool hasSubmenu,
}) {
  // 限制菜单项内容的固有宽度，保证菜单面板不超过 maximumSize，
  // 超长名称走 ellipsis 而不是被菜单面板裁掉。
  // 子菜单项还要预留 SubmenuButton 内部箭头及其间距（12 + 箭头宽）。
  final reservedForArrow = hasSubmenu ? 12 + metrics.iconSize + 1 : 0.0;
  final maxContentWidth = math.max(
    0.0,
    metrics.maxWidth - metrics.horizontalPadding * 2 - reservedForArrow,
  );
  final iconSize = metrics.iconSize;
  final iconChild = iconWidget == null
      ? Icon(icon, size: iconSize)
      : SizedBox(width: iconSize, height: iconSize, child: iconWidget);
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxContentWidth),
    child: Row(
      children: [
        iconChild,
        SizedBox(width: metrics.iconGap),
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: metrics.fontSize),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

/// 普通菜单项（点击执行 [onPressed]，菜单自动关闭）。
///
/// [icon] 与 [iconWidget] 二选一；后者用于脚本自定义图标。
Widget appContextMenuItem({
  required AppContextMenuMetrics metrics,
  IconData? icon,
  Widget? iconWidget,
  required String label,
  String? tooltip,
  required VoidCallback onPressed,
}) {
  assert(icon != null || iconWidget != null);
  Widget row = _menuItemRow(
    metrics,
    icon: icon,
    iconWidget: iconWidget,
    label: label,
    hasSubmenu: false,
  );
  if (tooltip != null && tooltip.isNotEmpty) {
    row = Tooltip(waitDuration: Duration.zero, message: tooltip, child: row);
  }
  return MenuItemButton(
    onPressed: onPressed,
    style: appContextMenuItemStyle(metrics),
    child: row,
  );
}

/// 禁用的提示型菜单项（例如“暂无可用脚本”）。
Widget appContextMenuDisabledItem({
  required AppContextMenuMetrics metrics,
  IconData? icon,
  Widget? iconWidget,
  required String label,
}) {
  assert(icon != null || iconWidget != null);
  return MenuItemButton(
    onPressed: null,
    style: appContextMenuItemStyle(metrics),
    child: _menuItemRow(
      metrics,
      icon: icon,
      iconWidget: iconWidget,
      label: label,
      hasSubmenu: false,
    ),
  );
}

/// 带二级菜单的菜单项（悬停或点击展开 [children]）。
Widget appContextMenuSubmenu({
  required AppContextMenuMetrics metrics,
  IconData? icon,
  Widget? iconWidget,
  required String label,
  required List<Widget> children,
}) {
  assert(icon != null || iconWidget != null);
  return SubmenuButton(
    style: appContextMenuItemStyle(metrics),
    menuStyle: appContextMenuStyle(metrics),
    submenuIcon: WidgetStatePropertyAll(
      Icon(Icons.chevron_right, size: metrics.iconSize + 1),
    ),
    menuChildren: children,
    child: _menuItemRow(
      metrics,
      icon: icon,
      iconWidget: iconWidget,
      label: label,
      hasSubmenu: true,
    ),
  );
}

/// 菜单分隔线。
Widget appContextMenuDivider(
  BuildContext context,
  AppContextMenuMetrics metrics,
) {
  return Padding(
    padding: EdgeInsets.symmetric(vertical: metrics.dividerVerticalPadding),
    child: Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).dividerColor,
    ),
  );
}

/// 在全局坐标 [position] 处弹出一个 Material `MenuAnchor` 级联菜单。
///
/// 菜单内容通过 `MenuAnchor` 渲染，支持 `SubmenuButton` 二级菜单、
/// 键盘方向键导航、悬停展开以及靠近屏幕边缘时自动翻转方向。
/// 返回的 Future 在菜单关闭后完成。
Future<void> showAppContextMenu({
  required BuildContext context,
  required Offset position,
  required AppContextMenuMetrics metrics,
  required List<Widget> children,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final completer = Completer<void>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AppContextMenuHost(
      position: position,
      menuStyle: appContextMenuStyle(metrics),
      children: children,
      onClosed: () {
        if (entry.mounted) entry.remove();
        if (!completer.isCompleted) completer.complete();
      },
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

class _AppContextMenuHost extends StatefulWidget {
  final Offset position;
  final MenuStyle menuStyle;
  final List<Widget> children;
  final VoidCallback onClosed;

  const _AppContextMenuHost({
    required this.position,
    required this.menuStyle,
    required this.children,
    required this.onClosed,
  });

  @override
  State<_AppContextMenuHost> createState() => _AppContextMenuHostState();
}

class _AppContextMenuHostState extends State<_AppContextMenuHost> {
  final MenuController _controller = MenuController();
  bool _closeNotified = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.open();
    });
  }

  void _handleClose() {
    if (_closeNotified) return;
    _closeNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onClosed();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.position.dx,
      top: widget.position.dy,
      child: MenuAnchor(
        controller: _controller,
        style: widget.menuStyle,
        useRootOverlay: true,
        consumeOutsideTap: true,
        onClose: _handleClose,
        menuChildren: widget.children,
        child: const SizedBox.shrink(),
      ),
    );
  }
}
