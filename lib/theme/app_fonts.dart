import '../services/translations.dart';

/// Windows 上 Flutter 的 CJK 字体回退策略。
///
/// Segoe UI 不包含中文字形，Skia 会逐字符在系统字体中选择回退字体。
/// 中文字体通常没有 `FontWeight.w500`，而日文字体有 Medium/SemiBold；
/// 如果让 Skia 自己挑，可能出现同一行中文里一部分字来自日文字体、
/// 一部分字来自中文字体，导致粗细和字形不一致（例如“保存为过往版本”
/// 中的“为/过”偏细，其余汉字偏粗）。
///
/// 这里显式固定每种语言的系统字体回退链，保证同一语言的字形和字重
/// 来自同一字体族，而不是交给逐字符回退决定。
///
/// 相关上游问题：
/// - https://github.com/flutter/flutter/issues/103811
/// - https://github.com/flutter/flutter/issues/105014
abstract final class AppFonts {
  /// 简体中文优先使用 Windows 自带字体。
  static const zhHans = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'DengXian',
    'SimHei',
  ];

  /// 繁体中文优先使用 Windows 自带字体。
  static const zhHant = <String>[
    'Microsoft JhengHei UI',
    'Microsoft JhengHei',
    'MingLiU',
    'PMingLiU',
  ];

  /// 日文优先使用 Windows 自带字体。
  static const ja = <String>[
    'Yu Gothic UI',
    'Meiryo UI',
    'MS UI Gothic',
    'Yu Gothic',
  ];

  /// 返回当前界面语言对应的字体回退链。
  ///
  /// `system` 与 `en` 沿用简体中文链：界面文案默认是简体中文，
  /// 资源库条目也以中文/日文为主，这样英文界面里的 CJK 内容同样
  /// 能稳定落到同一字体族。繁体中文/日文界面使用各自的语言链。
  static List<String> forLocale(AppLocale locale) => switch (locale) {
    AppLocale.zhHant => zhHant,
    AppLocale.ja => ja,
    _ => zhHans,
  };
}
