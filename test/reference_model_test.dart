import 'package:flutter_test/flutter_test.dart';

import 'package:vivy_library/models/item_info.dart';

void main() {
  group('ItemInfo references', () {
    test('只读取 references，并去重空值', () {
      final info = ItemInfo.fromJson({
        'references': [' u1 ', 'u1', '', 'u2'],
      }, ItemInfo.hardcodedDefaults);
      expect(info.references, ['u1', 'u2']);
    });

    test('不再兼容 goto', () {
      final info = ItemInfo.fromJson({
        'goto': [
          {'uuid': 'legacy-uuid'},
          {'path': 'sub'},
        ],
      }, ItemInfo.hardcodedDefaults);
      expect(info.references, isEmpty);
    });

    test('toJson 只写 references', () {
      final json = ItemInfo.defaults('x')
          .copyWith(references: ['u1'])
          .toJson();
      expect(json['references'], ['u1']);
      expect(json.containsKey('goto'), isFalse);
    });
  });
}
