import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/script_manifest.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/scripts/script_context_builder.dart';
import 'package:vivy_library/services/scripts/script_manifest_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final manifest = ScriptManifestParser.parseMap({
    'schemaVersion': 2,
    'id': 'com.example.ctx',
    'version': '1.0.0',
    'name': {'en': 'Ctx Demo'},
    'entry': 'main.py',
    'execution': {'mode': 'silent'},
    'actions': [
      {
        'id': 'add',
        'label': {'en': 'Add'},
        'menus': [
          {'location': 'grid', 'target': 'item'},
        ],
      },
    ],
  });

  test('trigger.action 写入动作 id，默认兼容 default', () {
    final state = LibraryState();
    addTearDown(state.dispose);

    Map<String, dynamic> build({String? actionId}) =>
        ScriptContextBuilder.build(
          state: state,
          manifest: manifest,
          location: ScriptMenuLocation.grid,
          target: const ScriptTargetData(kind: ScriptTargetKind.item),
          params: const {},
          dataDir: 'data',
          language: 'zh-Hans',
          appVersion: '0.1.5',
          invocationId: 'inv-1',
          actionId: actionId ?? 'default',
        );

    final addCtx = build(actionId: 'add');
    expect(addCtx['protocolVersion'], 1);
    expect(addCtx['trigger'], {'location': 'grid', 'action': 'add'});
    expect(addCtx['target']['kind'], 'item');
    expect(addCtx['script']['dataDir'], 'data');

    final defaultCtx = build();
    expect(defaultCtx['trigger'], {'location': 'grid', 'action': 'default'});
    expect(defaultCtx['library']['isSnapshot'], isFalse);
  });
}
