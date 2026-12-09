import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/translations.dart';
import '../utils/type_visuals.dart';
import 'compact_level.dart';

/// 内容筛选面板（分级 / 类型 / 来源 / 标星，类似 wallpaper engine）。
/// 每个选项是「要显示」的勾选；空白名单 = 该维度什么都不显示。
/// 改动即实时回调 [onChanged]（外部负责 setState + 持久化）。
///
/// **改单个维度一律用 [ItemFilter.copyWith]**：`ItemFilter` 的构造器给
/// `sources`/`stars` 带了默认值（为了兼容老调用点），直接 new 会把没传的
/// 维度悄悄重置成全选 —— 表现为"点一下类型 chip，来源筛选就没了"。

class FilterPanel extends StatefulWidget {
  final ItemFilter initial;
  final ValueChanged<ItemFilter> onChanged;

  const FilterPanel({
    super.key,
    required this.initial,
    required this.onChanged,
  });

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  late ItemFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initial;
  }

  void _update(ItemFilter next) {
    setState(() => _filter = next);
    widget.onChanged(next);
  }

  Set<String> _toggle(Set<String> set, String value, bool selected) {
    final updated = Set<String>.from(set);
    if (selected) {
      updated.add(value);
    } else {
      updated.remove(value);
    }
    return updated;
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    return AlertDialog(
      title: Text(Strings.t('contentFilter')),
      content: SizedBox(
        width: 360 * c,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                Strings.t('ratingSection'),
                onSelectAll: () => _update(
                  _filter.copyWith(
                    ratings: {
                      ...ItemFilter.presetRatings,
                      ItemFilter.otherSentinel,
                    },
                  ),
                ),
                onClear: () => _update(_filter.copyWith(ratings: const {})),
              ),
              SizedBox(height: 6 * c),
              Wrap(
                spacing: 6 * c,
                runSpacing: 6 * c,
                children: [
                  for (final r in ItemFilter.presetRatings)
                    _buildChip(
                      label: r,
                      selected: _filter.ratings.contains(r),
                      onTap: (v) => _update(
                        _filter.copyWith(
                          ratings: _toggle(_filter.ratings, r, v),
                        ),
                      ),
                    ),
                  _buildChip(
                    label: Strings.t('otherOption'),
                    selected: _filter.ratings.contains(
                      ItemFilter.otherSentinel,
                    ),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        ratings: _toggle(
                          _filter.ratings,
                          ItemFilter.otherSentinel,
                          v,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14 * c),
              _buildSectionHeader(
                Strings.t('typeSection'),
                onSelectAll: () => _update(
                  _filter.copyWith(
                    types: {
                      ...ItemFilter.presetTypes,
                      ItemFilter.otherSentinel,
                    },
                  ),
                ),
                onClear: () => _update(_filter.copyWith(types: const {})),
              ),
              SizedBox(height: 6 * c),
              Wrap(
                spacing: 6 * c,
                runSpacing: 6 * c,
                children: [
                  for (final t in ItemFilter.presetTypes)
                    _buildChip(
                      label: t,
                      icon: typeIcon(t),
                      iconColor: typeColor(t),
                      selected: _filter.types.contains(t),
                      onTap: (v) => _update(
                        _filter.copyWith(types: _toggle(_filter.types, t, v)),
                      ),
                    ),
                  _buildChip(
                    label: Strings.t('otherOption'),
                    selected: _filter.types.contains(ItemFilter.otherSentinel),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        types: _toggle(
                          _filter.types,
                          ItemFilter.otherSentinel,
                          v,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14 * c),
              // 来源维度：项目磁盘上有没有 `.source/`（与文件面板的
              // 「来源信息」磁贴、卡片来源徽章同一判定口径）。
              _buildSectionHeader(
                Strings.t('sourceSection'),
                onSelectAll: () => _update(
                  _filter.copyWith(sources: ItemFilter.presetSources),
                ),
                onClear: () => _update(_filter.copyWith(sources: const {})),
              ),
              SizedBox(height: 6 * c),
              Wrap(
                spacing: 6 * c,
                runSpacing: 6 * c,
                children: [
                  _buildChip(
                    label: Strings.t('filterHasSource'),
                    icon: Icons.source_outlined,
                    selected: _filter.sources.contains(ItemFilter.srcHas),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        sources: _toggle(_filter.sources, ItemFilter.srcHas, v),
                      ),
                    ),
                  ),
                  _buildChip(
                    label: Strings.t('filterNoSource'),
                    selected: _filter.sources.contains(ItemFilter.srcNone),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        sources: _toggle(
                          _filter.sources,
                          ItemFilter.srcNone,
                          v,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14 * c),
              // 标星维度：ItemInfo.star。
              _buildSectionHeader(
                Strings.t('star'),
                onSelectAll: () =>
                    _update(_filter.copyWith(stars: ItemFilter.presetStars)),
                onClear: () => _update(_filter.copyWith(stars: const {})),
              ),
              SizedBox(height: 6 * c),
              Wrap(
                spacing: 6 * c,
                runSpacing: 6 * c,
                children: [
                  _buildChip(
                    label: Strings.t('star'),
                    icon: Icons.star,
                    iconColor: Colors.amber,
                    selected: _filter.stars.contains(ItemFilter.starOn),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        stars: _toggle(_filter.stars, ItemFilter.starOn, v),
                      ),
                    ),
                  ),
                  _buildChip(
                    label: Strings.t('filterUnstarred'),
                    icon: Icons.star_border,
                    selected: _filter.stars.contains(ItemFilter.starOff),
                    onTap: (v) => _update(
                      _filter.copyWith(
                        stars: _toggle(_filter.stars, ItemFilter.starOff, v),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(Strings.t('close')),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(
    String title, {
    required VoidCallback onSelectAll,
    required VoidCallback onClear,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12 * CompactLevel.of(context),
            color: cs.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: onSelectAll,
          style: TextButton.styleFrom(
            minimumSize: Size.zero,
            padding: EdgeInsets.symmetric(horizontal: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            Strings.t('selectAll'),
            style: TextStyle(
              fontSize: 11 * CompactLevel.of(context),
              color: cs.primary,
            ),
          ),
        ),
        TextButton(
          onPressed: onClear,
          style: TextButton.styleFrom(
            minimumSize: Size.zero,
            padding: EdgeInsets.symmetric(horizontal: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            Strings.t('clearAll'),
            style: TextStyle(
              fontSize: 11 * CompactLevel.of(context),
              color: cs.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChip({
    required String label,
    required bool selected,
    required ValueChanged<bool> onTap,
    IconData? icon,
    Color? iconColor,
  }) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11 * c,
          color: selected ? cs.onPrimary : cs.onSurface,
        ),
      ),
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 14 * c,
              color: selected ? cs.onPrimary : iconColor,
            ),
      selected: selected,
      selectedColor: cs.primary,
      checkmarkColor: cs.onPrimary,
      showCheckmark: false,
      side: BorderSide(
        color: selected ? cs.primary : cs.outlineVariant,
        width: 0.5,
      ),
      onSelected: onTap,
    );
  }
}
