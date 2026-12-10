import 'dart:async';

import 'package:flutter/material.dart';

import '../providers/library_types.dart';
import '../services/fvp_player.dart';
import '../services/translations.dart';
import '../utils/folder_collapse.dart';
import 'smooth_scroll.dart';

/// 播放列表「扁平化」后的可见项：文件夹头或文件叶，供 ListView.builder 使用。
class PlayerFlatItem<TFile, TFolder> {
  final bool isFolder;
  final TFolder? folder;
  final TFile? file;
  final int depth;
  final bool expanded;
  final bool hasKids;

  /// 折叠文件叶的显示名；普通文件叶为 null。
  final String? displayName;

  PlayerFlatItem.folder(this.folder, this.depth, this.expanded, this.hasKids)
    : isFolder = true,
      file = null,
      displayName = null;

  PlayerFlatItem.file(this.file, this.depth)
    : isFolder = false,
      folder = null,
      expanded = false,
      hasKids = false,
      displayName = null;

  PlayerFlatItem.collapsedFile(this.file, this.depth, this.displayName)
    : isFolder = false,
      folder = null,
      expanded = false,
      hasKids = false;
}

/// 播放列表头部排序控件：字段下拉 + 升降序箭头。
class PlayerSortControls extends StatelessWidget {
  final ColorScheme cs;
  final SortField field;
  final SortOrder order;
  final ValueChanged<SortField> onFieldChanged;
  final VoidCallback onToggleOrder;

  const PlayerSortControls({
    super.key,
    required this.cs,
    required this.field,
    required this.order,
    required this.onFieldChanged,
    required this.onToggleOrder,
  });

  @override
  Widget build(BuildContext context) {
    final itemStyle = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<SortField>(
          value: field,
          underline: const SizedBox.shrink(),
          isDense: true,
          iconSize: 16,
          style: itemStyle,
          items: [
            DropdownMenuItem(
              value: SortField.name,
              child: Text(Strings.t('sortName')),
            ),
            DropdownMenuItem(
              value: SortField.size,
              child: Text(Strings.t('sortSize')),
            ),
            DropdownMenuItem(
              value: SortField.date,
              child: Text(Strings.t('sortDate')),
            ),
          ],
          onChanged: (f) {
            if (f == null || f == field) return;
            onFieldChanged(f);
          },
        ),
        IconButton(
          icon: Icon(
            order == SortOrder.ascending
                ? Icons.arrow_upward
                : Icons.arrow_downward,
          ),
          iconSize: 16,
          splashRadius: 14,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          color: cs.onSurfaceVariant,
          tooltip: order == SortOrder.ascending
              ? Strings.t('sortAsc')
              : Strings.t('sortDesc'),
          onPressed: onToggleOrder,
        ),
      ],
    );
  }
}

/// 播放列表中的文件夹头（含展开/收起）。
class PlayerPlaylistFolderTile extends StatelessWidget {
  final ColorScheme cs;
  final String name;
  final int depth;
  final bool hasKids;
  final bool expanded;
  final VoidCallback onToggle;

  const PlayerPlaylistFolderTile({
    super.key,
    required this.cs,
    required this.name,
    required this.depth,
    required this.hasKids,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: hasKids ? onToggle : null,
      child: Container(
        padding: EdgeInsets.only(
          left: 8.0 + depth * 14,
          right: 8,
          top: 4,
          bottom: 4,
        ),
        child: Row(
          children: [
            if (hasKids)
              Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                size: 16,
                color: cs.onSurfaceVariant,
              )
            else
              const SizedBox(width: 16),
            const SizedBox(width: 4),
            Icon(
              expanded ? Icons.folder_open : Icons.folder,
              size: 16,
              color: expanded ? cs.primary : Colors.amber.shade400,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                name,
                style: TextStyle(fontSize: 12, color: cs.onSurface),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 播放列表文件叶的外壳：当前项高亮、缩进、标题颜色、当前播放图标。
class PlayerPlaylistLeafShell extends StatelessWidget {
  final ColorScheme cs;
  final String? displayName;
  final String fallbackTitle;
  final bool playable;
  final bool isCurrent;
  final int depth;
  final double leadingGap;

  /// 文件图标或封面；为 null 时不渲染。
  final Widget? leading;

  /// 标题下方的附加信息行。
  final Widget? subtitle;

  final VoidCallback? onTap;

  const PlayerPlaylistLeafShell({
    super.key,
    required this.cs,
    required this.displayName,
    required this.fallbackTitle,
    required this.playable,
    required this.isCurrent,
    required this.depth,
    required this.leading,
    required this.subtitle,
    required this.onTap,
    this.leadingGap = 6,
  });

  @override
  Widget build(BuildContext context) {
    final title = displayName != null
        ? ellipsizePathMiddle(displayName!)
        : fallbackTitle;
    return Tooltip(
      message: displayName ?? fallbackTitle,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: isCurrent
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: cs.primary, width: 3)),
                  color: cs.primary.withValues(alpha: 0.16),
                )
              : null,
          padding: EdgeInsets.only(
            left: 8.0 + depth * 14 + 14,
            right: 8,
            top: 6,
            bottom: 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (leading != null) ...[leading!, SizedBox(width: leadingGap)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        color: playable
                            ? (isCurrent ? cs.primary : cs.onSurface)
                            : cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    ?subtitle,
                  ],
                ),
              ),
              if (isCurrent)
                const Icon(Icons.volume_up, size: 14, color: Colors.blue),
            ],
          ),
        ),
      ),
    );
  }
}

/// 播放列表循环模式（视频/音频共用）。
enum PlayerRepeatMode { off, all, one, shuffle }

/// 播放区与播放列表之间的可拖拽分隔条。
///
/// 常驻显示一条细线，左/右拖动通过 [onDrag] 回调上报位移量（dx），
/// 由父级换算为播放列表宽度；拖拽结束时触发 [onDragEnd]。
class PlayerResizeHandle extends StatefulWidget {
  final void Function(double dx) onDrag;
  final VoidCallback? onDragEnd;

  const PlayerResizeHandle({super.key, required this.onDrag, this.onDragEnd});

  @override
  State<PlayerResizeHandle> createState() => _PlayerResizeHandleState();
}

class _PlayerResizeHandleState extends State<PlayerResizeHandle> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanUpdate: (d) => widget.onDrag(d.delta.dx),
      onPanEnd: (_) => widget.onDragEnd?.call(),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: SizedBox(
          width: 5,
          child: Center(child: Container(width: 1, color: cs.outlineVariant)),
        ),
      ),
    );
  }
}

/// 播放进度条：独立状态，自身订阅播放位置流。
///
/// - 拖拽期间忽略外部流更新，避免父级重建打断拖拽手势导致进度条卡死；
/// - [freeze] 为 true 时暂停外部流同步（如视频切换解码器期间）；
/// - [formatTime] 由调用方决定时间文案格式（可区分毫秒/普通模式）；
/// - [timeColor] 为空时按 [overlay] 自动选择全屏浮层或窗口模式的文字颜色。
class PlayerProgressSlider extends StatefulWidget {
  final FvpPlayer player;
  final ColorScheme cs;
  final String Function(Duration) formatTime;
  final bool freeze;
  final bool overlay;
  final Color? timeColor;

  const PlayerProgressSlider(
    this.player,
    this.cs, {
    required this.formatTime,
    this.freeze = false,
    this.overlay = false,
    this.timeColor,
    super.key,
  });

  @override
  State<PlayerProgressSlider> createState() => _PlayerProgressSliderState();
}

class _PlayerProgressSliderState extends State<PlayerProgressSlider> {
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _dragging = false;
  double _dragValue = 0;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  @override
  void initState() {
    super.initState();
    _position = widget.player.state.position;
    _duration = widget.player.state.duration;
    _posSub = widget.player.positionStream.listen((p) {
      if (!_dragging && mounted && !widget.freeze) {
        setState(() => _position = p);
      }
    });
    _durSub = widget.player.durationStream.listen((d) {
      if (mounted && !widget.freeze) setState(() => _duration = d);
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration;
    final position = _dragging
        ? Duration(seconds: _dragValue.round())
        : _position;
    final max = duration.inSeconds.toDouble();
    final value = max > 0
        ? position.inSeconds.toDouble().clamp(0, max).toDouble()
        : 0.0;
    final timeColor =
        widget.timeColor ??
        (widget.overlay ? Colors.white70 : widget.cs.onSurfaceVariant);
    return Row(
      children: [
        Text(
          widget.formatTime(position),
          style: TextStyle(color: timeColor, fontSize: 11),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: value,
              max: max > 0 ? max : 1.0,
              activeColor: widget.cs.primary,
              onChangeStart: (_) => setState(() => _dragging = true),
              onChanged: (v) => setState(() => _dragValue = v),
              onChangeEnd: (v) {
                _dragging = false;
                widget.player.seek(Duration(seconds: v.round()));
              },
            ),
          ),
        ),
        Text(
          widget.formatTime(duration),
          style: TextStyle(color: timeColor, fontSize: 11),
        ),
      ],
    );
  }
}

/// 播放列表面板骨架：标题、排序控件、扫描指示、条目数、可滚动列表。
///
/// 视频/音频只负责提供条目构建器与各自的“扫描中”指示。
class PlayerPlaylistPanel extends StatelessWidget {
  final double width;
  final ColorScheme cs;
  final bool treeEmpty;
  final int entryCount;
  final Widget sortControls;
  final Widget? busyIndicator;
  final ScrollController scrollController;
  final void Function(ScrollNotification) onScroll;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const PlayerPlaylistPanel({
    super.key,
    required this.width,
    required this.cs,
    required this.treeEmpty,
    required this.entryCount,
    required this.sortControls,
    required this.busyIndicator,
    required this.scrollController,
    required this.onScroll,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      color: cs.surfaceContainerHigh,
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Icon(Icons.queue_music, size: 16, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  Strings.t('playlist'),
                  style: TextStyle(fontSize: 13, color: cs.onSurface),
                ),
                const SizedBox(width: 8),
                sortControls,
                const Spacer(),
                ?busyIndicator,
                const SizedBox(width: 8),
                Text(
                  '$entryCount',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Expanded(
            child: treeEmpty
                ? Center(
                    child: Text(
                      Strings.t('playListEmpty'),
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      onScroll(n);
                      return false;
                    },
                    child: Scrollbar(
                      controller: scrollController,
                      thumbVisibility: true,
                      child: SmoothScroll(
                        controller: scrollController,
                        builder: (context, controller, physics) =>
                            ListView.builder(
                              controller: controller,
                              physics: physics,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              itemCount: itemCount,
                              itemBuilder: itemBuilder,
                            ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
