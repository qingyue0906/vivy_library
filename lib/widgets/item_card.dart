import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/library_item.dart';
import '../models/item_info.dart';
import '../services/settings_service.dart';
import 'compact_level.dart';
import 'gif_image.dart';

// ===== 徽章拼接条参数（想微调观感改这里）=====

/// 斜切系数（tan 倾角）：0.66 ≈ 33°。段宽会自动加上斜边占用的水平空间。
/// 之前 0.3（≈17°）在 18px 高度上只有 2.7px 位移，斜切根本看不出来。
const double _kBadgeSkew = 0.66;

/// 整条左端圆角半径（右端贴齐缩略图右边缘、被裁成竖边，不圆角）。
const double _kBadgeStripRadius = 4;

/// 标签条距缩略图顶边的内缩：0 = 与缩略图顶边齐平（右上角贴紧）。
const double _kBadgeStripTopInset = 0;

/// 段高。
const double _kBadgeSegHeight = 15;

/// 段内内容左右留白（另加斜边占用的水平空间）。
const double _kBadgeSegPadX = 4;

/// 段间分隔线：相邻两段颜色接近时靠它分开（半透明底更需要这道线）。
const Color _kBadgeDividerColor = Color(0x38FFFFFF);
const double _kBadgeDividerWidth = 1;

/// 段底不透明度：半透明，能透出封面，观感比实色轻。
const double _kBadgeSegAlpha = 0.72;

/// 段底亮度上限：语义色本身偏亮时（greenAccent / tealAccent 等）先朝黑压到
/// 这个亮度再套透明度，否则白色图标/文字会看不清。
const double _kBadgeSegMaxLum = 0.24;

/// 拼接条上的一段：实色底 + 内容。
class _BadgeSeg {
  final Color color;
  final Widget child;
  const _BadgeSeg(this.color, this.child);
}

class ItemCard extends StatefulWidget {
  final LibraryItem item;
  final ItemInfo effectiveInfo;
  final double displayWidth;
  final double displayHeight;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onCtrlTap;
  final VoidCallback onShiftTap;
  final VoidCallback? onDoubleTap;
  final void Function(Offset globalPosition) onRightClick;
  final GifDisplayMode gifMode;
  final GridDisplayMode displayMode;
  final GridBadgeFlags badges;

  /// 项目是否有来源（`.source/` 存在），由调用方从 LibraryState 取。
  /// 仅在 [GridBadge.source] 开启时用于徽章拼接条里的「来源」段；
  /// 默认 false，因此其它调用点不受影响。
  final bool hasSource;

  /// R-18 预览图解锁方式；[R18UnlockMode.always] 时不做任何遮罩。
  final R18UnlockMode r18UnlockMode;

  /// 当前卡片是否已通过点击解锁。
  final bool r18Revealed;

  /// 点击解锁回调；仅在 [R18UnlockMode.click] 且尚未解锁时调用。
  final VoidCallback? onR18Reveal;

  const ItemCard({
    super.key,
    required this.item,
    required this.effectiveInfo,
    this.displayWidth = 150,
    this.displayHeight = 112.5,
    required this.isSelected,
    required this.onTap,
    required this.onCtrlTap,
    required this.onShiftTap,
    this.onDoubleTap,
    required this.onRightClick,
    this.gifMode = GifDisplayMode.hover,
    this.displayMode = GridDisplayMode.loose,
    this.badges = const GridBadgeFlags(),
    this.hasSource = false,
    this.r18UnlockMode = R18UnlockMode.always,
    this.r18Revealed = false,
    this.onR18Reveal,
  });

  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  /// 马赛克方块的目标逻辑宽度（像素）；数值越大越模糊。
  static const int _r18MosaicBlockSize = 12;

  bool _isHovered = false;
  DateTime? _lastTapTime;

  bool get _isR18 => widget.effectiveInfo.isR18;

  bool get _isR18Masked {
    if (!_isR18) return false;
    return switch (widget.r18UnlockMode) {
      R18UnlockMode.always => false,
      R18UnlockMode.hover => !_isHovered,
      R18UnlockMode.click => !widget.r18Revealed,
    };
  }

  /// 手动双击判定：300ms 内二次点击触发 [onDoubleTap]，单击立即响应无延迟。
  void _handleTap() {
    if (_isR18Masked && widget.r18UnlockMode == R18UnlockMode.click) {
      widget.onR18Reveal?.call();
    }
    final now = DateTime.now();
    if (_lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 300) {
      _lastTapTime = null;
      widget.onDoubleTap?.call();
      return;
    }
    _lastTapTime = now;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isShift) {
      widget.onShiftTap();
    } else if (isCtrl) {
      widget.onCtrlTap();
    } else {
      widget.onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    final selectedColor = cs.brightness == Brightness.light
        ? const Color(0xFF7B49E0)
        : cs.primary;
    final hoverColor = cs.brightness == Brightness.light
        ? const Color(0xFFB89AFF)
        : const Color(0xFF7E8FA3);
    final radius = BorderRadius.circular(4 * c);
    final borderColor = widget.isSelected
        ? selectedColor
        : (_isHovered ? hoverColor : cs.outlineVariant);
    final borderWidth = widget.isSelected ? 1.5 : (_isHovered ? 1.0 : 0.5);

    // 预览图 + 徽章叠加（不含点击手势，由调用方包裹后复用）。
    final preview = ClipRRect(
      borderRadius: radius,
      child: GestureDetector(
        onTap: _handleTap,
        onSecondaryTapUp: (details) =>
            widget.onRightClick(details.globalPosition),
        child: MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: Container(
            height: widget.displayHeight,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: radius),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: borderColor, width: borderWidth),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: _buildBadges(context, c),
            ),
          ),
        ),
      ),
    );

    if (widget.displayMode == GridDisplayMode.list) {
      return _buildListRow(c, cs, selectedColor, hoverColor);
    }
    if (widget.displayMode == GridDisplayMode.cover) {
      return preview;
    }
    // loose / compact / adaptive
    return Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        preview,
        if (widget.displayMode != GridDisplayMode.compact)
          Expanded(child: _buildInfo(c)),
      ],
    );
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case 'video':
        return Icons.movie;
      case 'anime':
        return Icons.live_tv;
      case 'novel':
        return Icons.menu_book;
      case 'book':
        return Icons.book;
      case 'application':
        return Icons.apps;
      case 'zip':
        return Icons.archive;
      case 'picture':
        return Icons.photo;
      case 'comic':
        return Icons.auto_stories;
      case 'voice':
        return Icons.mic;
      case 'music':
        return Icons.music_note;
      case 'edgehtml':
        return Icons.html;
      case 'markdown':
        return Icons.article;
      default:
        return Icons.label;
    }
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'video':
        return Colors.redAccent;
      case 'anime':
        return Colors.pinkAccent;
      case 'novel':
        return Colors.tealAccent;
      case 'book':
        return Colors.brown.shade300;
      case 'application':
        return Colors.lightBlueAccent;
      case 'zip':
        return Colors.amber;
      case 'picture':
        return Colors.greenAccent;
      case 'comic':
        return Colors.purpleAccent;
      case 'voice':
        return Colors.orangeAccent;
      case 'music':
        return Colors.cyanAccent;
      case 'edgehtml':
        return Colors.orange;
      case 'markdown':
        return Colors.lightGreen;
      default:
        return Colors.grey;
    }
  }

  Widget _buildPreviewImage(BuildContext context, double c) {
    if (widget.item.previewPath == null) {
      return _buildTypePlaceholder(context, c);
    }
    final masked = _isR18Masked;
    // 马赛克：先按很小的宽度解码，再用最近邻放大成方块。
    final cacheW = masked
        ? (widget.displayWidth / _r18MosaicBlockSize).round().clamp(10, 64).toInt()
        : ((widget.displayWidth * 2) ~/ 100 * 100).clamp(100, 800).toInt();
    return GifImage(
      file: File(widget.item.previewPath!),
      // 锁定态复用现有的“静态图”模式，解锁后恢复用户设置的动图模式。
      gifMode: masked ? GifDisplayMode.static : widget.gifMode,
      cacheWidth: cacheW,
      filterQuality: masked ? FilterQuality.none : FilterQuality.medium,
      gaplessPlayback: true,
      forceHover: _isHovered,
      fit: BoxFit.cover,
      errorBuilder: (_) => _buildTypePlaceholder(context, c),
    );
  }

  /// 无预览图 / 加载失败时的占位：与右侧预览面板一致，
  /// 类型色渐变底 + 大号类型图标（图标随卡片尺寸缩放，上限与面板一致）。
  Widget _buildTypePlaceholder(BuildContext context, double c) {
    final type = widget.effectiveInfo.type.toLowerCase();
    final tint = _typeColor(type);
    final iconSize = (widget.displayHeight * 0.4).clamp(20 * c, 52 * c);
    return Container(
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
      ),
      child: Center(
        child: Icon(
          _typeIcon(type),
          size: iconSize,
          color: tint.withValues(alpha: 0.75),
        ),
      ),
    );
  }

  Widget _buildInfo(double c) {
    return Padding(
      padding: EdgeInsets.only(top: 4 * c, left: 2 * c, right: 2 * c),
      child: Text(
        widget.item.info.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11 * c),
      ),
    );
  }

  /// 构建预览图与徽章层（紧凑模式额外把标题封到图内底部）。
  ///
  /// 徽章不再是四角分散的圆形小标，而是**一条拼接的斜切标签**
  /// （类型 → 分级 → 标星 → 来源），贴在缩略图左上角，见 [_buildBadgeStrip]。
  List<Widget> _buildBadges(BuildContext context, double c) {
    final list = <Widget>[_buildPreviewImage(context, c)];
    final strip = _buildBadgeStrip(c);
    if (strip != null) list.add(strip);
    if (widget.displayMode == GridDisplayMode.compact) {
      list.add(_buildCompactTitle(c));
    }
    return list;
  }

  /// 拼接式徽章条：类型 / 分级 / 标星 / 来源 依次拼成一条**实色**斜切标签，
  /// 停靠在缩略图**右上角** —— 顶边与顶边齐平、右端与右边缘齐平（被裁成竖边），
  /// 只有左端是斜切收尾。
  ///
  /// 每段是一个实色块，各自套同一个 `Matrix4.skewX`（绕自身中心斜切）。
  /// 由于斜率、段高相同且相邻段中心在同一水平线上，**第 i 段的右斜边与第
  /// i+1 段的左斜边在任意高度都重合**，接缝天然对齐，不需要负 margin 补偿。
  /// 图标/文字放在**未变换**的一层上，不会被斜切拉歪；每段左右各留
  /// `斜切量/2 + 内边距`，避免内容贴到斜边上。
  ///
  /// 底色是**每段各自的语义色 + 半透明**（见 [_segTint]）：能透出封面、整体
  /// 比实色轻；注意别用"半透明黑"—— 黑底压花哨封面会发灰发脏，而半透明语义色
  /// 既保留色相识别度，又不会糊成一片。
  ///
  /// 右端用 `right: -斜切量/2` 让它越出边界、被缩略图裁成齐平的竖边：
  /// 斜切后顶部正好落在右边缘上、底部越出 斜切量，裁完就是一条贴边的竖口，
  /// 而不是一条斜口子。
  Widget? _buildBadgeStrip(double c) {
    final segs = _badgeSegments(c);
    if (segs.isEmpty) return null;
    final h = _kBadgeSegHeight * c;
    return Positioned(
      top: _kBadgeStripTopInset * c,
      right: -(h * _kBadgeSkew / 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segs.length; i++)
            _badgeSegment(
              c: c,
              seg: segs[i],
              // 右端贴边、被裁齐，所以只有最左那一段需要圆角
              roundLeft: i == 0,
              withDivider: i > 0,
              // 末段有半个斜切量被缩略图裁掉，内容要相应左移，
              // 否则图标会看着贴在右边缘上（偏约 斜切量/4）
              extraRightPad: i == segs.length - 1 ? h * _kBadgeSkew / 2 : 0,
            ),
        ],
      ),
    );
  }

  /// 按开关与项目数据组装各段（顺序：类型 → 分级 → 标星 → 来源）。
  ///
  /// 底色用**该段自己的语义色**（类型色 / 分级色 / 琥珀 / 主题色），再套半透明
  /// （见 [_segTint]）—— 半透明能透出封面，比实色轻。
  List<_BadgeSeg> _badgeSegments(double c) {
    final cs = Theme.of(context).colorScheme;
    final segs = <_BadgeSeg>[];
    if (widget.badges.isEnabled(GridBadge.type)) {
      final type = widget.effectiveInfo.type.toLowerCase();
      // 与旧徽章一致：类型为空或 default（继承保底）时不显示类型段
      if (type.isNotEmpty && type != 'default') {
        segs.add(_BadgeSeg(
          _segTint(_typeColor(type)),
          Icon(_typeIcon(type), size: 12 * c, color: Colors.white),
        ));
      }
    }
    final rating = widget.effectiveInfo.contentRating;
    if (rating.isNotEmpty && widget.badges.isEnabled(GridBadge.rating)) {
      segs.add(_BadgeSeg(
        _segTint(_ratingColor(rating)),
        Text(
          rating,
          style: TextStyle(
            fontSize: 10 * c,
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ));
    }
    if (widget.item.info.star && widget.badges.isEnabled(GridBadge.star)) {
      segs.add(_BadgeSeg(
        _segTint(Colors.amber),
        Icon(Icons.star, size: 12 * c, color: Colors.white),
      ));
    }
    if (widget.hasSource && widget.badges.isEnabled(GridBadge.source)) {
      segs.add(_BadgeSeg(
        _segTint(cs.primary),
        Icon(Icons.source_outlined, size: 12 * c, color: Colors.white),
      ));
    }
    return segs;
  }

  /// 段底色：该段语义色 → 压到白内容可读 → 套半透明。
  ///
  /// `_typeColor` / `_ratingColor` 里有 greenAccent / tealAccent 这类很亮的
  /// 颜色，直接半透明铺上去白图标会看不清，所以先朝黑压到 [_kBadgeSegMaxLum]
  /// 以内，再上 [_kBadgeSegAlpha] 的透明度（保色相、保可读）。
  static Color _segTint(Color base) {
    var solid = base;
    for (var i = 0; i < 8 && solid.computeLuminance() > _kBadgeSegMaxLum; i++) {
      solid = Color.lerp(base, Colors.black, (i + 1) * 0.1)!;
    }
    return solid.withValues(alpha: _kBadgeSegAlpha);
  }

  /// 单段：实色斜切背景（左端可选圆角 + 接缝线）+ 未变换的内容。
  Widget _badgeSegment({
    required double c,
    required _BadgeSeg seg,
    required bool roundLeft,
    required bool withDivider,
    double extraRightPad = 0,
  }) {
    final h = _kBadgeSegHeight * c;
    final radius = Radius.circular(_kBadgeStripRadius * c);
    return SizedBox(
      height: h,
      // Stack 默认会裁剪溢出的子级，而斜切后的背景恰好会越出段边界
      //（两端各越出半个斜切量），必须 Clip.none，否则外端被切平、
      // 接缝处露出缺口。
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.skewX(_kBadgeSkew),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: seg.color,
                      borderRadius: BorderRadius.horizontal(
                        left: roundLeft ? radius : Radius.zero,
                      ),
                    ),
                  ),
                  // 接缝线：贴本段左边缘的细线，随背景一起斜切。
                  // 不能用 BoxDecoration 的 Border：非均匀边框（只给 left）
                  // 与 borderRadius 不能共存，会断言失败。
                  if (withDivider)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: _kBadgeDividerWidth * c,
                        height: double.infinity,
                        child: const ColoredBox(color: _kBadgeDividerColor),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              left: h * _kBadgeSkew / 2 + _kBadgeSegPadX * c,
              right: h * _kBadgeSkew / 2 + _kBadgeSegPadX * c + extraRightPad,
            ),
            child: Center(child: seg.child),
          ),
        ],
      ),
    );
  }

  /// 紧凑模式：把标题封到预览图内底部，作为半透明渐变条。
  Widget _buildCompactTitle(double c) => Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 2 * c, horizontal: 4 * c),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                Colors.black.withValues(alpha: 0.75),
                Colors.transparent,
              ],
            ),
          ),
          child: Text(
            widget.item.info.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10 * c, color: Colors.white),
          ),
        ),
      );

  Color _ratingColor(String rating) {
    final r = rating.toUpperCase();
    if (r.contains('R')) return Colors.redAccent;
    if (r.contains('PG')) return Colors.orangeAccent;
    if (r.startsWith('G')) return Colors.greenAccent;
    return Colors.white;
  }

  /// 列表模式行：左侧缩略图、中间标题、右侧徽章。
  Widget _buildListRow(
    double c,
    ColorScheme cs,
    Color selectedColor,
    Color hoverColor,
  ) {
    final borderColor = widget.isSelected
        ? selectedColor
        : (_isHovered ? hoverColor : cs.outlineVariant);
    return GestureDetector(
      onSecondaryTapUp: (details) =>
          widget.onRightClick(details.globalPosition),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: InkWell(
          onTap: _handleTap,
          borderRadius: BorderRadius.circular(4 * c),
          splashColor: Colors.transparent,
          hoverColor: Colors.transparent,
          child: Container(
            height: widget.displayHeight + 10 * c,
            padding: EdgeInsets.symmetric(vertical: 4 * c, horizontal: 4 * c),
            decoration: BoxDecoration(
              color: widget.isSelected
                  ? cs.primaryContainer.withValues(alpha: 0.25)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4 * c),
              border: Border.all(
                color: borderColor,
                width: widget.isSelected ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: widget.displayHeight,
                  height: widget.displayHeight,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4 * c),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildPreviewImage(context, c),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: 8 * c),
                Expanded(
                  child: Text(
                    widget.item.info.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12 * c),
                  ),
                ),
                SizedBox(width: 8 * c),
                _buildListBadges(c),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 列表行右侧徽章：类型 / 标星 / 分级（受开关控制）。
  Widget _buildListBadges(double c) {
    final children = <Widget>[];
    if (widget.badges.isEnabled(GridBadge.type)) {
      final type = widget.effectiveInfo.type.toLowerCase();
      if (type.isNotEmpty && type != 'default') {
        children.add(
          Icon(_typeIcon(type), size: 14 * c, color: _typeColor(type)),
        );
      }
    }
    if (widget.hasSource && widget.badges.isEnabled(GridBadge.source)) {
      children.add(
        Icon(
          Icons.source_outlined,
          size: 14 * c,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
    }
    if (widget.item.info.star && widget.badges.isEnabled(GridBadge.star)) {
      children.add(Icon(Icons.star, size: 14 * c, color: Colors.amber));
    }
    final rating = widget.effectiveInfo.contentRating;
    if (rating.isNotEmpty && widget.badges.isEnabled(GridBadge.rating)) {
      // 列表模式右侧分级徽章与类型/标星图标一致：纯彩色文字，无背景。
      children.add(
        Text(
          rating,
          style: TextStyle(
            fontSize: 11 * c,
            color: _ratingColor(rating),
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: 6 * c),
          children[i],
        ],
      ],
    );
  }
}
