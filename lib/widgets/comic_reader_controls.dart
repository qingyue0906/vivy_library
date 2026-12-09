part of 'comic_reader_page.dart';

extension _ComicReaderControls on _ComicReaderPageState {
  // ===== 底部控制条 =====

  Widget _buildControlBar(ColorScheme cs, {bool overlay = false}) {
    final Color iconColor = overlay ? Colors.white : cs.onSurface;
    final isVertical = _layout == ComicLayoutMode.vertical;
    return Container(
      decoration: BoxDecoration(
        color: overlay ? Colors.black.withValues(alpha: 0.82) : cs.surface,
        border: overlay
            ? null
            : Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            iconSize: 20,
            minimumSize: const Size(32, 32),
            padding: const EdgeInsets.all(4),
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.first_page),
              color: iconColor,
              tooltip: Strings.t('home'),
              onPressed: _first,
            ),
            IconButton(
              icon: const Icon(Icons.chevron_left),
              color: iconColor,
              tooltip: _direction == ComicReadDirection.rtl
                  ? Strings.t('nextPage')
                  : Strings.t('prevPage'),
              onPressed: _direction == ComicReadDirection.rtl ? _next : _prev,
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              color: iconColor,
              tooltip: _direction == ComicReadDirection.rtl
                  ? Strings.t('prevPage')
                  : Strings.t('nextPage'),
              onPressed: _direction == ComicReadDirection.rtl ? _prev : _next,
            ),
            IconButton(
              icon: const Icon(Icons.last_page),
              color: iconColor,
              tooltip: Strings.t('end'),
              onPressed: _last,
            ),
            const SizedBox(width: 8),
            Text(
              '${_currentIndex + 1} / ${_entries.length}',
              style: TextStyle(color: iconColor, fontSize: 12),
            ),
            const Spacer(),
            _layoutButton(iconColor),
            IconButton(
              icon: Icon(
                _direction == ComicReadDirection.rtl
                    ? Icons.format_textdirection_r_to_l
                    : Icons.format_textdirection_l_to_r,
              ),
              color: isVertical ? iconColor.withValues(alpha: 0.4) : iconColor,
              tooltip: _direction == ComicReadDirection.rtl
                  ? Strings.t('directionRTL')
                  : Strings.t('directionLTR'),
              onPressed: isVertical ? null : _toggleDirection,
            ),
            _fitButton(iconColor),
            IconButton(
              icon: const Icon(Icons.tag),
              color: _showPageNumber ? cs.primary : iconColor,
              tooltip: Strings.t('showPageNumber'),
              onPressed: _togglePageNumber,
            ),
            IconButton(
              icon: Icon(
                _showThumbs ? Icons.view_sidebar : Icons.view_sidebar_outlined,
              ),
              color: iconColor,
              tooltip: Strings.t('pageList'),
              onPressed: _toggleThumbs,
            ),
          ],
        ),
      ),
    );
  }

  Widget _layoutButton(Color iconColor) {
    IconData icon;
    switch (_layout) {
      case ComicLayoutMode.single:
        icon = Icons.crop_portrait;
      case ComicLayoutMode.double:
        icon = Icons.menu_book;
      case ComicLayoutMode.vertical:
        icon = Icons.view_day;
    }
    return PopupMenuButton<ComicLayoutMode>(
      tooltip: Strings.t('readingLayout'),
      icon: Icon(icon, color: iconColor),
      initialValue: _layout,
      onSelected: _setLayout,
      itemBuilder: (ctx) => [
        _layoutItem(
          ComicLayoutMode.single,
          Icons.crop_portrait,
          Strings.t('layoutSingle'),
        ),
        _layoutItem(
          ComicLayoutMode.double,
          Icons.menu_book,
          Strings.t('layoutDouble'),
        ),
        _layoutItem(
          ComicLayoutMode.vertical,
          Icons.view_day,
          Strings.t('layoutVertical'),
        ),
      ],
    );
  }

  PopupMenuItem<ComicLayoutMode> _layoutItem(
    ComicLayoutMode m,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem<ComicLayoutMode>(
      value: m,
      child: Row(
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 8),
          Text(label),
          if (m == _layout) ...[
            const SizedBox(width: 8),
            const Icon(Icons.check, size: 14),
          ],
        ],
      ),
    );
  }

  Widget _fitButton(Color iconColor) {
    IconData icon;
    switch (_fit) {
      case ComicFitMode.width:
        icon = Icons.swap_horiz;
      case ComicFitMode.height:
        icon = Icons.swap_vert;
      case ComicFitMode.page:
        icon = Icons.fit_screen;
      case ComicFitMode.original:
        icon = Icons.crop_original;
    }
    return PopupMenuButton<ComicFitMode>(
      tooltip: Strings.t('fitMode'),
      icon: Icon(icon, color: iconColor),
      initialValue: _fit,
      onSelected: _setFit,
      itemBuilder: (ctx) => [
        _fitItem(ComicFitMode.width, Icons.swap_horiz, Strings.t('fitWidth')),
        _fitItem(ComicFitMode.height, Icons.swap_vert, Strings.t('fitHeight')),
        _fitItem(ComicFitMode.page, Icons.fit_screen, Strings.t('fitPage')),
        _fitItem(
          ComicFitMode.original,
          Icons.crop_original,
          Strings.t('fitOriginal'),
        ),
      ],
    );
  }

  PopupMenuItem<ComicFitMode> _fitItem(
    ComicFitMode f,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem<ComicFitMode>(
      value: f,
      child: Row(
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 8),
          Text(label),
          if (f == _fit) ...[
            const SizedBox(width: 8),
            const Icon(Icons.check, size: 14),
          ],
        ],
      ),
    );
  }
}
