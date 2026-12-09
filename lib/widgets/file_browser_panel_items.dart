part of 'file_browser_panel.dart';

class _FileGridItem extends StatefulWidget {
  final _FileEntry file;
  final double compactLevel;
  final GifDisplayMode gifMode;

  /// 快照虚拟模式：文件内容不存在，不渲染图片缩略图（只显示图标）。
  final bool virtualMode;
  final bool isSelected;
  final Set<String> selectedPaths;
  final VoidCallback onTap;
  final VoidCallback onCtrlTap;
  final VoidCallback onShiftTap;
  final VoidCallback onDoubleTap;
  final void Function(Offset globalPosition) onRightClick;

  const _FileGridItem({
    super.key,
    required this.file,
    required this.compactLevel,
    required this.gifMode,
    required this.virtualMode,
    required this.isSelected,
    required this.selectedPaths,
    required this.onTap,
    required this.onCtrlTap,
    required this.onShiftTap,
    required this.onDoubleTap,
    required this.onRightClick,
  });

  @override
  State<_FileGridItem> createState() => _FileGridItemState();
}

class _FileGridItemState extends State<_FileGridItem> {
  bool _isHovering = false;
  DateTime? _lastTapTime;

  /// 手动双击判定：300ms 内二次点击触发双击，单击立即响应无延迟。
  void _handleTap() {
    final now = DateTime.now();
    if (_lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 300) {
      _lastTapTime = null;
      widget.onDoubleTap();
      return;
    }
    _lastTapTime = now;
    if (HardwareKeyboard.instance.isControlPressed) {
      widget.onCtrlTap();
    } else if (HardwareKeyboard.instance.isShiftPressed) {
      widget.onShiftTap();
    } else {
      widget.onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    final name = _baseName(widget.file.path);
    final isDir = widget.file.isDir;
    final isImage =
        !isDir &&
        !widget.virtualMode &&
        previewExtensions.any((ext) => name.toLowerCase().endsWith(ext));

    final selectedBorder = widget.isSelected
        ? Border.all(color: cs.primary, width: 1.5)
        : null;
    final selectedBg = widget.isSelected
        ? cs.primary.withValues(alpha: 0.12)
        : (_isHovering
              ? cs.onSurface.withValues(alpha: 0.08)
              : Colors.transparent);

    return MouseRegion(
      // mounted 保护：这些回调运行在 Flutter 的设备更新阶段内，
      // 对已卸载的 State 调 setState 会抛异常，并污染 MouseTracker 的重入
      // 标志位（!_debugDuringDeviceUpdate），使之后的鼠标事件全部失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: _handleTap,
        onSecondaryTapUp: (details) =>
            widget.onRightClick(details.globalPosition),
        child: Tooltip(
          message: name,
          waitDuration: const Duration(milliseconds: 500),
          child: Container(
            decoration: BoxDecoration(
              color: selectedBg,
              border: selectedBorder,
              borderRadius: BorderRadius.circular(6 * c),
            ),
            padding: EdgeInsets.symmetric(vertical: 4 * c),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56 * c,
                  height: 56 * c,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6 * c),
                    color: cs.surfaceContainerHighest,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: isDir
                      ? _buildFileIcon(name, c, isDir: true)
                      : (isImage
                            ? GifImage(
                                file: File(widget.file.path),
                                gifMode: widget.gifMode,
                                cacheWidth: 120,
                                fit: BoxFit.cover,
                                errorBuilder: (_) => _buildFileIcon(name, c),
                              )
                            : _buildFileIcon(name, c)),
                ),
                SizedBox(height: 4 * c),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9 * c,
                      color: widget.isSelected ? cs.primary : cs.onSurface,
                      fontWeight: widget.isSelected
                          ? FontWeight.w600
                          : FontWeight.normal,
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

  Widget _buildFileIcon(String fileName, double c, {bool isDir = false}) {
    if (isDir) {
      return Icon(Icons.folder, size: 28 * c, color: Colors.amber.shade400);
    }
    final ext = fileName.toLowerCase().split('.').last;
    IconData icon;
    Color color;

    switch (ext) {
      case 'mp4' || 'mkv' || 'avi' || 'mov' || 'wmv':
        icon = Icons.video_file;
        color = Colors.blue.shade400;
      case 'mp3' || 'flac' || 'wav' || 'aac' || 'ogg':
        icon = Icons.audio_file;
        color = Colors.purple.shade400;
      case 'pdf':
        icon = Icons.picture_as_pdf;
        color = Colors.red.shade400;
      case 'zip' || 'rar' || '7z' || 'tar' || 'gz':
        icon = Icons.folder_zip;
        color = Colors.orange.shade400;
      case 'exe' || 'msi' || 'bat' || 'sh':
        icon = Icons.terminal;
        color = Colors.green.shade400;
      case 'txt' || 'md' || 'log':
        icon = Icons.article;
        color = Colors.grey.shade600;
      case 'json' || 'xml' || 'yaml' || 'toml':
        icon = Icons.data_object;
        color = Colors.teal.shade400;
      default:
        icon = Icons.insert_drive_file;
        color = Colors.grey.shade500;
    }

    return Icon(icon, size: 28 * c, color: color);
  }

  String _baseName(String fullPath) {
    return fullPath.replaceAll('\\', '/').split('/').last;
  }
}

/// "返回上一级"磁贴：固定占据网格第一格。
/// 单击即返回，因此嵌入模式（无头部栏）下也有稳定的返回入口。
///
/// 刻意不加 Tooltip / cursor：磁贴自身已有可见文字说明，去掉一层
/// 悬停监听与浮层，缩小切换目录时需要重建的子树。
class _UpGridItem extends StatefulWidget {
  final double compactLevel;
  final String label;
  final VoidCallback onTap;

  const _UpGridItem({
    required this.compactLevel,
    required this.label,
    required this.onTap,
  });

  @override
  State<_UpGridItem> createState() => _UpGridItemState();
}

class _UpGridItemState extends State<_UpGridItem> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      // mounted 保护：鼠标回调运行在 Flutter 的设备更新阶段内，
      // 若对已卸载的 State 调 setState 会抛异常，进而污染 MouseTracker
      // 的重入标志位、导致鼠标整体失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: _isHovering
                ? cs.onSurface.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6 * c),
          ),
          padding: EdgeInsets.symmetric(vertical: 4 * c),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56 * c,
                height: 56 * c,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6 * c),
                  color: cs.surfaceContainerHighest,
                ),
                child: Icon(
                  Icons.arrow_upward,
                  size: 26 * c,
                  color: cs.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 4 * c),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 项目元数据磁贴：替代 `.source/`、`.version_history/` 等隐藏目录出现在
/// 项目根目录的网格中（这些目录本身从普通列表剔除）。
class _MetadataGridItem extends StatefulWidget {
  final double compactLevel;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MetadataGridItem({
    required this.compactLevel,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_MetadataGridItem> createState() => _MetadataGridItemState();
}

class _MetadataGridItemState extends State<_MetadataGridItem> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.compactLevel;
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      // mounted 保护：鼠标回调运行在 Flutter 的设备更新阶段内，
      // 若对已卸载的 State 调 setState 会抛异常，进而污染 MouseTracker
      // 的重入标志位、导致鼠标整体失效。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: _isHovering
                ? cs.onSurface.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6 * c),
          ),
          padding: EdgeInsets.symmetric(vertical: 4 * c),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56 * c,
                height: 56 * c,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6 * c),
                  color: cs.surfaceContainerHighest,
                ),
                child: Icon(widget.icon, size: 26 * c, color: cs.primary),
              ),
              SizedBox(height: 4 * c),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9 * c, color: cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
