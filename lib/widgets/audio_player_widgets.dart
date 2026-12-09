part of 'audio_player_page.dart';

/// 播放列表「扁平化」后的可见项：文件夹头或文件叶，供 ListView.builder 使用。
class _FlatItem {
  final bool isFolder;
  final AudioFolderNode? folder;
  final AudioEntry? file;
  final int depth;
  final bool expanded;
  final bool hasKids;

  /// 折叠文件叶的显示名（「文件夹1/文件夹2/文件.mp3」）；普通文件叶为 null。
  final String? displayName;

  _FlatItem.folder(this.folder, this.depth, this.expanded, this.hasKids)
    : isFolder = true,
      file = null,
      displayName = null;

  _FlatItem.file(this.file, this.depth)
    : isFolder = false,
      folder = null,
      expanded = false,
      hasKids = false,
      displayName = null;

  _FlatItem.collapsedFile(this.file, this.depth, this.displayName)
    : isFolder = false,
      folder = null,
      expanded = false,
      hasKids = false;
}

/// 播放列表中的单个文件叶（音频可点击播放；非音频灰显）。
/// 自带状态：挂载时订阅条目 [AudioEntry.metaNotifier]，元数据由页面级后台扫描
/// 慢慢探测完成后通过 [AudioEntry.setMeta] 通知本叶自更新，**不会触发父级整树重建**。
/// 探测与挂载彻底解耦：滚动时不会产生新探测请求，滚动纯 UI、不卡。
class _FileLeaf extends StatefulWidget {
  final AudioEntry entry;
  final ColorScheme cs;
  final int depth;
  final bool isCurrent;

  /// 折叠文件叶的显示名（「文件夹/文件」），普通文件叶为 null（用标题/文件名）。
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.entry;
    final cs = widget.cs;
    final isCurrent = widget.isCurrent;
    final playable = f.isAudio;
    final cover = f.meta?.coverBytes;
    final displayName = widget.displayName;
    return Tooltip(
      message: displayName ?? f.displayTitle,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          decoration: isCurrent
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: cs.primary, width: 3)),
                  color: cs.primary.withValues(alpha: 0.16),
                )
              : null,
          padding: EdgeInsets.only(
            left: 8.0 + widget.depth * 14 + 14,
            right: 8,
            top: 6,
            bottom: 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (cover != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.memory(
                    cover,
                    width: 32,
                    height: 32,
                    fit: BoxFit.cover,
                    cacheWidth: 64,
                    cacheHeight: 64,
                    errorBuilder: (_, _, _) =>
                        _audioFileIcon(cs, playable, isCurrent),
                  ),
                )
              else
                _audioFileIcon(cs, playable, isCurrent, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName != null
                          ? ellipsizePathMiddle(displayName)
                          : f.displayTitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: playable
                            ? (isCurrent ? cs.primary : cs.onSurface)
                            : cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    if (f.displayArtist.isNotEmpty)
                      Text(
                        f.displayArtist,
                        style: TextStyle(
                          fontSize: 10,
                          color: cs.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 1),
                    Text(
                      '${f.formatText} · ${f.meta?.durationText ?? '--:--'} · ${f.sizeText}',
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      f.dateText,
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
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

/// 文件叶的占位图标：音频文件用 [Icons.audio_file]，非音频灰显。
Widget _audioFileIcon(
  ColorScheme cs,
  bool playable,
  bool isCurrent, {
  double size = 32,
}) {
  return Icon(
    playable ? Icons.audio_file : Icons.insert_drive_file,
    size: size * 0.7,
    color: playable
        ? (isCurrent ? cs.primary : cs.onSurfaceVariant)
        : cs.onSurfaceVariant.withValues(alpha: 0.6),
  );
}
