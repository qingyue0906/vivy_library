part of 'comic_reader_page.dart';

/// 缩略图树的一行描述：要么是文件夹/压缩包节点表头，要么是图片文件。
class _TreeRow {
  final ComicFolderNode? node;
  final ComicPage? page;
  final int depth;

  /// 折叠文件行的显示名（「文件夹/zip/图片名」）；普通文件行为 null。
  final String? displayName;

  _TreeRow.header(this.node, this.depth) : page = null, displayName = null;

  _TreeRow.file(this.page, this.depth) : node = null, displayName = null;

  _TreeRow.collapsedFile(this.page, this.depth, this.displayName) : node = null;
}

/// 直接图片或压缩包内图片的统一显示：直接图用 [Image.file]，压缩包内条目
/// 优先用已缓存字节同步显示，否则异步解压后用 [Image.memory]。
class _ArchiveOrFileImage extends StatelessWidget {
  final ComicPage page;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final Alignment alignment;

  const _ArchiveOrFileImage({
    required this.page,
    this.fit,
    this.width,
    this.height,
    this.cacheWidth,
    this.alignment = Alignment.center,
  });

  Widget _error(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image, color: Colors.white38, size: 32),
          const SizedBox(height: 6),
          Text(
            Strings.t('imageLoadFailed'),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!page.isArchived) {
      return Image.file(
        File(page.sourcePath!),
        fit: fit,
        width: width,
        height: height,
        alignment: alignment,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _error(context),
      );
    }
    final cached = ComicPlaylistService.peekPageBytes(page.id);
    if (cached != null) {
      return Image.memory(
        cached,
        fit: fit,
        width: width,
        height: height,
        alignment: alignment,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _error(context),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: ComicPlaylistService.readPageBytes(page),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final bytes = snap.data;
        if (bytes == null) return _error(context);
        return Image.memory(
          bytes,
          fit: fit,
          width: width,
          height: height,
          alignment: alignment,
          cacheWidth: cacheWidth,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _error(context),
        );
      },
    );
  }
}

/// 单页/双页模式的缩放平移容器：拖拽平移、捏合缩放、Ctrl+滚轮缩放、普通滚轮翻页、
/// 点击左右分区翻页、点击中间切换 UI（全屏）、双击在 1x/2x 间切换。翻页时重置变换。
class _ZoomablePage extends StatefulWidget {
  final int pageKey;
  final double viewportWidth;
  final double viewportHeight;
  final bool invertHorizontal;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onToggleUi;
  final VoidCallback onClose;
  final Widget child;

  const _ZoomablePage({
    required this.pageKey,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.invertHorizontal,
    required this.onNext,
    required this.onPrev,
    required this.onToggleUi,
    required this.onClose,
    required this.child,
  });

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> {
  double _scale = 1.0;
  Offset _offset = Offset.zero;

  double _startScale = 1.0;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  bool _moved = false;

  @override
  void didUpdateWidget(covariant _ZoomablePage old) {
    super.didUpdateWidget(old);
    if (old.pageKey != widget.pageKey) {
      _reset();
    }
  }

  void _reset() {
    setState(() {
      _scale = 1.0;
      _offset = Offset.zero;
    });
  }

  void _onScaleStart(ScaleStartDetails d) {
    _startScale = _scale;
    _startOffset = _offset;
    _startFocal = d.focalPoint;
    _moved = false;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    setState(() {
      _scale = (_startScale * d.scale).clamp(1.0, 5.0);
      _offset = _startOffset + (d.focalPoint - _startFocal);
      if ((d.focalPoint - _startFocal).distance > 4) _moved = true;
      _clampOffset();
    });
  }

  void _clampOffset() {
    // 缩放为 1 且内容不超出视口时，回中；否则允许自由平移。
    if (_scale <= 1.0) {
      _offset = Offset.zero;
    }
  }

  void _handleTapUp(TapUpDetails d) {
    if (_moved) return;
    final w = widget.viewportWidth;
    final dx = d.localPosition.dx;
    if (dx < w / 3) {
      widget.invertHorizontal ? widget.onNext() : widget.onPrev();
    } else if (dx > w * 2 / 3) {
      widget.invertHorizontal ? widget.onPrev() : widget.onNext();
    } else {
      widget.onToggleUi();
    }
  }

  void _handleDoubleTap() {
    setState(() {
      if (_scale > 1.0) {
        _scale = 1.0;
        _offset = Offset.zero;
      } else {
        _scale = 2.0;
      }
    });
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (ctrl) {
      setState(() {
        final delta = event.scrollDelta.dy > 0 ? -0.2 : 0.2;
        _scale = (_scale + delta).clamp(1.0, 5.0);
        _clampOffset();
      });
    } else {
      if (event.scrollDelta.dy > 0) {
        widget.onNext();
      } else {
        widget.onPrev();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _handleTapUp,
        onDoubleTap: _handleDoubleTap,
        onSecondaryTap: widget.onClose,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        child: ClipRect(
          child: Transform(
            transform: Matrix4.identity()
              ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
              ..scaleByDouble(_scale, _scale, _scale, 1),
            alignment: Alignment.center,
            child: OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              alignment: Alignment.center,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 阅读区与缩略图面板之间的可拖拽分隔条。
class _ResizeHandle extends StatelessWidget {
  final void Function(double dx) onDrag;
  final VoidCallback? onDragEnd;

  const _ResizeHandle({required this.onDrag, this.onDragEnd});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanUpdate: (d) => onDrag(d.delta.dx),
      onPanEnd: (_) => onDragEnd?.call(),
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
