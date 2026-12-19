import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/script_manifest.dart';

class ScriptValidationException implements Exception {
  final String message;

  const ScriptValidationException(this.message);

  @override
  String toString() => message;
}

/// 解析并校验 script.json。支持 schemaVersion 1（旧版单菜单）与 2（多动作 actions）。
class ScriptManifestParser {
  static const int currentSchemaVersion = 2;
  static const int legacySchemaVersion = 1;
  static const List<int> supportedSchemaVersions = [1, 2];
  static const String manifestFileName = 'script.json';

  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{2,63}$');
  static final RegExp _actionIdPattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$',
  );

  static const Set<String> _reservedWindowsNames = {
    'con',
    'prn',
    'aux',
    'nul',
    'com1',
    'com2',
    'com3',
    'com4',
    'com5',
    'com6',
    'com7',
    'com8',
    'com9',
    'lpt1',
    'lpt2',
    'lpt3',
    'lpt4',
    'lpt5',
    'lpt6',
    'lpt7',
    'lpt8',
    'lpt9',
  };

  static const Set<String> _allowedIconExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.svg',
    '.ico',
  };

  /// 读取并解析包目录下的 script.json。
  static ScriptManifest parsePackage(String packageDir) {
    final file = File(p.join(packageDir, manifestFileName));
    if (!file.existsSync()) {
      throw const ScriptValidationException('缺少 script.json');
    }
    String text;
    try {
      text = file.readAsStringSync(encoding: utf8);
    } catch (e) {
      throw ScriptValidationException('无法读取 script.json：$e');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (e) {
      throw ScriptValidationException('script.json 不是合法 JSON：$e');
    }
    if (decoded is! Map) {
      throw const ScriptValidationException('script.json 顶层必须是对象');
    }
    return parseMap(Map<String, dynamic>.from(decoded), packageDir: packageDir);
  }

  static ScriptManifest parseMap(
    Map<String, dynamic> raw, {
    String? packageDir,
  }) {
    final schema = _readInt(raw, 'schemaVersion', required: true);
    if (schema == null || !supportedSchemaVersions.contains(schema)) {
      throw ScriptValidationException(
        '不支持的 script.json schemaVersion：$schema（当前支持 1、2）',
      );
    }

    final id = _readString(raw, 'id', required: true);
    if (id == null || !_idPattern.hasMatch(id)) {
      throw const ScriptValidationException(
        'id 必须为 3-64 位小写字母、数字、点、下划线或连字符，且以字母或数字开头',
      );
    }
    if (_reservedWindowsNames.contains(id.split('.').first) ||
        _reservedWindowsNames.contains(id)) {
      throw const ScriptValidationException('id 不能使用 Windows 保留名称');
    }

    final version = _readString(raw, 'version', required: true);
    if (version == null) {
      throw const ScriptValidationException('缺少 version');
    }

    final name = LocalizedText.tryParse(raw['name']);
    if (name == null) {
      throw const ScriptValidationException('name 必须是非空字符串或本地化对象');
    }

    LocalizedText? description;
    if (raw['description'] != null) {
      description = LocalizedText.tryParse(raw['description']);
      if (description == null) {
        throw const ScriptValidationException('description 格式无效');
      }
    }

    final entry = _readString(raw, 'entry', required: true);
    final cleanEntry = _validateRelativePath(entry, 'entry');
    if (packageDir != null) {
      final entryFile = File(p.join(packageDir, cleanEntry));
      if (!_isInsideDir(packageDir, entryFile.path)) {
        throw const ScriptValidationException('entry 超出脚本目录');
      }
      if (!entryFile.existsSync()) {
        throw ScriptValidationException('入口文件不存在：$cleanEntry');
      }
    }

    final icon = _parseIcon(raw['icon'], packageDir);

    final executionMode = _parseExecution(raw['execution']);
    final inputs = _parseInputs(raw['inputs']);

    final List<ScriptMenuRegistration> menus;
    final List<ScriptAction> actions;
    if (schema == legacySchemaVersion) {
      if (raw['actions'] != null) {
        throw const ScriptValidationException(
          'actions 需要 schemaVersion 2；schemaVersion 1 请继续使用 menus',
        );
      }
      menus = _parseMenus(
        raw['menus'],
        prefix: 'menus',
        packageDir: packageDir,
      );
      actions = const [];
    } else {
      if (raw['menus'] != null) {
        throw const ScriptValidationException(
          'schemaVersion 2 请使用 actions 声明菜单项，不支持顶层 menus',
        );
      }
      menus = const [];
      actions = _parseActions(
        raw['actions'],
        scriptInputs: inputs,
        scriptDescription: description,
        scriptIcon: icon,
        scriptExecutionMode: executionMode,
        packageDir: packageDir,
      );
    }

    return ScriptManifest(
      schemaVersion: schema,
      id: id,
      version: version,
      name: name,
      description: description,
      entry: cleanEntry,
      icon: icon,
      executionMode: executionMode,
      menus: menus,
      inputs: inputs,
      actions: actions,
      packageDir: packageDir,
    );
  }

  static ScriptExecMode _parseExecution(
    dynamic raw, {
    String prefix = 'execution',
  }) {
    if (raw is! Map) {
      throw ScriptValidationException('$prefix 必须是对象，例如 {"mode": "result"}');
    }
    final mode = raw['mode'];
    switch (mode) {
      case 'result':
        return ScriptExecMode.result;
      case 'terminal':
        return ScriptExecMode.terminal;
      case 'silent':
        return ScriptExecMode.silent;
      default:
        throw ScriptValidationException(
          '$prefix.mode 必须是 result、terminal 或 silent',
        );
    }
  }

  static List<ScriptAction> _parseActions(
    dynamic raw, {
    required List<ScriptInputDef> scriptInputs,
    required LocalizedText? scriptDescription,
    required ScriptIconSpec scriptIcon,
    required ScriptExecMode scriptExecutionMode,
    required String? packageDir,
  }) {
    if (raw == null) {
      throw const ScriptValidationException('schemaVersion 2 缺少 actions');
    }
    if (raw is! List) {
      throw const ScriptValidationException('actions 必须是数组');
    }
    if (raw.isEmpty) {
      throw const ScriptValidationException('actions 不能为空数组');
    }
    final seenIds = <String>{};
    final result = <ScriptAction>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final prefix = 'actions[$i]';
      if (item is! Map) {
        throw ScriptValidationException('$prefix 必须是对象');
      }
      final idRaw = item['id'];
      final id = idRaw is String ? idRaw.trim() : '';
      if (id.isEmpty || !_actionIdPattern.hasMatch(id)) {
        throw ScriptValidationException(
          '$prefix.id 必须以字母或数字开头，长度 1-64，只能包含字母、数字、下划线、点和连字符',
        );
      }
      if (!seenIds.add(id)) {
        throw ScriptValidationException('$prefix.id 重复：$id');
      }
      final label = LocalizedText.tryParse(item['label']);
      if (label == null) {
        throw ScriptValidationException('$prefix.label 不能为空');
      }

      LocalizedText? descriptionOverride;
      if (item['description'] != null) {
        descriptionOverride = LocalizedText.tryParse(item['description']);
        if (descriptionOverride == null) {
          throw ScriptValidationException('$prefix.description 格式无效');
        }
      }

      ScriptIconSpec? iconOverride;
      if (item['icon'] != null) {
        iconOverride = _parseIcon(item['icon'], packageDir);
      }

      List<ScriptInputDef> inputs = scriptInputs;
      if (item['inputs'] != null) {
        inputs = _parseInputs(item['inputs'], prefix: '$prefix.inputs');
      }

      var executionMode = scriptExecutionMode;
      if (item['execution'] != null) {
        executionMode = _parseExecution(
          item['execution'],
          prefix: '$prefix.execution',
        );
      }

      final rawMenus = item['menus'];
      if (rawMenus == null) {
        throw ScriptValidationException('$prefix 缺少 menus');
      }
      if (rawMenus is! List || rawMenus.isEmpty) {
        throw ScriptValidationException('$prefix.menus 必须是非空数组');
      }
      final menus = _parseMenus(
        rawMenus,
        prefix: '$prefix.menus',
        packageDir: packageDir,
      );

      result.add(
        ScriptAction(
          id: id,
          label: label,
          description: descriptionOverride ?? scriptDescription,
          icon: iconOverride ?? scriptIcon,
          inputs: inputs,
          executionMode: executionMode,
          menus: menus,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  static ScriptIconSpec _parseIcon(dynamic raw, String? packageDir) {
    if (raw == null) return const ScriptIconSpec.builtin('extension');
    if (raw is String) {
      // 便捷写法："image" 或相对路径。
      final value = raw.trim();
      if (value.contains('/') || value.contains('\\') || value.contains('.')) {
        return _parseIconFile(value, packageDir);
      }
      raw = {'type': 'builtin', 'name': value};
    }
    if (raw is! Map) {
      throw const ScriptValidationException('icon 格式无效');
    }
    final type = raw['type'];
    if (type == 'builtin') {
      final name = raw['name'];
      if (name is! String || !kBuiltinScriptIconNames.contains(name)) {
        throw ScriptValidationException('未知的内置图标：$name');
      }
      return ScriptIconSpec.builtin(name);
    }
    if (type == 'file') {
      final path = raw['path'];
      if (path is! String) {
        throw const ScriptValidationException('icon.path 必须是字符串');
      }
      return _parseIconFile(path, packageDir);
    }
    throw const ScriptValidationException('icon.type 必须是 builtin 或 file');
  }

  static ScriptIconSpec _parseIconFile(String rawPath, String? packageDir) {
    final clean = _validateRelativePath(rawPath, 'icon.path');
    final ext = p.posix.extension(clean).toLowerCase();
    if (!_allowedIconExtensions.contains(ext)) {
      throw ScriptValidationException(
        '不支持的图标格式：$ext（支持 png/jpg/webp/gif/svg/ico）',
      );
    }
    if (packageDir != null) {
      final file = File(p.join(packageDir, clean));
      if (!_isInsideDir(packageDir, file.path)) {
        throw const ScriptValidationException('icon.path 超出脚本目录');
      }
      if (!file.existsSync()) {
        throw ScriptValidationException('图标文件不存在：$clean');
      }
    }
    return ScriptIconSpec.file(clean);
  }

  static List<ScriptMenuRegistration> _parseMenus(
    dynamic raw, {
    String prefix = 'menus',
    String? packageDir,
  }) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw ScriptValidationException('$prefix 必须是数组');
    }
    final result = <ScriptMenuRegistration>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final itemPrefix = '$prefix[$i]';
      if (item is! Map) {
        throw ScriptValidationException('$itemPrefix 必须是对象');
      }

      LocalizedText? labelOverride;
      if (item['label'] != null) {
        labelOverride = LocalizedText.tryParse(item['label']);
        if (labelOverride == null) {
          throw ScriptValidationException('$itemPrefix.label 必须是非空字符串或本地化对象');
        }
      }
      LocalizedText? descriptionOverride;
      if (item['description'] != null) {
        descriptionOverride = LocalizedText.tryParse(item['description']);
        if (descriptionOverride == null) {
          throw ScriptValidationException('$itemPrefix.description 格式无效');
        }
      }
      ScriptIconSpec? iconOverride;
      if (item['icon'] != null) {
        iconOverride = _parseIcon(item['icon'], packageDir);
      }

      final locationName = item['location'];
      ScriptMenuLocation location;
      switch (locationName) {
        case 'toolbar':
          location = ScriptMenuLocation.toolbar;
          break;
        case 'grid':
          location = ScriptMenuLocation.grid;
          break;
        case 'filePanel':
          location = ScriptMenuLocation.filePanel;
          break;
        default:
          throw ScriptValidationException(
            '$itemPrefix.location 必须是 toolbar、grid 或 filePanel',
          );
      }

      if (location == ScriptMenuLocation.toolbar) {
        if (item['target'] != null) {
          throw ScriptValidationException('$itemPrefix：toolbar 注册不需要 target');
        }
        result.add(
          ScriptMenuRegistration(
            location: location,
            label: labelOverride,
            description: descriptionOverride,
            icon: iconOverride,
          ),
        );
        continue;
      }

      final targetName = item['target'];
      ScriptTargetKind target;
      switch (targetName) {
        case 'item':
          target = ScriptTargetKind.item;
          break;
        case 'dir':
          target = ScriptTargetKind.dir;
          break;
        case 'file':
          target = ScriptTargetKind.file;
          break;
        default:
          throw ScriptValidationException(
            '$itemPrefix.target 必须是 item、dir 或 file',
          );
      }
      if (location == ScriptMenuLocation.filePanel &&
          target != ScriptTargetKind.file) {
        throw ScriptValidationException(
          '$itemPrefix：filePanel 只支持 target=file',
        );
      }

      String? itemType;
      if (item['type'] != null) {
        if (target != ScriptTargetKind.item) {
          throw ScriptValidationException(
            '$itemPrefix：只有 target=item 支持 type 过滤',
          );
        }
        final t = item['type'];
        if (t is! String || t.trim().isEmpty) {
          throw ScriptValidationException('$itemPrefix.type 必须是非空字符串');
        }
        final cleaned = t.trim().toLowerCase();
        itemType = cleaned == '*' ? null : cleaned;
      }

      var extensions = const <String>[];
      if (item['extensions'] != null) {
        if (target != ScriptTargetKind.file) {
          throw ScriptValidationException(
            '$itemPrefix：只有 target=file 支持 extensions 过滤',
          );
        }
        final v = item['extensions'];
        if (v is! List || v.any((e) => e is! String)) {
          throw ScriptValidationException('$itemPrefix.extensions 必须是字符串数组');
        }
        final extList = <String>[];
        for (final e in v.cast<String>()) {
          var ext = e.trim().toLowerCase();
          while (ext.startsWith('.')) {
            ext = ext.substring(1);
          }
          if (ext.isEmpty) {
            throw ScriptValidationException('$itemPrefix.extensions 不能包含空后缀');
          }
          extList.add(ext);
        }
        extensions = List.unmodifiable(extList);
      }

      result.add(
        ScriptMenuRegistration(
          location: location,
          target: target,
          itemType: itemType,
          extensions: extensions,
          label: labelOverride,
          description: descriptionOverride,
          icon: iconOverride,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  static List<ScriptInputDef> _parseInputs(
    dynamic raw, {
    String prefix = 'inputs',
  }) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw ScriptValidationException('$prefix 必须是数组');
    }
    final keys = <String>{};
    final result = <ScriptInputDef>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final itemPrefix = '$prefix[$i]';
      if (item is! Map) {
        throw ScriptValidationException('$itemPrefix 必须是对象');
      }
      final key = item['key'];
      if (key is! String ||
          !RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(key)) {
        throw ScriptValidationException(
          '$itemPrefix.key 必须以字母或下划线开头，只能包含字母、数字、下划线',
        );
      }
      if (!keys.add(key)) {
        throw ScriptValidationException('$itemPrefix.key 重复：$key');
      }
      final typeRaw = item['type'];
      ScriptInputType type;
      switch (typeRaw) {
        case 'text':
          type = ScriptInputType.text;
          break;
        case 'textarea':
          type = ScriptInputType.textarea;
          break;
        case 'number':
          type = ScriptInputType.number;
          break;
        case 'boolean':
          type = ScriptInputType.boolean;
          break;
        case 'select':
          type = ScriptInputType.select;
          break;
        default:
          throw ScriptValidationException(
            '$itemPrefix.type 必须是 text、textarea、number、boolean 或 select',
          );
      }
      final label = LocalizedText.tryParse(item['label']);
      if (label == null) {
        throw ScriptValidationException('$itemPrefix.label 不能为空');
      }
      LocalizedText? description;
      if (item['description'] != null) {
        description = LocalizedText.tryParse(item['description']);
        if (description == null) {
          throw ScriptValidationException('$itemPrefix.description 格式无效');
        }
      }
      LocalizedText? placeholder;
      if (item['placeholder'] != null) {
        placeholder = LocalizedText.tryParse(item['placeholder']);
        if (placeholder == null) {
          throw ScriptValidationException('$itemPrefix.placeholder 格式无效');
        }
      }
      final required = item['required'] == true;
      final defaultValue = item['default'];
      double? min;
      double? max;
      if (item['min'] != null) {
        if (item['min'] is! num) {
          throw ScriptValidationException('$itemPrefix.min 必须是数字');
        }
        min = (item['min'] as num).toDouble();
      }
      if (item['max'] != null) {
        if (item['max'] is! num) {
          throw ScriptValidationException('$itemPrefix.max 必须是数字');
        }
        max = (item['max'] as num).toDouble();
      }
      if (min != null && max != null && min > max) {
        throw ScriptValidationException('$itemPrefix.min 不能大于 max');
      }
      int? maxLength;
      if (item['maxLength'] != null) {
        if (item['maxLength'] is! int || (item['maxLength'] as int) < 0) {
          throw ScriptValidationException('$itemPrefix.maxLength 必须是非负整数');
        }
        maxLength = item['maxLength'] as int;
      }

      final options = <ScriptInputOption>[];
      if (type == ScriptInputType.select) {
        final rawOptions = item['options'];
        if (rawOptions is! List || rawOptions.isEmpty) {
          throw ScriptValidationException(
            '$itemPrefix：select 类型必须提供非空 options',
          );
        }
        final seenValues = <String>{};
        for (var j = 0; j < rawOptions.length; j++) {
          final o = rawOptions[j];
          final op = '$itemPrefix.options[$j]';
          if (o is! Map) throw ScriptValidationException('$op 必须是对象');
          final value = o['value'];
          if (value is! String || !seenValues.add(value)) {
            throw ScriptValidationException('$op.value 必须唯一且为字符串');
          }
          final optionLabel = LocalizedText.tryParse(o['label']);
          if (optionLabel == null) {
            throw ScriptValidationException('$op.label 不能为空');
          }
          options.add(ScriptInputOption(value: value, label: optionLabel));
        }
      }

      // 校验默认值与类型。
      if (defaultValue != null) {
        switch (type) {
          case ScriptInputType.text:
          case ScriptInputType.textarea:
            if (defaultValue is! String) {
              throw ScriptValidationException('$itemPrefix.default 必须是字符串');
            }
            break;
          case ScriptInputType.number:
            if (defaultValue is! num) {
              throw ScriptValidationException('$itemPrefix.default 必须是数字');
            }
            final n = defaultValue.toDouble();
            if ((min != null && n < min) || (max != null && n > max)) {
              throw ScriptValidationException(
                '$itemPrefix.default 超出 min/max 范围',
              );
            }
            break;
          case ScriptInputType.boolean:
            if (defaultValue is! bool) {
              throw ScriptValidationException('$itemPrefix.default 必须是布尔值');
            }
            break;
          case ScriptInputType.select:
            if (defaultValue is! String ||
                !options.any((o) => o.value == defaultValue)) {
              throw ScriptValidationException('$itemPrefix.default 必须是某个选项值');
            }
            break;
        }
      }

      result.add(
        ScriptInputDef(
          key: key,
          type: type,
          label: label,
          description: description,
          placeholder: placeholder,
          required: required,
          defaultValue: defaultValue,
          min: min,
          max: max,
          maxLength: maxLength,
          options: List.unmodifiable(options),
        ),
      );
    }
    return List.unmodifiable(result);
  }

  static String _validateRelativePath(String? raw, String field) {
    if (raw == null || raw.trim().isEmpty) {
      throw ScriptValidationException('缺少 $field');
    }
    final normalized = raw.replaceAll('\\', '/').trim();
    if (normalized.startsWith('/') ||
        RegExp(r'^[A-Za-z]:').hasMatch(normalized) ||
        normalized == '..' ||
        normalized.startsWith('../') ||
        normalized.contains('/../') ||
        normalized.endsWith('/..')) {
      throw ScriptValidationException('$field 必须是包内相对路径');
    }
    final clean = p.posix.normalize(normalized);
    if (clean == '.' || clean.startsWith('../') || clean.contains('/../')) {
      throw ScriptValidationException('$field 路径无效');
    }
    return clean;
  }

  static bool _isInsideDir(String dir, String path) {
    final root = p.normalize(p.absolute(dir));
    final target = p.normalize(p.absolute(path));
    return p.isWithin(root, target);
  }

  static String? _readString(
    Map<String, dynamic> raw,
    String key, {
    bool required = false,
  }) {
    final v = raw[key];
    if (v == null) {
      if (required) throw ScriptValidationException('缺少 $key');
      return null;
    }
    if (v is! String || v.trim().isEmpty) {
      throw ScriptValidationException('$key 必须是非空字符串');
    }
    return v.trim();
  }

  static int? _readInt(
    Map<String, dynamic> raw,
    String key, {
    bool required = false,
  }) {
    final v = raw[key];
    if (v == null) {
      if (required) throw ScriptValidationException('缺少 $key');
      return null;
    }
    if (v is! int) {
      throw ScriptValidationException('$key 必须是整数');
    }
    return v;
  }
}
