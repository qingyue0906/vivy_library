part of 'grid_area.dart';

/// 为中间网格区域提供拖入高亮圆角边框与文件路径读取。
/// 由于 desktop_drop 的 DropTarget 为全局监听，嵌套时内外层都会在命中区域触发，
/// 因此通过 [excludeKey] 排除内层（如底部文件面板）的命中矩形，
/// 拖入底部面板时本层不再重复触发复制。
class _DropHighlight extends StatefulWidget {
  final Widget child;
  final void Function(List<String> paths)? onFilesDropped;

  /// 高亮边框底部需排除的高度（如底部文件面板占据的区域）。
  final double bottomInset;

  /// 需排除其命中区域的内层 widget key（拖入该区域时本层不触发）。
  final GlobalKey? excludeKey;

  /// 是否有带自身 DropTarget 的模态对话框（如创建项目对话框）打开。
  /// 打开时本层不显示高亮、也不接收拖放，避免与模态层叠加误亮/误复制。
  final bool modalDropActive;

  /// 快照模式等只读场景：完全禁用拖放（不注册 DropTarget、无高亮）。
  final bool disabled;

  const _DropHighlight({
    required this.child,
    this.onFilesDropped,
    this.bottomInset = 0,
    this.excludeKey,
    this.modalDropActive = false,
    this.disabled = false,
  });

  @override
  State<_DropHighlight> createState() => _DropHighlightState();
}

class _DropHighlightState extends State<_DropHighlight> {
  bool _isDragOver = false;

  /// 若拖入点落在 [excludeKey] 对应的矩形内（如底部文件面板），说明由内层
  /// DropTarget 处理，本层应跳过：既不重复复制，也不让本层高亮跟着亮起。
  bool _isExcluded(Offset globalPosition) {
    final key = widget.excludeKey;
    final renderBox = key?.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return false;
    final rect = renderBox.localToGlobal(Offset.zero) & renderBox.size;
    return rect.contains(globalPosition);
  }

  /// 仅在状态变化时触发重建，避免 onDragUpdated 每帧无谓 setState。
  void _setOver(bool value) {
    if (_isDragOver != value) setState(() => _isDragOver = value);
  }

  @override
  Widget build(BuildContext context) {
    // 注意：disabled（快照模式）时仍保留 DropTarget 结构，只屏蔽事件。
    // 若直接返回 child 会导致子树整体重挂载（新 State），进入/退出快照时
    // 网格内容被重建、滚动位置重置，并可能引发元素树错乱。
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(8);
    return DropTarget(
      // 进入/移动时若落在被排除区域（底部面板）则不点亮本层高亮，
      // 让“拖到哪个区域哪个区域才高亮”的语义成立。
      onDragEntered: (details) {
        if (widget.modalDropActive || widget.disabled) {
          _setOver(false);
          return;
        }
        _setOver(!_isExcluded(details.globalPosition));
      },
      onDragUpdated: (details) {
        if (widget.modalDropActive || widget.disabled) {
          _setOver(false);
          return;
        }
        _setOver(!_isExcluded(details.globalPosition));
      },
      onDragExited: (_) => _setOver(false),
      onDragDone: (detail) {
        _setOver(false);
        if (widget.modalDropActive || widget.disabled) return;
        if (_isExcluded(detail.globalPosition)) return;
        final paths = detail.files.map((f) => f.path).toList();
        if (paths.isNotEmpty) {
          widget.onFilesDropped?.call(paths);
        }
      },
      child: Stack(
        children: [
          widget.child,
          if (_isDragOver)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: widget.bottomInset,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: cs.primary, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
