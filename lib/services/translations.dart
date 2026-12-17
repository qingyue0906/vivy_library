part 'translations_settings.dart';
part 'translations_library_ui.dart';
part 'translations_shell.dart';
part 'translations_players.dart';
part 'translations_readers.dart';
part 'translations_data.dart';

enum AppLocale { system, zhHans, zhHant, en, ja }

extension AppLocaleX on AppLocale {
  String get displayName {
    switch (this) {
      case AppLocale.system:
        return Strings.t('followSystem');
      case AppLocale.zhHans:
        return '中文(简体)';
      case AppLocale.zhHant:
        return '中文(繁體)';
      case AppLocale.en:
        return 'English';
      case AppLocale.ja:
        return '日本語';
    }
  }
}

class Strings {
  static AppLocale _locale = AppLocale.zhHans;

  /// 构建日期后缀（如 Build260803），由构建脚本经
  /// --dart-define=APP_VERSION=BuildyyMMdd 注入；未注入时为空。
  static const String buildVersion = String.fromEnvironment('APP_VERSION');

  static void setLocale(AppLocale locale) {
    _locale = locale;
  }

  static AppLocale get currentLocale => _locale;

  /// 传给脚本与用于解析脚本本地化文本的 BCP-47 语言标签。
  ///
  /// `system` 的界面兜底行为是简体中文，因此同样解析为 zh-Hans。
  static String get languageTag {
    switch (_locale) {
      case AppLocale.zhHans:
      case AppLocale.system:
        return 'zh-Hans';
      case AppLocale.zhHant:
        return 'zh-Hant';
      case AppLocale.en:
        return 'en';
      case AppLocale.ja:
        return 'ja';
    }
  }

  static String _key(String k, [Map<String, String>? args]) {
    final entry = _all[k];
    if (entry == null) return k;
    var v = entry[_locale] ?? entry[AppLocale.zhHans] ?? k;
    if (args != null) {
      for (final e in args.entries) {
        v = v.replaceAll('{${e.key}}', e.value);
      }
    }
    return v;
  }

  static String t(String k) => _key(k);

  static String tn(String k, Map<String, String> args) => _key(k, args);

  static const _all = <String, Map<AppLocale, String>>{
    ..._settingsStrings,
    ..._libraryUiStrings,
    ..._shellStrings,
    ..._playerStrings,
    ..._readerStrings,
    ..._dataStrings,
  };
}
