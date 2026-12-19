import 'script_installed.dart';
import 'script_manifest.dart';

/// 菜单里实际显示并触发的一个菜单项：某个脚本的某个动作在某处命中。
///
/// 标题/说明/图标依次取“注册项位置级覆盖 → 动作定义 → 脚本级默认”。
class ScriptMenuItem {
  final InstalledScript script;
  final ScriptAction action;
  final ScriptMenuRegistration registration;

  const ScriptMenuItem({
    required this.script,
    required this.action,
    required this.registration,
  });

  String get scriptId => script.id;
  String get actionId => action.id;

  String label(String language) =>
      registration.label?.resolve(language) ?? action.label.resolve(language);

  String description(String language) =>
      registration.description?.resolve(language) ??
      action.description?.resolve(language) ??
      '';

  ScriptIconSpec get icon => registration.icon ?? action.icon;

  List<ScriptInputDef> get inputs => action.inputs;
  ScriptExecMode get executionMode => action.executionMode;
}
