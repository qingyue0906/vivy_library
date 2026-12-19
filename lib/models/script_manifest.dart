import 'dart:convert';

/// 脚本配置支持的语言标签（BCP-47 子集）。
class ScriptLanguage {
  static const zhHans = 'zh-Hans';
  static const zhHant = 'zh-Hant';
  static const en = 'en';
  static const ja = 'ja';

  static const supported = [zhHans, zhHant, en, ja];
}

/// 本地化字符串。
///
/// 解析时同时接受 `{"zh-Hans": "...", "en": "..."}` 和普通字符串
/// （字符串等同于单语言默认值）。
class LocalizedText {
  final Map<String, String> values;

  const LocalizedText(this.values);

  static LocalizedText? tryParse(dynamic raw) {
    if (raw is String) {
      final text = raw.trim();
      return text.isEmpty ? null : LocalizedText({'en': text});
    }
    if (raw is Map) {
      final map = <String, String>{};
      for (final entry in raw.entries) {
        if (entry.value is! String) continue;
        final text = (entry.value as String).trim();
        if (text.isNotEmpty) map[entry.key.toString()] = text;
      }
      return map.isEmpty ? null : LocalizedText(map);
    }
    return null;
  }

  /// 精确语言 → 基础语言（zh-Hans → zh）→ 英文 → 任意第一项。
  String resolve(String language) {
    if (values.isEmpty) return '';
    final exact = values[language];
    if (exact != null) return exact;
    final dash = language.indexOf('-');
    if (dash > 0) {
      final base = language.substring(0, dash).toLowerCase();
      for (final e in values.entries) {
        final keyBase = e.key.split('-').first.toLowerCase();
        if (keyBase == base) return e.value;
      }
    }
    final en =
        values[ScriptLanguage.en] ??
        values.entries
            .where((e) => e.key.toLowerCase().startsWith('en'))
            .map((e) => e.value)
            .firstOrNull;
    if (en != null) return en;
    return values.values.first;
  }

  Map<String, String> toJson() => Map.unmodifiable(values);
}

enum ScriptExecMode { result, terminal, silent }

enum ScriptMenuLocation { toolbar, grid, filePanel }

enum ScriptTargetKind { item, dir, file }

class ScriptMenuRegistration {
  final ScriptMenuLocation location;

  /// toolbar 注册为 null。
  final ScriptTargetKind? target;

  /// 仅 grid/item 有效：项目类型过滤；null 表示全部。
  final String? itemType;

  /// 仅 file 目标有效：允许的后缀（小写、不带点）；空表示全部。
  final List<String> extensions;

  /// 可选的位置级显示覆盖：同一动作注册在不同位置时可以显示不同文字/说明/图标。
  final LocalizedText? label;
  final LocalizedText? description;
  final ScriptIconSpec? icon;

  const ScriptMenuRegistration({
    required this.location,
    this.target,
    this.itemType,
    this.extensions = const [],
    this.label,
    this.description,
    this.icon,
  });

  bool matches({
    required ScriptTargetKind kind,
    required Iterable<String> itemTypes,
    required Iterable<String> fileExtensions,
  }) {
    if (target != kind) return false;
    switch (kind) {
      case ScriptTargetKind.item:
        final filter = itemType?.toLowerCase();
        if (filter == null || filter.isEmpty || filter == '*') return true;
        return itemTypes.every((t) => t.toLowerCase() == filter);
      case ScriptTargetKind.file:
        if (extensions.isEmpty) return true;
        final allowed = extensions.map((e) => e.toLowerCase()).toSet();
        return fileExtensions.every(
          (e) => allowed.contains(e.toLowerCase().replaceFirst('.', '')),
        );
      case ScriptTargetKind.dir:
        return true;
    }
  }

  String describe(String language) {
    // 该方法保留给调试/测试；界面展示使用本地化标签。
    return '$location${target == null ? '' : '/${target!.name}'}'
        '${itemType == null ? '' : ':$itemType'}'
        '${extensions.isEmpty ? '' : ' (${extensions.join(',')})'}';
  }
}

enum ScriptInputType { text, textarea, number, boolean, select }

class ScriptInputOption {
  final String value;
  final LocalizedText label;

  const ScriptInputOption({required this.value, required this.label});
}

class ScriptInputDef {
  final String key;
  final ScriptInputType type;
  final LocalizedText label;
  final LocalizedText? description;
  final LocalizedText? placeholder;
  final bool required;
  final dynamic defaultValue;
  final double? min;
  final double? max;
  final int? maxLength;
  final List<ScriptInputOption> options;

  const ScriptInputDef({
    required this.key,
    required this.type,
    required this.label,
    this.description,
    this.placeholder,
    this.required = false,
    this.defaultValue,
    this.min,
    this.max,
    this.maxLength,
    this.options = const [],
  });
}

enum ScriptIconType { builtin, file }

class ScriptIconSpec {
  final ScriptIconType type;

  /// builtin 图标名称。
  final String? name;

  /// 包内相对路径。
  final String? path;

  const ScriptIconSpec.builtin(String this.name)
    : type = ScriptIconType.builtin,
      path = null;

  const ScriptIconSpec.file(String this.path)
    : type = ScriptIconType.file,
      name = null;
}

/// 可用于脚本的内置图标名称。界面层把名字映射到具体 IconData。
const List<String> kBuiltinScriptIconNames = [
  'auto_awesome',
  'book',
  'brush',
  'build',
  'cleaning_services',
  'code',
  'collections',
  'content_cut',
  'delete',
  'description',
  'download',
  'edit',
  'extension',
  'file_copy',
  'filter_alt',
  'folder',
  'folder_open',
  'image',
  'info',
  'label',
  'language',
  'list',
  'movie',
  'music_note',
  'play_arrow',
  'refresh',
  'rename_box',
  'save',
  'search',
  'settings',
  'sort',
  'star',
  'sync',
  'terminal',
  'translate',
  'upload',
  'visibility',
  'work',
  'zip',
];

/// 脚本声明的一个动作（功能）：拥有自己的标题、图标、参数表单、运行方式和菜单注册。
///
/// schemaVersion 2 的 `actions[]` 解析后字段已套用脚本级回退；
/// schemaVersion 1 旧脚本由 [ScriptManifest.effectiveActions] 包装成一个隐式动作。
class ScriptAction {
  final String id;
  final LocalizedText label;
  final LocalizedText? description;
  final ScriptIconSpec icon;
  final List<ScriptInputDef> inputs;
  final ScriptExecMode executionMode;
  final List<ScriptMenuRegistration> menus;

  const ScriptAction({
    required this.id,
    required this.label,
    this.description,
    required this.icon,
    this.inputs = const [],
    required this.executionMode,
    this.menus = const [],
  });
}

class ScriptManifest {
  final int schemaVersion;
  final String id;
  final String version;
  final LocalizedText name;
  final LocalizedText? description;
  final String entry;
  final ScriptIconSpec icon;
  final ScriptExecMode executionMode;
  final List<ScriptMenuRegistration> menus;
  final List<ScriptInputDef> inputs;

  /// schemaVersion 2 的多动作定义；schemaVersion 1 为空。
  final List<ScriptAction> actions;

  /// 安装/暂存目录（解析完成后填入，不属于 script.json）。
  final String? packageDir;

  const ScriptManifest({
    required this.schemaVersion,
    required this.id,
    required this.version,
    required this.name,
    this.description,
    required this.entry,
    required this.icon,
    required this.executionMode,
    this.menus = const [],
    this.inputs = const [],
    this.actions = const [],
    this.packageDir,
  });

  ScriptManifest withPackageDir(String dir) => ScriptManifest(
    schemaVersion: schemaVersion,
    id: id,
    version: version,
    name: name,
    description: description,
    entry: entry,
    icon: icon,
    executionMode: executionMode,
    menus: menus,
    inputs: inputs,
    actions: actions,
    packageDir: dir,
  );

  /// 对外生效的动作列表：v2 用声明的 `actions`，v1 包装为单个 `default` 动作。
  List<ScriptAction> get effectiveActions {
    if (actions.isNotEmpty) return actions;
    return [
      ScriptAction(
        id: 'default',
        label: name,
        description: description,
        icon: icon,
        inputs: inputs,
        executionMode: executionMode,
        menus: menus,
      ),
    ];
  }

  String displayName(String language) => name.resolve(language);
  String displayDescription(String language) =>
      description?.resolve(language) ?? '';

  /// 出现过的所有语言标签（用于菜单/界面辅助）。
  Set<String> get languages => {
    ...name.values.keys,
    ...?description?.values.keys,
  };

  /// 只用于测试/调试的摘要。
  Map<String, dynamic> toDebugJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'version': version,
    'name': name.values,
    'description': description?.values,
    'entry': entry,
    'execution': {'mode': executionMode.name},
    'menus': [for (final m in menus) menuRegistrationToDebugJson(m)],
    'actions': [
      for (final a in actions)
        {
          'id': a.id,
          'label': a.label.values,
          if (a.description != null) 'description': a.description!.values,
          'icon': _iconToDebugJson(a.icon),
          'execution': {'mode': a.executionMode.name},
          'inputs': [for (final i in a.inputs) i.key],
          'menus': [for (final m in a.menus) menuRegistrationToDebugJson(m)],
        },
    ],
    'inputs': [
      for (final i in inputs) {'key': i.key, 'type': i.type.name},
    ],
  };
}

Map<String, dynamic> menuRegistrationToDebugJson(ScriptMenuRegistration m) => {
  'location': m.location.name,
  if (m.target != null) 'target': m.target!.name,
  if (m.itemType != null) 'type': m.itemType,
  if (m.extensions.isNotEmpty) 'extensions': m.extensions,
  if (m.label != null) 'label': m.label!.values,
  if (m.description != null) 'description': m.description!.values,
  if (m.icon != null) 'icon': _iconToDebugJson(m.icon!),
};

Map<String, dynamic> _iconToDebugJson(ScriptIconSpec icon) => {
  'type': icon.type.name,
  if (icon.name != null) 'name': icon.name,
  if (icon.path != null) 'path': icon.path,
};

String prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);
