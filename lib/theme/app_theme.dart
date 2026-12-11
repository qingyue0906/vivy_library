import 'package:flutter/material.dart';

import '../services/translations.dart';
import 'app_fonts.dart';

/// 应用主题构造。
///
/// 字体策略统一在这里注入：菜单、按钮、Dialog、Tooltip、输入框等
/// Material 组件都从 [ThemeData] 继承字体回退链，组件内部不再单独
/// 设置字体。
abstract final class AppTheme {
  // VS Code 暗色配色
  static const _vscodeDarkSurface = Color(0xFF1E1E1E);
  static const _vscodeDarkSidebar = Color(0xFF252526);
  static const _vscodeDarkInactiveTab = Color(0xFF2D2D2D);
  static const _vscodeDarkActivityBar = Color(0xFF333333);
  static const _vscodeDarkBorder = Color(0xFF3C3C3C);
  static const _vscodeDarkText = Color(0xFFCCCCCC);
  static const _vscodeBlue = Color(0xFF007ACC);
  static const _vscodeSelection = Color(0xFF264F78);

  /// 亮色主题：默认 seed 为 deepPurple，设置强调色后改用强调色。
  static ThemeData light({Color? accent, required AppLocale locale}) =>
      ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent ?? Colors.deepPurple,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamilyFallback: AppFonts.forLocale(locale),
      );

  /// 暗色主题：默认保留 VS Code 配色（primary=蓝）。
  /// 一旦设置强调色，用强调色生成主色调，再覆盖回 VS Code 的 surface 系列，
  /// 既跟随强调色又不破坏暗色整体观感。
  static ThemeData dark({Color? accent, required AppLocale locale}) {
    if (accent == null) {
      return ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.dark(
          primary: _vscodeBlue,
          surface: _vscodeDarkSurface,
          onSurface: _vscodeDarkText,
          surfaceContainerLow: _vscodeDarkSidebar,
          surfaceContainer: _vscodeDarkInactiveTab,
          surfaceContainerHigh: _vscodeDarkActivityBar,
          surfaceContainerHighest: _vscodeDarkBorder,
          primaryContainer: _vscodeSelection,
          onPrimaryContainer: _vscodeDarkText,
          secondaryContainer: _vscodeDarkActivityBar,
          outline: _vscodeDarkBorder,
          outlineVariant: _vscodeDarkBorder,
        ),
        scaffoldBackgroundColor: _vscodeDarkSurface,
        fontFamilyFallback: AppFonts.forLocale(locale),
      );
    }
    final base = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: base.copyWith(
        surface: _vscodeDarkSurface,
        onSurface: _vscodeDarkText,
        surfaceContainerLow: _vscodeDarkSidebar,
        surfaceContainer: _vscodeDarkInactiveTab,
        surfaceContainerHigh: _vscodeDarkActivityBar,
        surfaceContainerHighest: _vscodeDarkBorder,
        primaryContainer: _vscodeSelection,
        onPrimaryContainer: _vscodeDarkText,
        secondaryContainer: _vscodeDarkActivityBar,
        outline: _vscodeDarkBorder,
        outlineVariant: _vscodeDarkBorder,
      ),
      scaffoldBackgroundColor: _vscodeDarkSurface,
      fontFamilyFallback: AppFonts.forLocale(locale),
    );
  }
}
