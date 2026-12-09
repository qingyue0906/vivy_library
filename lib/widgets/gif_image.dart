import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/settings_service.dart';

class GifImage extends StatefulWidget {
  final File file;
  final GifDisplayMode gifMode;
  final int? cacheWidth;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final bool gaplessPlayback;

  /// 外部已知鼠标位于本控件上时，hover 模式可直接播放，避免锁定切换后
  /// 等待 MouseTracker 重新派发 enter。
  final bool forceHover;

  final WidgetBuilder? errorBuilder;

  const GifImage({
    super.key,
    required this.file,
    required this.gifMode,
    this.cacheWidth,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
    this.gaplessPlayback = false,
    this.forceHover = false,
    this.errorBuilder,
  });

  @override
  State<GifImage> createState() => _GifImageState();
}

class _GifImageState extends State<GifImage> {
  bool _isHovering = false;

  ScrollPosition? _scrollPosition;
  Timer? _recheckTimer;
  // 默认在屏内立即播放（等同 fe71ad2），避免首帧冻结闪烁；屏幕外动图
  // 由停靠后防抖的 _recheckOnstage 统一冻结，保留 CPU 优化（1d024d7 收益）。
  bool _onstage = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attachScrollListener();
      _scheduleRecheck();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attachScrollListener();
      _scheduleRecheck();
    });
  }

  void _attachScrollListener() {
    if (!mounted) return;
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scrollPosition) {
      _scrollPosition?.removeListener(_onScroll);
      _scrollPosition = position;
      _scrollPosition?.addListener(_onScroll);
    }
  }

  // 滚动 / 面板拖动时 ScrollPosition 每帧发通知，这里只重置防抖定时器，
  // 不在帧内做任何几何查询——连续拖动期间零重检，等同 fe71ad2 的流畅度。
  // 持续拖动时定时器被反复重置，_recheckOnstage 不会在拖动中执行，故全部动图照常播放。
  void _onScroll() => _scheduleRecheck();

  void _scheduleRecheck() {
    if (!mounted) return;
    _recheckTimer?.cancel();
    _recheckTimer = Timer(const Duration(milliseconds: 150), _recheckOnstage);
  }

  void _recheckOnstage() {
    if (!mounted) return;
    _recheckTimer?.cancel(); // 防重入
    final renderBox = context.findRenderObject() as RenderBox?;
    final scrollable = Scrollable.maybeOf(context);
    final viewportBox = scrollable?.context.findRenderObject() as RenderBox?;
    if (renderBox == null || viewportBox == null || !renderBox.attached) {
      return;
    }

    final origin = renderBox.localToGlobal(Offset.zero, ancestor: viewportBox);
    final selfRect = origin & renderBox.size;
    final viewportRect = Offset.zero & viewportBox.size;
    final visible = selfRect.overlaps(viewportRect);

    if (visible != _onstage && mounted) {
      setState(() => _onstage = visible);
    }
  }

  @override
  void dispose() {
    _recheckTimer?.cancel();
    _scrollPosition?.removeListener(_onScroll);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canAnimate = _onstage; // 不在可视区域内一律冻结动图

    if (widget.gifMode == GifDisplayMode.unlimited) {
      return canAnimate ? _buildAnimatedImage() : _buildStaticImage();
    }

    if (widget.gifMode == GifDisplayMode.static) {
      return _buildStaticImage();
    }

    // hover mode
    return MouseRegion(
      // mounted 保护：回调运行在 Flutter 的设备更新阶段内，对已卸载的 State
      // 调 setState 会抛异常，并污染 MouseTracker 的重入标志位，导致之后
      // 所有鼠标事件失效（表现为界面"卡死"）。
      onEnter: (_) {
        if (mounted) setState(() => _isHovering = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovering = false);
      },
      child: ((_isHovering || widget.forceHover) && canAnimate)
          ? _buildAnimatedImage()
          : _buildStaticImage(),
    );
  }

  /// 锁定状态：只解码并渲染第一帧，动图不会继续播放。
  Widget _buildStaticImage() {
    return Image(
      image: _FirstFrameFileImage(widget.file, targetWidth: widget.cacheWidth),
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      gaplessPlayback: widget.gaplessPlayback,
      errorBuilder: (_, _, _) =>
          widget.errorBuilder?.call(context) ?? const SizedBox.shrink(),
    );
  }

  /// 正常播放动图。
  Widget _buildAnimatedImage() {
    return Image.file(
      widget.file,
      cacheWidth: widget.cacheWidth,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      gaplessPlayback: widget.gaplessPlayback,
      errorBuilder: (_, _, _) =>
          widget.errorBuilder?.call(context) ?? const SizedBox.shrink(),
    );
  }
}

/// 只读取图片第一帧的 [ImageProvider]。
///
/// Flutter 的 [TickerMode] 只能暂停 Ticker，无法暂停动图的帧调度；静态展示
/// 或锁定 R-18 预览时必须绕开 MultiFrameImageStreamCompleter 才能真正保持静态。
@immutable
class _FirstFrameFileImage extends ImageProvider<_FirstFrameFileImage> {
  final File file;
  final int? targetWidth;

  const _FirstFrameFileImage(this.file, {this.targetWidth});

  @override
  Future<_FirstFrameFileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_FirstFrameFileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _FirstFrameFileImage key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      _loadAsync(key, decode),
      informationCollector: () => <DiagnosticsNode>[
        ErrorDescription('Path: ${file.path}'),
      ],
    );
  }

  Future<ImageInfo> _loadAsync(
    _FirstFrameFileImage key,
    ImageDecoderCallback decode,
  ) async {
    assert(key == this);
    final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromFilePath(
      file.path,
    );
    final int? width = targetWidth;
    final ui.Codec codec = await decode(
      buffer,
      getTargetSize: width == null
          ? null
          : (int intrinsicWidth, int intrinsicHeight) {
              final int target = width > intrinsicWidth
                  ? intrinsicWidth
                  : width;
              return ui.TargetImageSize(width: target);
            },
    );
    final ui.FrameInfo frame;
    try {
      frame = await codec.getNextFrame();
    } finally {
      codec.dispose();
    }

    final ui.Image original = frame.image;
    if (width == null || width <= 0 || original.width <= width) {
      return ImageInfo(image: original, scale: 1.0, debugLabel: file.path);
    }

    // 动图的 getTargetSize 会被引擎忽略，这里手动把首帧缩到目标宽度，
    // 再由 Image 用 FilterQuality.none 最近邻放大成马赛克方块。
    final int rawHeight = (width * original.height / original.width).round();
    final int targetHeight = rawHeight < 1 ? 1 : rawHeight;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      original,
      ui.Rect.fromLTWH(
        0,
        0,
        original.width.toDouble(),
        original.height.toDouble(),
      ),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), targetHeight.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final ui.Picture picture = recorder.endRecording();
    try {
      final ui.Image resized = await picture.toImage(width, targetHeight);
      original.dispose();
      return ImageInfo(image: resized, scale: 1.0, debugLabel: file.path);
    } catch (_) {
      original.dispose();
      rethrow;
    } finally {
      picture.dispose();
    }
  }

  @override
  bool operator ==(Object other) {
    return other is _FirstFrameFileImage &&
        other.file.path == file.path &&
        other.targetWidth == targetWidth;
  }

  @override
  int get hashCode => Object.hash(file.path, targetWidth);

  @override
  String toString() =>
      '_FirstFrameFileImage("${file.path}", targetWidth: $targetWidth)';
}
