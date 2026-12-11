import 'package:flutter/widgets.dart';

import '../services/translations.dart';

/// [MaterialApp] 支持的界面 locale。
///
/// 与 [AppLocale] 一一对应，供 [MaterialApp.supportedLocales] 使用。
const List<Locale> appSupportedLocales = <Locale>[
  Locale('zh', 'CN'),
  Locale('zh', 'TW'),
  Locale('en'),
  Locale('ja'),
];

/// [AppLocale] 与 Flutter 本地化系统之间的映射。
///
/// 字体回退和 Material 内置文案都需要一个明确的 [Locale]。
/// `system` 沿用简体中文，与 [Strings] 当前的兜底行为保持一致。
extension AppLocaleMaterialX on AppLocale {
  Locale get materialLocale => switch (this) {
    AppLocale.zhHans => const Locale('zh', 'CN'),
    AppLocale.zhHant => const Locale('zh', 'TW'),
    AppLocale.en => const Locale('en'),
    AppLocale.ja => const Locale('ja'),
    AppLocale.system => const Locale('zh', 'CN'),
  };
}
