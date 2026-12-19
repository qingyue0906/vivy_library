import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vivy_library/services/app_data_service.dart';
import 'package:vivy_library/services/scripts/script_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/widgets/scripts/script_inputs_dialog.dart';
import 'package:vivy_library/widgets/top_bar.dart';
import 'package:vivy_library/widgets/scripts/scripts_settings_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late ScriptService service;

  setUp(() async {
    Strings.setLocale(AppLocale.zhHans);
    await AppDataService.debugResetState();
    temp = await Directory.systemTemp.createTemp('vivy_scripts_ui_');
    AppDataService.debugSetBaseDir(p.join(temp.path, 'vivy_library'));
    service = ScriptService();
    await service.init();
  });

  tearDown(() async {
    service.dispose();
    await AppDataService.debugResetState();
    AppDataService.debugSetBaseDir(null);
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('脚本设置页渲染 Python 区域、脚本卡片、注册徽章和只读运行方式', (tester) async {
    await tester.runAsync(() async {
      final src = Directory(p.join(temp.path, 'src', 'com.example.ui-demo'));
      await src.create(recursive: true);
      await File(p.join(src.path, 'script.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'id': 'com.example.ui-demo',
          'version': '1.2.3',
          'name': {'zh-Hans': '界面测试脚本', 'en': 'UI Demo'},
          'description': {'zh-Hans': '用于界面渲染测试'},
          'entry': 'main.py',
          'execution': {'mode': 'silent'},
          'menus': [
            {'location': 'toolbar'},
            {'location': 'grid', 'target': 'item', 'type': 'video'},
            {
              'location': 'filePanel',
              'target': 'file',
              'extensions': ['mp4'],
            },
          ],
        }),
      );
      await File(p.join(src.path, 'main.py')).writeAsString('print("hi")\n');
      final plan = await service.prepareImport(src.path);
      await service.commitImport(plan);
      // 指向不存在的自定义路径，避免在 fake-async 测试里启动真实 Python 探针
      // （探针的 20 秒超时定时器会违反 widget 测试的 pending timer 检查）。
      await service.runtimes.selectCustom(
        p.join(temp.path, 'missing-python.exe'),
      );
    });

    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ScriptsSettingsView(scriptService: service)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Python 运行时'), findsOneWidget);
    expect(find.text('界面测试脚本'), findsOneWidget);
    expect(find.text('v1.2.3'), findsOneWidget);
    expect(find.text('右上角菜单'), findsOneWidget);
    expect(find.text('网格 · 项目（video）'), findsOneWidget);
    expect(find.text('文件面板 · 文件（mp4）'), findsOneWidget);
    expect(find.textContaining('运行方式（由 script.json 决定）: 静默'), findsOneWidget);
    // 运行方式只读，不存在旧的 execMode 下拉。
    expect(find.byType(DropdownButton<ScriptExecMode>), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右上角脚本按钮打开工具栏脚本菜单', (tester) async {
    await tester.runAsync(() async {
      final src = Directory(p.join(temp.path, 'src', 'com.example.topbar'));
      await src.create(recursive: true);
      await File(p.join(src.path, 'script.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 1,
          'id': 'com.example.topbar',
          'version': '1.0.0',
          'name': {'zh-Hans': '工具栏脚本'},
          'entry': 'main.py',
          'execution': {'mode': 'result'},
          'menus': [
            {'location': 'toolbar'},
          ],
        }),
      );
      await File(p.join(src.path, 'main.py')).writeAsString('print(1)\n');
      final plan = await service.prepareImport(src.path);
      await service.commitImport(plan);
    });
    final libraryState = LibraryState();
    final search = TextEditingController();
    addTearDown(() {
      libraryState.dispose();
      search.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            child: TopBar(
              state: libraryState,
              scriptService: service,
              searchController: search,
              onSettingsTap: () {},
              onManageScriptsTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('脚本'), findsOneWidget);
    await tester.tap(find.byTooltip('脚本'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('工具栏脚本'), findsOneWidget);
    expect(find.text('打开脚本设置'), findsWidgets);
  });

  testWidgets('参数表单按类型返回值并校验必填', (tester) async {
    Map<String, dynamic>? result;
    final inputs = [
      const ScriptInputDef(
        key: 'name',
        type: ScriptInputType.text,
        label: LocalizedText({'zh-Hans': '名称'}),
        required: true,
      ),
      const ScriptInputDef(
        key: 'count',
        type: ScriptInputType.number,
        label: LocalizedText({'zh-Hans': '数量'}),
        min: 1,
        max: 5,
        defaultValue: 2,
      ),
      const ScriptInputDef(
        key: 'flag',
        type: ScriptInputType.boolean,
        label: LocalizedText({'zh-Hans': '开关'}),
      ),
      const ScriptInputDef(
        key: 'mode',
        type: ScriptInputType.select,
        label: LocalizedText({'zh-Hans': '模式'}),
        required: true,
        options: [
          ScriptInputOption(value: 'a', label: LocalizedText({'zh-Hans': 'A'})),
          ScriptInputOption(value: 'b', label: LocalizedText({'zh-Hans': 'B'})),
        ],
        defaultValue: 'b',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => ScriptInputsDialog(
                      scriptName: 'Demo',
                      inputs: inputs,
                      language: 'zh-Hans',
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 必填项为空时不能关闭。
    await tester.tap(find.text('运行'));
    await tester.pump();
    expect(find.text('必填'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byType(TextField).first, 'hello');
    await tester.pump();
    await tester.tap(find.text('运行'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(result, {'name': 'hello', 'count': 2, 'flag': false, 'mode': 'b'});
  });

  testWidgets('schemaVersion 2：工具栏按动作/位置覆盖显示，设置页列出动作与徽章', (tester) async {
    await tester.runAsync(() async {
      final src = Directory(p.join(temp.path, 'src', 'com.example.multi-ui'));
      await src.create(recursive: true);
      await File(p.join(src.path, 'script.json')).writeAsString(
        jsonEncode({
          'schemaVersion': 2,
          'id': 'com.example.multi-ui',
          'version': '2.0.0',
          'name': {'zh-Hans': '多动作界面'},
          'entry': 'main.py',
          'execution': {'mode': 'silent'},
          'actions': [
            {
              'id': 'first',
              'label': {'zh-Hans': '动作甲'},
              'menus': [
                {
                  'location': 'toolbar',
                  'label': {'zh-Hans': '工具栏甲'},
                },
                {'location': 'grid', 'target': 'item'},
              ],
            },
            {
              'id': 'second',
              'label': {'zh-Hans': '动作乙'},
              'menus': [
                {'location': 'toolbar'},
                {'location': 'filePanel', 'target': 'file'},
              ],
            },
          ],
        }),
      );
      await File(p.join(src.path, 'main.py')).writeAsString('print(1)\n');
      final plan = await service.prepareImport(src.path);
      await service.commitImport(plan);
      // 指向不存在的自定义路径，避免设置页触发真实 Python 探针的定时器。
      await service.runtimes.selectCustom(
        p.join(temp.path, 'missing-python.exe'),
      );
    });

    final libraryState = LibraryState();
    final search = TextEditingController();
    addTearDown(() {
      libraryState.dispose();
      search.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            child: TopBar(
              state: libraryState,
              scriptService: service,
              searchController: search,
              onSettingsTap: () {},
              onManageScriptsTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('脚本'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('工具栏甲'), findsOneWidget);
    expect(find.text('动作乙'), findsOneWidget);
    expect(find.text('多动作界面'), findsNothing);

    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ScriptsSettingsView(scriptService: service)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('多动作界面'), findsOneWidget);
    expect(find.text('动作甲'), findsOneWidget);
    expect(find.text('动作乙'), findsOneWidget);
    expect(find.text('网格菜单 · 项目'), findsOneWidget);
    expect(find.text('文件面板菜单 · 文件'), findsOneWidget);
    expect(find.text('右上角菜单'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
