import 'package:flutter_test/flutter_test.dart';

import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/services/settings_service.dart';

void main() {
  group('ItemInfo.isR18', () {
    ItemInfo info(String rating) =>
        ItemInfo.defaults('x').copyWith(contentRating: rating);

    test('recognizes R-18 with case and whitespace tolerance', () {
      expect(info('R-18').isR18, isTrue);
      expect(info(' r-18 ').isR18, isTrue);
    });

    test('does not treat other ratings as R-18', () {
      expect(info('').isR18, isFalse);
      expect(info('G').isR18, isFalse);
      expect(info('PG-13').isR18, isFalse);
      expect(info('R-19').isR18, isFalse);
    });
  });

  group('GridSettings.r18UnlockMode', () {
    test('defaults to always for old or missing config', () {
      expect(const GridSettings().r18UnlockMode, R18UnlockMode.always);
      expect(
        GridSettings.fromMap(const <String, dynamic>{}).r18UnlockMode,
        R18UnlockMode.always,
      );
    });

    test('round-trips through map', () {
      const settings = GridSettings(r18UnlockMode: R18UnlockMode.click);
      final restored = GridSettings.fromMap(settings.toMap());
      expect(restored.r18UnlockMode, R18UnlockMode.click);
    });

    test('copyWith preserves and overrides the unlock mode', () {
      const settings = GridSettings(r18UnlockMode: R18UnlockMode.hover);
      expect(
        settings.copyWith(displayMode: GridDisplayMode.list).r18UnlockMode,
        R18UnlockMode.hover,
      );
      expect(
        settings.copyWith(r18UnlockMode: R18UnlockMode.click).r18UnlockMode,
        R18UnlockMode.click,
      );
    });
  });
}
