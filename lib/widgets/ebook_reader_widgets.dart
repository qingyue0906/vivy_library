part of 'ebook_reader_page.dart';

class _SearchResult {
  final int chapterIndex;
  final int charOffset;
  final String snippet;
  _SearchResult({
    required this.chapterIndex,
    required this.charOffset,
    required this.snippet,
  });
}

/// 阅读区与目录面板之间的可拖拽分隔条。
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
