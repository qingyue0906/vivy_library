part of 'settings_page.dart';

extension _SettingsPageScripts on _SettingsPageState {
  Widget _buildScriptsTab() {
    return ScriptsSettingsView(scriptService: widget.scriptService);
  }
}
