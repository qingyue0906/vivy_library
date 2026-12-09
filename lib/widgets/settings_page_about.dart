part of 'settings_page.dart';

extension _SettingsPageAbout on _SettingsPageState {
  Widget _buildAboutTab() {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Text(
                  'Vivy Library',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snapshot) {
                    final version = snapshot.data?.version ?? '';
                    final build = Strings.buildVersion;
                    final display = '$version${build.isEmpty ? '' : ' $build'}';
                    return Text(
                      Strings.tn('appVersion', {'version': display}),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  Strings.t('projectUrl'),
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => SystemShell.openUrl(
                      'https://github.com/qingyue0906/vivy_library',
                    ),
                    child: Text(
                      'https://github.com/qingyue0906/vivy_library',
                      style: TextStyle(fontSize: 12, color: cs.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton(
    String label,
    IconData icon,
    VoidCallback onTap, {
    Color? color,
    String? desc,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: onTap,
            icon: Icon(icon, size: 16, color: color),
            label: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color ?? Theme.of(context).textTheme.bodyLarge?.color,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              alignment: Alignment.centerLeft,
            ),
          ),
        ),
        if (desc != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 4),
            child: Text(
              desc,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// 预设强调色（null 表示"默认"，不覆盖）。
const List<(String, Color?)> _accentPresets = [
  ('accentDefault', null),
  ('accentDeepPurple', Color(0xFF6750A4)),
  ('accentBlue', Color(0xFF007ACC)),
  ('accentIndigo', Color(0xFF3F51B5)),
  ('accentTeal', Color(0xFF00897B)),
  ('accentGreen', Color(0xFF2E7D32)),
  ('accentOrange', Color(0xFFEF6C00)),
  ('accentPink', Color(0xFFC2185B)),
  ('accentRed', Color(0xFFD32F2F)),
  ('accentAmber', Color(0xFFFFB300)),
];
