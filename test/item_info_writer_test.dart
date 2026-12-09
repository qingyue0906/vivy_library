import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/services/item_info_writer.dart';

ItemInfo _info({String? uuid}) => ItemInfo(
  uuid: uuid,
  title: 'Test Item',
  description: 'desc',
  type: 'video',
  contentRating: 'G',
  rating: 5,
  tags: const ['tag'],
  classes: const ['class'],
);

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('vivy_info_test_');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('uuid 为空时生成，非空时保留', () {
    final generated = ItemInfoWriter.ensureUuid(_info());
    expect(generated.uuid, isNotNull);
    expect(generated.uuid, isNotEmpty);

    final kept = ItemInfoWriter.ensureUuid(_info(uuid: 'fixed-uuid'));
    expect(kept.uuid, 'fixed-uuid');
  });

  test('write 写入格式化 info.json', () async {
    final info = ItemInfoWriter.ensureUuid(_info());
    await ItemInfoWriter.write(temp.path, info);

    final file = File(p.join(temp.path, 'info.json'));
    expect(file.existsSync(), isTrue);
    final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(decoded['title'], 'Test Item');
    expect(decoded['type'], 'video');
    expect(decoded['uuid'], info.uuid);
  });
}
