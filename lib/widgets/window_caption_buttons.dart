import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../services/translations.dart';

/// 页面标题栏右侧的最小化 / 最大化 / 全屏 / 关闭按钮组。
///
/// 两种外观：
/// - 播放器/阅读器：固定 32×32 的 [IconButton]，图标 18；
/// - 面板页：随 [scale] 缩放的 Tooltip + InkWell 按钮，图标 16。
///
/// 各页面只负责传入当前最大化/全屏状态与回调，按钮布局不再各写一份。
class WindowCaptionButtons extends StatelessWidget {
  final Color iconColor;
  final bool isMaximized;
  final VoidCallback onToggleMaximize;
  final VoidCallback onClose;

  /// 关闭按钮的翻译 key，如 `closePlayer`、`closeReader`、`closePanel`。
  final String closeTooltipKey;

  final bool showFullscreen;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;

  /// true 时使用面板页的 Tooltip + InkWell 样式（随 [scale] 缩放）。
  final bool toolbarStyle;
  final double scale;

  const WindowCaptionButtons({
    super.key,
    required this.iconColor,
    required this.isMaximized,
    required this.onToggleMaximize,
    required this.onClose,
    required this.closeTooltipKey,
    this.showFullscreen = false,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.toolbarStyle = false,
    this.scale = 1,
  });

  Widget _button(
    BuildContext context,
    IconData icon,
    String tooltip,
    VoidCallback? onTap, {
    Color? color,
  }) {
    if (!toolbarStyle) {
      return IconButton(
        icon: Icon(icon),
        color: color ?? iconColor,
        iconSize: 18,
        splashRadius: 16,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        tooltip: tooltip,
        onPressed: onTap,
      );
    }

    final effectiveColor = onTap == null
        ? iconColor.withValues(alpha: 0.3)
        : (color ?? iconColor);
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(6 * scale),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6 * scale),
          hoverColor: Theme.of(
            context,
          ).colorScheme.onSurface.withValues(alpha: 0.08),
          child: Padding(
            padding: EdgeInsets.all(8 * scale),
            child: Icon(icon, size: 16 * scale, color: effectiveColor),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gap = toolbarStyle ? SizedBox(width: 4 * scale) : const SizedBox();
    final children = <Widget>[
      _button(context, Icons.horizontal_rule, Strings.t('minimize'), () {
        windowManager.minimize();
      }),
      gap,
      _button(
        context,
        isMaximized ? Icons.crop_square : Icons.crop_16_9,
        Strings.t('maximize'),
        onToggleMaximize,
      ),
      gap,
      if (showFullscreen) ...[
        _button(
          context,
          isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
          isFullscreen ? Strings.t('exitFullscreen') : Strings.t('fullscreen'),
          onToggleFullscreen,
        ),
        gap,
      ],
      _button(
        context,
        Icons.close,
        Strings.t(closeTooltipKey),
        onClose,
        color: toolbarStyle ? Colors.red.shade400 : Colors.redAccent,
      ),
    ];
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}
