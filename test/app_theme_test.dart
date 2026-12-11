import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/theme/app_fonts.dart';
import 'package:vivy_library/theme/app_theme.dart';
import 'package:vivy_library/utils/app_locale.dart';

void main() {
  group('AppFonts', () {
    test('简体中文使用雅黑回退', () {
      expect(AppFonts.forLocale(AppLocale.zhHans).first, 'Microsoft YaHei UI');
      expect(AppFonts.forLocale(AppLocale.system), AppFonts.zhHans);
      expect(AppFonts.forLocale(AppLocale.en), AppFonts.zhHans);
    });

    test('繁体中文使用正黑回退', () {
      expect(
        AppFonts.forLocale(AppLocale.zhHant).first,
        'Microsoft JhengHei UI',
      );
    });

    test('日文使用 Yu Gothic 回退', () {
      expect(AppFonts.forLocale(AppLocale.ja).first, 'Yu Gothic UI');
    });
  });

  group('AppLocaleMaterialX', () {
    test('AppLocale 映射为 Material Locale', () {
      expect(AppLocale.zhHans.materialLocale, const Locale('zh', 'CN'));
      expect(AppLocale.zhHant.materialLocale, const Locale('zh', 'TW'));
      expect(AppLocale.en.materialLocale, const Locale('en'));
      expect(AppLocale.ja.materialLocale, const Locale('ja'));
      expect(AppLocale.system.materialLocale, const Locale('zh', 'CN'));
    });
  });

  testWidgets('MaterialApp 的文字主题继承 CJK 回退链', (tester) async {
    late TextTheme textTheme;
    await tester.pumpWidget(
      MaterialApp(
        locale: AppLocale.zhHans.materialLocale,
        supportedLocales: appSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(locale: AppLocale.zhHans),
        home: Builder(
          builder: (context) {
            textTheme = Theme.of(context).textTheme;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(
      textTheme.labelLarge?.fontFamilyFallback,
      contains('Microsoft YaHei UI'),
    );
    expect(
      textTheme.bodyMedium?.fontFamilyFallback,
      contains('Microsoft YaHei UI'),
    );
  });

  testWidgets('PopupMenuItem 的默认文字样式继承 CJK 回退链', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: AppLocale.zhHans.materialLocale,
        supportedLocales: appSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(locale: AppLocale.zhHans),
        home: Scaffold(
          body: PopupMenuButton<String>(
            itemBuilder: (context) => const [
              PopupMenuItem<String>(
                value: 'save_version',
                child: Text('保存为过往版本'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();

    final element = tester.element(find.text('保存为过往版本'));
    final style = DefaultTextStyle.of(element).style;
    expect(style.fontFamilyFallback, contains('Microsoft YaHei UI'));
  });
}
