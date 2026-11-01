import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:vivy_library/services/subproject_service.dart';

void main() {
  group('SubprojectService', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('vivy_subprojects_');
      addTearDown(() => root.delete(recursive: true));
    });

    Future<Directory> project(
      String relative, {
      String title = '',
      String type = '',
      String define = 'item',
      String uuid = '',
    }) async {
      final dir = Directory(p.join(root.path, relative));
      await dir.create(recursive: true);
      final json = <String, dynamic>{
        'define': define,
        if (title.isNotEmpty) 'title': title,
        if (type.isNotEmpty) 'type': type,
        if (uuid.isNotEmpty) 'uuid': uuid,
      };
      await File(p.join(dir.path, 'info.json')).writeAsString(jsonEncode(json));
      return dir;
    }

    test('找到直接/穿过普通目录/穿过 dir 容器的最近项目，遇到项目停止', () async {
      await project('Direct', title: 'Direct', type: 'video', uuid: 'u1');
      await project('Plain/Deep', title: 'Deep', type: 'comic');
      await project('Container', define: 'dir', title: 'Container');
      await project('Container/Child', title: 'Child');
      await project('Hidden', define: 'hide');
      await project('Hidden/Inside', title: 'Hidden Inside');
      await project('Direct/Nested', title: 'Nested under project');
      await project('.version_history/v1', title: 'Version');
      await project('tools/Inside', title: 'Tool project');

      final result = await SubprojectService.scan(root.path);
      final titles = result.entries.map((e) => e.title).toSet();
      expect(titles, containsAll(['Direct', 'Deep', 'Child']));
      expect(titles, isNot(contains('Hidden Inside')));
      expect(titles, isNot(contains('Nested under project')));
      expect(titles, isNot(contains('Version')));
      expect(titles, isNot(contains('Tool project')));
      expect(result.truncated, isFalse);

      final direct = result.entries.firstWhere((e) => e.title == 'Direct');
      expect(direct.type, 'video');
      expect(direct.uuid, 'u1');
      expect(direct.relativePath, 'Direct');
    });

    test('超过上限时截断并标记 truncated', () async {
      for (var i = 0; i < 20; i++) {
        await project('P${i.toString().padLeft(2, '0')}', title: 'P$i');
      }

      final result = await SubprojectService.scan(root.path, limit: 16);
      expect(result.entries.length, 16);
      expect(result.truncated, isTrue);
    });
  });
}
