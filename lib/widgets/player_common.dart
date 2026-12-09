import 'dart:async';

import 'package:flutter/material.dart';

import '../services/fvp_player.dart';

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
