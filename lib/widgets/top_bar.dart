import 'package:flutter/material.dart';
import '../providers/library_state.dart';
import '../services/scripts/script_context_builder.dart';
import '../services/scripts/script_service.dart';
import '../services/translations.dart';
import 'app_context_menu.dart';
import 'compact_level.dart';
import 'scripts/script_icon.dart';
import 'scripts/script_launcher.dart';

class TopBar extends StatelessWidget {
  final LibraryState state;
  final ScriptService scriptService;
  final TextEditingController searchController;
  final VoidCallback onSettingsTap;
  final VoidCallback? onManageScriptsTap;
  final VoidCallback? onGridDisplayTap;
  final VoidCallback? onFilterTap;

  const TopBar({
    super.key,
    required this.state,
    required this.scriptService,
    required this.searchController,
    required this.onSettingsTap,
    this.onManageScriptsTap,
    this.onGridDisplayTap,
    this.onFilterTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        const Spacer(),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 200 * c),
          child: _buildSearchField(context, c),
        ),
        SizedBox(width: 2 * c),
        _buildSortFieldDropdown(context, c),
        SizedBox(width: 2 * c),
        _buildSortOrderButton(c),
        SizedBox(width: 2 * c),
        _buildRefreshButton(c),
        SizedBox(width: 2 * c),
        _buildGridDisplayButton(c),
        SizedBox(width: 2 * c),
        _buildFilterButton(context, c),
        SizedBox(width: 2 * c),
        _buildScriptButton(context, c),
        SizedBox(width: 2 * c),
        IconButton(
          icon: Icon(Icons.settings, size: 14 * c, color: cs.onSurfaceVariant),
          tooltip: Strings.t('settingsTooltip'),
          onPressed: onSettingsTap,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints(minWidth: 24 * c, minHeight: 24 * c),
        ),
      ],
    );
  }

  Widget _buildSearchField(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 24 * c,
      child: TextField(
        controller: searchController,
        style: TextStyle(color: cs.onSurface, fontSize: 11 * c),
        decoration: InputDecoration(
          hintText: Strings.t('searchHint'),
          hintStyle: TextStyle(color: cs.onSurfaceVariant, fontSize: 11 * c),
          prefixIcon: Icon(
            Icons.search,
            size: 12 * c,
            color: cs.onSurfaceVariant,
          ),
          isDense: true,
          filled: true,
          fillColor: cs.brightness == Brightness.light
              ? Colors.white
              : cs.surfaceContainer,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 6 * c,
            vertical: 2 * c,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12 * c),
            borderSide: BorderSide(color: cs.outlineVariant, width: 1),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12 * c),
            borderSide: BorderSide(color: cs.outlineVariant, width: 1),
          ),
          suffixIcon: state.searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(
                    Icons.clear,
                    size: 12 * c,
                    color: cs.onSurfaceVariant,
                  ),
                  onPressed: () {
                    state.setSearchQuery('');
                    searchController.clear();
                  },
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(
                    minWidth: 18 * c,
                    minHeight: 18 * c,
                  ),
                )
              : null,
        ),
        onChanged: state.setSearchQuery,
      ),
    );
  }

  Widget _buildSortFieldDropdown(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    final labels = {
      SortField.name: Strings.t('sortName'),
      SortField.size: Strings.t('sortSize'),
      SortField.date: Strings.t('sortDate'),
    };
    return SizedBox(
      height: 22 * c,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(4 * c),
        child: PopupMenuButton<String>(
          tooltip: Strings.t('sortMethod'),
          initialValue: state.sortField.name,
          onSelected: (val) {
            final f = SortField.values.firstWhere((e) => e.name == val);
            state.setSortField(f);
          },
          offset: const Offset(0, 24),
          color: cs.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: BorderSide(color: cs.outlineVariant, width: 0.5),
          ),
          constraints: BoxConstraints(minWidth: 60 * c, maxWidth: 130 * c),
          itemBuilder: (_) => [
            for (final e in labels.entries)
              PopupMenuItem<String>(
                value: e.key.name,
                height: 22 * c,
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 10 * c,
                    color: e.key == state.sortField ? cs.primary : cs.onSurface,
                    fontWeight: e.key == state.sortField
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
            PopupMenuDivider(height: 1),
            PopupMenuItem<String>(
              height: 22 * c,
              padding: EdgeInsets.zero,
              child: StatefulBuilder(
                builder: (ctx, setMenuState) => Row(
                  children: [
                    const SizedBox(width: 12),
                    Text(
                      Strings.t('grouping'),
                      style: TextStyle(fontSize: 10 * c, color: cs.onSurface),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 18 * c,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Switch(
                          value: state.groupingEnabled,
                          onChanged: (v) {
                            state.setGroupingEnabled(v);
                            setMenuState(() {});
                          },
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ],
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 4 * c),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  labels[state.sortField] ?? '',
                  style: TextStyle(fontSize: 10 * c, color: cs.onSurface),
                ),
                Icon(
                  Icons.arrow_drop_down,
                  size: 14 * c,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSortOrderButton(double c) {
    final isAsc = state.sortOrder == SortOrder.ascending;
    return IconButton(
      tooltip: isAsc ? Strings.t('sortAsc') : Strings.t('sortDesc'),
      icon: Icon(
        isAsc ? Icons.arrow_upward : Icons.arrow_downward,
        size: 12 * c,
      ),
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 22 * c, minHeight: 22 * c),
      onPressed: state.toggleSortOrder,
    );
  }

  Widget _buildRefreshButton(double c) {
    // 快照模式无刷新概念，隐藏按钮
    if (state.isSnapshotMode) return const SizedBox.shrink();
    return IconButton(
      tooltip: Strings.t('refreshTooltip'),
      icon: Icon(Icons.refresh, size: 14 * c),
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 22 * c, minHeight: 22 * c),
      onPressed: () => state.rescan(),
    );
  }

  Widget _buildGridDisplayButton(double c) {
    if (onGridDisplayTap == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: Strings.t('gridDisplaySettings'),
      icon: Icon(Icons.view_module, size: 14 * c),
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 22 * c, minHeight: 22 * c),
      onPressed: onGridDisplayTap,
    );
  }

  /// 右上角脚本按钮：点击后展开与右键菜单同款的脚本菜单。
  Widget _buildScriptButton(BuildContext context, double c) {
    final cs = Theme.of(context).colorScheme;
    return Builder(
      builder: (buttonContext) => IconButton(
        tooltip: Strings.t('scriptToolbarTooltip'),
        icon: Icon(
          Icons.extension_outlined,
          size: 14 * c,
          color: cs.onSurfaceVariant,
        ),
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(minWidth: 22 * c, minHeight: 22 * c),
        onPressed: () => _openScriptMenu(buttonContext, c),
      ),
    );
  }

  Future<void> _openScriptMenu(BuildContext buttonContext, double c) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset(0, box.size.height + 2));
    final metrics = AppContextMenuMetrics.compact(c);
    final language = Strings.languageTag;
    final scripts = state.isSnapshotMode
        ? const <InstalledScript>[]
        : scriptService.scriptsForMenu(
            location: ScriptMenuLocation.toolbar,
            language: language,
          );
    final children = <Widget>[];
    if (state.isSnapshotMode) {
      children.add(
        appContextMenuDisabledItem(
          metrics: metrics,
          icon: Icons.lock_outline,
          label: Strings.t('scriptSnapshotDisabled'),
        ),
      );
    } else if (scripts.isEmpty) {
      children.add(
        appContextMenuDisabledItem(
          metrics: metrics,
          icon: Icons.extension_off_outlined,
          label: Strings.t('scriptMenuEmpty'),
        ),
      );
      if (onManageScriptsTap != null) {
        children.add(appContextMenuDivider(buttonContext, metrics));
        children.add(
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.settings_outlined,
            label: Strings.t('scriptManageOpen'),
            onPressed: onManageScriptsTap!,
          ),
        );
      }
    } else {
      for (final script in scripts) {
        children.add(
          appContextMenuItem(
            metrics: metrics,
            iconWidget: ScriptIcon(
              icon: script.manifest.icon,
              packageDir: script.packageDir,
              size: metrics.iconSize,
            ),
            label: script.manifest.displayName(language),
            tooltip: script.manifest.displayDescription(language),
            onPressed: () {
              ScriptLauncher(service: scriptService, state: state).launch(
                buttonContext,
                script,
                location: ScriptMenuLocation.toolbar,
                target: const ScriptTargetData(),
              );
            },
          ),
        );
      }
      if (onManageScriptsTap != null) {
        children.add(appContextMenuDivider(buttonContext, metrics));
        children.add(
          appContextMenuItem(
            metrics: metrics,
            icon: Icons.settings_outlined,
            label: Strings.t('scriptManageOpen'),
            onPressed: onManageScriptsTap!,
          ),
        );
      }
    }
    await showAppContextMenu(
      context: buttonContext,
      position: pos,
      metrics: metrics,
      children: children,
    );
  }

  /// 内容筛选按钮（位于网格显示设置与设置之间）；筛选非默认全选时高亮。
  Widget _buildFilterButton(BuildContext context, double c) {
    if (onFilterTap == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final active = !state.itemFilter.isAll;
    return IconButton(
      tooltip: active
          ? '${Strings.t('contentFilter')} (${Strings.t('filterActive')})'
          : Strings.t('contentFilter'),
      icon: Icon(
        Icons.filter_list,
        size: 14 * c,
        color: active ? cs.primary : cs.onSurfaceVariant,
      ),
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 22 * c, minHeight: 22 * c),
      onPressed: onFilterTap,
    );
  }
}
