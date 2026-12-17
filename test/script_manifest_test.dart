import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/script_manifest.dart';
import 'package:vivy_library/services/scripts/python_runtime_service.dart';
import 'package:vivy_library/services/scripts/script_manifest_parser.dart';

Map<String, dynamic> _baseManifest() => {
  'schemaVersion': 1,
  'id': 'com.example.demo',
  'version': '1.0.0',
  'name': {'zh-Hans': '示例', 'en': 'Demo'},
  'description': {'en': 'Demo script'},
  'entry': 'main.py',
  'execution': {'mode': 'result'},
  'menus': [
    {'location': 'toolbar'},
    {
      'location': 'grid',
      'target': 'item',
      'type': 'Video',
    },
    {
      'location': 'grid',
      'target': 'file',
      'extensions': ['.MP4', 'mkv'],
    },
    {'location': 'grid', 'target': 'dir'},
    {
      'location': 'filePanel',
      'target': 'file',
    },
  ],
  'inputs': [
    {
      'key': 'count',
      'type': 'number',
      'label': {'en': 'Count'},
      'min': 1,
      'max': 5,
      'default': 2,
    },
    {
      'key': 'mode',
      'type': 'select',
      'label': 'Mode',
      'required': true,
      'options': [
        {'value': 'a', 'label': {'en': 'A'}},
        {'value': 'b', 'label': {'en': 'B'}},
      ],
      'default': 'b',
    },
    {'key': 'overwrite', 'type': 'boolean', 'label': 'Overwrite'},
  ],
};

void main() {
  group('ScriptManifestParser', () {
    test('解析完整配置与本地化回退', () {
      final m = ScriptManifestParser.parseMap(_baseManifest());
      expect(m.id, 'com.example.demo');
      expect(m.executionMode, ScriptExecMode.result);
      expect(m.menus.length, 5);
      expect(m.menus[1].itemType, 'video');
      expect(m.menus[2].extensions, ['mp4', 'mkv']);
      expect(m.menus[4].location, ScriptMenuLocation.filePanel);
      expect(m.inputs[0].defaultValue, 2);
      expect(m.inputs[1].defaultValue, 'b');
      expect(m.displayName('zh-Hans'), '示例');
      expect(m.displayName('zh-Hant'), '示例'); // 基础语言 zh 回退
      expect(m.displayName('ja'), 'Demo'); // 回退 en
      expect(m.icon.type, ScriptIconType.builtin);
    });

    test('拒绝非法 id、版本与不完整菜单', () {
      for (final id in ['ab', 'Bad/Id', 'COM1.foo', 'nul']) {
        final map = _baseManifest()..['id'] = id;
        expect(
          () => ScriptManifestParser.parseMap(map),
          throwsA(isA<ScriptValidationException>()),
          reason: id,
        );
      }
      final badSchema = _baseManifest()..['schemaVersion'] = 2;
      expect(
        () => ScriptManifestParser.parseMap(badSchema),
        throwsA(isA<ScriptValidationException>()),
      );
      final badMenu = _baseManifest()
        ..['menus'] = [
          {'location': 'grid', 'target': 'dir', 'type': 'video'},
        ];
      expect(
        () => ScriptManifestParser.parseMap(badMenu),
        throwsA(isA<ScriptValidationException>()),
      );
      final badPanel = _baseManifest()
        ..['menus'] = [
          {'location': 'filePanel', 'target': 'item'},
        ];
      expect(
        () => ScriptManifestParser.parseMap(badPanel),
        throwsA(isA<ScriptValidationException>()),
      );
    });

    test('拒绝越界入口与未知内置图标', () {
      final map = _baseManifest()..['entry'] = '../evil.py';
      expect(
        () => ScriptManifestParser.parseMap(map),
        throwsA(isA<ScriptValidationException>()),
      );
      final icon = _baseManifest()
        ..['icon'] = {'type': 'builtin', 'name': 'not_exists'};
      expect(
        () => ScriptManifestParser.parseMap(icon),
        throwsA(isA<ScriptValidationException>()),
      );
    });

    test('校验 select 默认值与输入 key 重复', () {
      final badDefault = _baseManifest();
      (badDefault['inputs'] as List)[1]['default'] = 'zzz';
      expect(
        () => ScriptManifestParser.parseMap(badDefault),
        throwsA(isA<ScriptValidationException>()),
      );
      final dup = _baseManifest();
      (dup['inputs'] as List).add({
        'key': 'count',
        'type': 'boolean',
        'label': 'Dup',
      });
      expect(
        () => ScriptManifestParser.parseMap(dup),
        throwsA(isA<ScriptValidationException>()),
      );
    });
  });

  group('菜单匹配', () {
    final manifest = ScriptManifestParser.parseMap(_baseManifest());
    ScriptMenuRegistration reg(int index) => manifest.menus[index];

    test('item 类型过滤为空表示全部，多选需全部匹配', () {
      expect(
        reg(1).matches(
          kind: ScriptTargetKind.item,
          itemTypes: const ['video'],
          fileExtensions: const [],
        ),
        isTrue,
      );
      expect(
        reg(1).matches(
          kind: ScriptTargetKind.item,
          itemTypes: const ['video', 'comic'],
          fileExtensions: const [],
        ),
        isFalse,
      );
      expect(
        reg(1).matches(
          kind: ScriptTargetKind.item,
          itemTypes: const ['VIDEO'],
          fileExtensions: const [],
        ),
        isTrue,
      );
    });

    test('文件后缀过滤支持大小写与前导点', () {
      expect(
        reg(2).matches(
          kind: ScriptTargetKind.file,
          itemTypes: const [],
          fileExtensions: const ['mp4', 'mkv'],
        ),
        isTrue,
      );
      expect(
        reg(2).matches(
          kind: ScriptTargetKind.file,
          itemTypes: const [],
          fileExtensions: const ['mp4', 'avi'],
        ),
        isFalse,
      );
    });

    test('目录与无过滤文件面板注册', () {
      expect(
        reg(3).matches(
          kind: ScriptTargetKind.dir,
          itemTypes: const [],
          fileExtensions: const [],
        ),
        isTrue,
      );
      expect(
        reg(4).matches(
          kind: ScriptTargetKind.file,
          itemTypes: const [],
          fileExtensions: const ['anything'],
        ),
        isTrue,
      );
    });
  });

  group('Python 官方目录解析', () {
    test('仅保留 3.9+ 稳定版本并按版本倒序', () {
      const html = '''
<a href="3.14.0/">3.14.0/</a>
<a href="3.14.0a1/">3.14.0a1/</a>
<a href="3.13.10/">3.13.10/</a>
<a href="3.13.2/">3.13.2/</a>
<a href="3.8.18/">3.8.18/</a>
<a href="3.9.0/">3.9.0/</a>
''';
      expect(
        PythonRuntimeService.parseOfficialVersionList(html),
        ['3.14.0', '3.13.10', '3.13.2', '3.9.0'],
      );
    });
  });

  test('docs/scripts/examples 下的示例包全部有效', () {
    final examplesDir = Directory('docs/scripts/examples');
    expect(examplesDir.existsSync(), isTrue);
    final dirs = examplesDir.listSync().whereType<Directory>().toList();
    expect(dirs.length, greaterThanOrEqualTo(3));
    final ids = <String>{};
    for (final dir in dirs) {
      final manifest = ScriptManifestParser.parsePackage(dir.path);
      final folder = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      expect(manifest.id, endsWith(folder));
      expect(ids.add(manifest.id), isTrue);
      expect(manifest.menus, isNotEmpty);
      expect(File('${dir.path}/requirements.txt').existsSync(), isFalse);
    }
  });

  test('LocalizedText JSON 往返', () {
    final t = LocalizedText.tryParse(jsonDecode('{"en":"A","ja":"B"}'))!;
    expect(t.resolve('ja'), 'B');
    expect(t.resolve('zh-Hans'), 'A');
  });
}
