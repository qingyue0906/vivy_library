part of 'video_player_page.dart';

/// 播放列表中的单个文件叶（视频可点击播放；非视频灰显）。
/// 自带状态：挂载时只向 [VideoMetadataService] 登记可见性（不发起探测），
/// 元数据由页面级后台扫描按「可见优先」慢慢探测完成后，通过
/// [VideoEntry.setMeta] → [VideoEntry.metaNotifier] 通知本叶自更新，**不会触发父级整树重建**。
/// 探测与挂载彻底解耦：滚动时不会产生新探测请求，滚动纯 UI、不卡；
/// 离屏叶子卸载时注销可见性，扫描仍可在后台慢慢补齐其元数据并缓存。
class _FileLeaf extends StatefulWidget {
  final VideoEntry entry;
  final ColorScheme cs;
  final int depth;
  final bool isCurrent;

  /// 折叠文件叶的显示名（「文件夹/文件」），普通文件叶为 null（用文件名）。
  final String? displayName;

  final VoidCallback? onTap;

  const _FileLeaf({
    required Key key,
    required this.entry,
    required this.cs,
    required this.depth,
    required this.isCurrent,
    this.displayName,
    this.onTap,
  }) : super(key: key);

  @override
  State<_FileLeaf> createState() => _FileLeafState();
}

class _FileLeafState extends State<_FileLeaf> {
  @override
  void initState() {
    super.initState();
    widget.entry.metaNotifier.addListener(_onMeta);
    // 挂载即登记可见性（不发起探测）：真正的探测由页面级后台扫描按“可见优先”慢扫。
    // 探测与挂载解耦后，滚动时不再产生新探测请求，滚动纯 UI、不卡。
    VideoMetadataService.markVisible(widget.entry.path, true);
  }

  void _onMeta() {
    if (!mounted) return;
    // 若在 build 阶段被通知（如父级重建时某个探测结果返回并触发 metaNotifier），
    // 延后一帧再 setState，避免 “setState() or markNeedsBuild() called during build”。
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.entry.metaNotifier.removeListener(_onMeta);
    // 卸载即注销可见性。
    VideoMetadataService.markVisible(widget.entry.path, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.entry;
    final cs = widget.cs;
    final isCurrent = widget.isCurrent;
    final playable = f.isVideo;
    return PlayerPlaylistLeafShell(
      cs: cs,
      displayName: widget.displayName,
      fallbackTitle: f.name,
      playable: playable,
      isCurrent: isCurrent,
      depth: widget.depth,
      leadingGap: 6,
      leading: Icon(
        playable ? Icons.movie : Icons.insert_drive_file,
        size: 15,
        color: playable
            ? (isCurrent ? cs.primary : cs.onSurfaceVariant)
            : cs.onSurfaceVariant.withValues(alpha: 0.6),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (playable) ...[
            const SizedBox(height: 3),
            Text(
              _metaLine(f),
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 1),
            Text(
              '${f.meta?.durationText ?? '--'} · ${f.sizeText} · ${f.dateText}',
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
            ),
          ] else
            Text(
              '${f.sizeText} · ${f.dateText}',
              style: TextStyle(
                fontSize: 10,
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
        ],
      ),
      onTap: widget.onTap,
    );
  }
}

/// 播放列表中的元信息行：编码格式 · 分辨率 · 帧率，用“·”分隔。
String _metaLine(VideoEntry f) {
  final codec = f.meta?.codecText;
  final codecLabel = (codec != null && codec != '--') ? codec : 'N/A';
  return [
    codecLabel,
    f.meta?.resolutionText ?? '--',
    f.meta?.fpsText ?? '--',
  ].join(' · ');
}
