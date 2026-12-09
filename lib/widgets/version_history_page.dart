import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../models/item_version.dart';
import '../models/library_item.dart';
import '../services/settings_service.dart';
import '../services/source_service.dart';
import '../services/subproject_service.dart';
import '../services/translations.dart';
import '../services/version_service.dart';
import 'compact_level.dart';
import 'gif_image.dart';
import 'smooth_scroll.dart';

/// 单个项目的过往版本浏览页。
///
/// 左侧版本列表，右侧概览 / 来源 / 文件三个标签页。版本是只读记录，
/// 不提供删除或恢复；删除请直接在资源管理器中操作 `.version_history`。
class VersionHistoryPage extends StatefulWidget {
  final LibraryItem item;

  const VersionHistoryPage({super.key, required this.item});

  @override
  State<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends State<VersionHistoryPage>
    with WindowListener {
  bool _loading = true;
  String? _error;
  List<ItemVersionMeta> _versions = const [];
  ItemVersionMeta? _selectedMeta;
  ItemVersionData? _selectedData;
  bool _detailLoading = false;
  int _loadSeq = 0;
  bool _isMaximized = false;

  String? _selectedSourceFile;
  DateTime? _lastSourceTapTime;
  String? _lastSourceTapPath;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) {
      if (mounted) setState(() => _isMaximized = v);
    });
    _loadVersions();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  Future<void> _toggleMaximize() async {
    if (_isMaximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  Future<void> _loadVersions() async {
    try {
      final list = await VersionService.list(widget.item.path);
      if (!mounted) return;
      setState(() {
        _versions = list;
        _loading = false;
        _error = null;
      });
      if (list.isNotEmpty) {
        await _selectVersion(list.first);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = Strings.t('versionLoadFailed');
      });
    }
  }

  Future<void> _selectVersion(ItemVersionMeta meta) async {
    final seq = ++_loadSeq;
    setState(() {
      _selectedMeta = meta;
      _selectedData = null;
      _detailLoading = true;
    });
    final data = await VersionService.load(widget.item.path, meta.id);
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _selectedData = data;
      _detailLoading = false;
      _error = data == null ? Strings.t('versionLoadFailed') : null;
    });
  }

  Future<void> _openVersionFolder() async {
    final data = _selectedData;
    if (data == null || !Platform.isWindows) return;
    final path = VersionService.versionDirOf(widget.item.path, data.meta.id);
    if (!await Directory(path).exists()) {
      _toast(Strings.t('versionLoadFailed'), error: true);
      return;
    }
    try {
      await Process.run('explorer.exe', [path.replaceAll('/', r'\')]);
    } catch (_) {
      _toast(Strings.t('versionLoadFailed'), error: true);
    }
  }

  String _sourceAbsPath(ItemVersionData data, String rel) {
    return p.join(
      VersionService.versionDirOf(widget.item.path, data.meta.id),
      rel.replaceAll('/', p.separator),
    );
  }

  Future<void> _openSourceFile(String absPath) async {
    if (!Platform.isWindows) return;
    if (!await File(absPath).exists()) {
      _toast(Strings.t('srcAttachmentMissing'), error: true);
      return;
    }
    try {
      // 版本归档里的附件统一交给系统默认程序打开；不启动项目内置播放器，
      // 避免把版本目录误当成当前项目的来源附件目录。
      await Process.run('cmd', ['/c', 'start', '', absPath]);
    } catch (_) {
      _toast(Strings.t('srcOpenFailed'), error: true);
    }
  }

  Future<void> _openSourceFileRel(ItemVersionData data, String rel) async {
    final match = data.sourceFiles.where((f) => f.path == rel).firstOrNull;
    if (match == null) {
      _toast(Strings.t('srcAttachmentMissing'), error: true);
      return;
    }
    await _openSourceFile(_sourceAbsPath(data, match.path));
  }

  /// 单击选中、双击用默认程序打开（手判双击，避免单击延迟）。
  void _handleSourceTap(ItemVersionData data, VersionFileEntry file) {
    final now = DateTime.now();
    final isDouble =
        _lastSourceTapPath == file.path &&
        _lastSourceTapTime != null &&
        now.difference(_lastSourceTapTime!).inMilliseconds < 300;
    _lastSourceTapTime = isDouble ? null : now;
    _lastSourceTapPath = isDouble ? null : file.path;
    if (isDouble) {
      _openSourceFile(_sourceAbsPath(data, file.path));
      return;
    }
    setState(() => _selectedSourceFile = file.path);
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? Colors.red : null,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _exit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _exit() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  /// 内容区空白处右键 = 快捷退出（与来源管理页一致）。
  ///
  /// 用 translucent + onSecondaryTapUp：让附件磁贴、文本等内层控件优先处理，
  /// 只有未被消费的空白区域才退出页面。
  Widget _exitOnBlankRightClick(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (_) => _exit(),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = CompactLevel.of(context);
    final cs = Theme.of(context).colorScheme;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: Column(
          children: [
            _buildToolbar(c, cs),
            Expanded(child: _exitOnBlankRightClick(_buildBody(c, cs))),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(double c, ColorScheme cs) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _versions.isEmpty) return _empty(cs, _error!);
    if (_versions.isEmpty) {
      return _empty(cs, Strings.t('versionNoVersions'));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 320, child: _buildVersionList(c, cs)),
              VerticalDivider(width: 1, color: cs.outlineVariant),
              Expanded(child: _buildDetail(c, cs)),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(height: 160 * c, child: _buildVersionList(c, cs)),
            Divider(height: 1, color: cs.outlineVariant),
            Expanded(child: _buildDetail(c, cs)),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(double c, ColorScheme cs) {
    return Container(
      height: 36 * c,
      padding: EdgeInsets.only(left: 8 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: DragToMoveArea(child: const SizedBox.expand()),
          ),
          Positioned.fill(
            child: Row(
              children: [
                _toolbarButton(
                  c: c,
                  icon: Icons.arrow_back,
                  tooltip: Strings.t('back'),
                  onTap: () => Navigator.of(context).pop(),
                ),
                SizedBox(width: 6 * c),
                Icon(Icons.history, size: 14 * c, color: cs.onSurfaceVariant),
                SizedBox(width: 6 * c),
                Expanded(
                  child: DragToMoveArea(
                    child: Container(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${widget.item.info.title.trim().isEmpty ? widget.item.folderName : widget.item.info.title}'
                        ' · ${Strings.t('versionHistory')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12 * c, color: cs.onSurface),
                      ),
                    ),
                  ),
                ),
                _toolbarButton(
                  c: c,
                  icon: Icons.horizontal_rule,
                  tooltip: Strings.t('minimize'),
                  padding: 8,
                  iconSize: 16,
                  onTap: () => windowManager.minimize(),
                ),
                SizedBox(width: 4 * c),
                _toolbarButton(
                  c: c,
                  icon: _isMaximized ? Icons.crop_square : Icons.crop_16_9,
                  tooltip: Strings.t('maximize'),
                  padding: 8,
                  iconSize: 16,
                  onTap: _toggleMaximize,
                ),
                SizedBox(width: 4 * c),
                _toolbarButton(
                  c: c,
                  icon: Icons.close,
                  tooltip: Strings.t('closePanel'),
                  padding: 8,
                  iconSize: 16,
                  onTap: () => Navigator.of(context).pop(),
                  color: Colors.red.shade400,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbarButton({
    required double c,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? color,
    double padding = 5,
    double iconSize = 15,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(6 * c),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6 * c),
          hoverColor: cs.onSurface.withValues(alpha: 0.08),
          child: Padding(
            padding: EdgeInsets.all(padding * c),
            child: Icon(
              icon,
              size: iconSize * c,
              color: color ?? cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVersionList(double c, ColorScheme cs) {
    return SmoothScroll(
      builder: (context, controller, physics) => ListView.builder(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.all(12 * c),
        itemCount: _versions.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: EdgeInsets.only(bottom: 8 * c),
              child: Row(
                children: [
                  Icon(Icons.history, size: 13 * c, color: cs.onSurfaceVariant),
                  SizedBox(width: 6 * c),
                  Expanded(
                    child: Text(
                      '${Strings.t('versionEntriesTitle')} (${_versions.length})',
                      style: TextStyle(
                        fontSize: 12 * c,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          final meta = _versions[index - 1];
          final selected = meta.id == _selectedMeta?.id;
          return Padding(
            padding: EdgeInsets.only(bottom: 6 * c),
            child: Material(
              color: selected
                  ? cs.primaryContainer.withValues(alpha: 0.45)
                  : cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(7 * c),
              child: InkWell(
                borderRadius: BorderRadius.circular(7 * c),
                onTap: () => _selectVersion(meta),
                child: Container(
                  padding: EdgeInsets.all(9 * c),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7 * c),
                    border: Border.all(
                      color: selected ? cs.primary : cs.outlineVariant,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meta.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12 * c,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      SizedBox(height: 3 * c),
                      Text(
                        _formatDate(meta.createdAt),
                        style: TextStyle(
                          fontSize: 10 * c,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (meta.note.trim().isNotEmpty) ...[
                        SizedBox(height: 3 * c),
                        Text(
                          meta.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10 * c,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                      SizedBox(height: 3 * c),
                      Text(
                        Strings.tn('versionFileCount', {
                          'n': '${meta.fileCount}',
                        }),
                        style: TextStyle(
                          fontSize: 10 * c,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDetail(double c, ColorScheme cs) {
    if (_detailLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final data = _selectedData;
    if (data == null) {
      return _empty(cs, _error ?? Strings.t('versionLoadFailed'));
    }
    return Column(
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(12 * c, 8 * c, 12 * c, 6 * c),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  data.meta.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13 * c,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _openVersionFolder,
                icon: Icon(Icons.folder_open, size: 14 * c),
                label: Text(
                  Strings.t('versionOpenFolder'),
                  style: TextStyle(fontSize: 11 * c),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: DefaultTabController(
            key: ValueKey(data.meta.id),
            length: 3,
            child: Column(
              children: [
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  labelStyle: TextStyle(fontSize: 12 * c),
                  tabs: [
                    Tab(text: Strings.t('versionOverview')),
                    Tab(text: Strings.t('versionSource')),
                    Tab(text: Strings.t('versionFiles')),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildOverview(data, c, cs),
                      _buildSource(data, c, cs),
                      _buildFiles(data, c, cs),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOverview(ItemVersionData data, double c, ColorScheme cs) {
    final info = data.info;
    return SmoothScroll(
      builder: (context, controller, physics) => ListView(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.all(12 * c),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8 * c),
            child: Container(
              height: 220 * c,
              width: double.infinity,
              color: cs.surfaceContainerHigh,
              child: data.previewPath == null
                  ? Center(
                      child: Text(
                        Strings.t('versionNoPreview'),
                        style: TextStyle(
                          fontSize: 12 * c,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Image.file(
                      File(data.previewPath!),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Text(
                          Strings.t('versionNoPreview'),
                          style: TextStyle(
                            fontSize: 12 * c,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          SizedBox(height: 12 * c),
          if (info != null) ...[
            Text(
              info.title,
              style: TextStyle(
                fontSize: 16 * c,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            SizedBox(height: 8 * c),
            _infoRow(Strings.t('type'), info.type, c, cs),
            _infoRow(Strings.t('contentRating'), info.contentRating, c, cs),
            _infoRow(
              Strings.t('rating'),
              info.rating > 0
                  ? '${(info.rating / 2).toStringAsFixed(1)} / 5'
                  : '',
              c,
              cs,
            ),
            _infoRow(Strings.t('creator'), info.creator ?? '', c, cs),
            _infoRow(Strings.t('classLabel'), info.classes.join('、'), c, cs),
            if (info.description.trim().isNotEmpty) ...[
              SizedBox(height: 10 * c),
              Text(
                Strings.t('description'),
                style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
              ),
              SizedBox(height: 3 * c),
              SelectableText(
                info.description,
                style: TextStyle(fontSize: 12 * c, color: cs.onSurface),
              ),
            ],
            if (info.tags.isNotEmpty) ...[
              SizedBox(height: 10 * c),
              Text(
                Strings.t('tags'),
                style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
              ),
              SizedBox(height: 4 * c),
              Wrap(
                spacing: 4 * c,
                runSpacing: 4 * c,
                children: [
                  for (final tag in info.tags)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6 * c,
                        vertical: 2 * c,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4 * c),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(fontSize: 10 * c, color: cs.onSurface),
                      ),
                    ),
                ],
              ),
            ],
            if (data.subprojects.isNotEmpty) ...[
              SizedBox(height: 10 * c),
              Text(
                Strings.t('subprojects'),
                style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
              ),
              SizedBox(height: 4 * c),
              Wrap(
                spacing: 4 * c,
                runSpacing: 4 * c,
                children: [
                  for (final sub in data.subprojects)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6 * c,
                        vertical: 2 * c,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4 * c),
                      ),
                      child: Text(
                        sub.title,
                        style: TextStyle(fontSize: 10 * c, color: cs.onSurface),
                      ),
                    ),
                ],
              ),
              if (data.subprojectsTruncated) ...[
                SizedBox(height: 3 * c),
                Text(
                  Strings.tn('subprojectsTruncated', {
                    'n': '${SubprojectService.defaultLimit}',
                  }),
                  style: TextStyle(
                    fontSize: 10 * c,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ] else
            Text(
              Strings.t('versionNoInfo'),
              style: TextStyle(fontSize: 12 * c, color: cs.onSurfaceVariant),
            ),
          SizedBox(height: 14 * c),
          _metaRow(
            Strings.t('versionCreatedAt'),
            _formatDate(data.meta.createdAt),
            c,
            cs,
          ),
          if (data.meta.note.trim().isNotEmpty)
            _metaRow(Strings.t('srcNote'), data.meta.note, c, cs),
          _metaRow(
            Strings.t('versionFiles'),
            Strings.tn('versionFileCount', {'n': '${data.meta.fileCount}'}),
            c,
            cs,
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, double c, ColorScheme cs) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: 4 * c),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72 * c,
            child: Text(
              label,
              style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(fontSize: 12 * c, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(String label, String value, double c, ColorScheme cs) {
    return Padding(
      padding: EdgeInsets.only(bottom: 4 * c),
      child: Row(
        children: [
          SizedBox(
            width: 72 * c,
            child: Text(
              label,
              style: TextStyle(fontSize: 11 * c, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSource(ItemVersionData data, double c, ColorScheme cs) {
    final entries = data.source?.entries ?? const <SourceEntry>[];
    if (entries.isEmpty && data.sourceFiles.isEmpty) {
      return _empty(cs, Strings.t('versionNoSource'));
    }
    return SmoothScroll(
      builder: (context, controller, physics) => ListView(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.all(12 * c),
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) SizedBox(height: 8 * c),
            _sourceEntryCard(entries[i], data, c, cs),
          ],
          if (data.sourceFiles.isNotEmpty) ...[
            SizedBox(height: 14 * c),
            Row(
              children: [
                Icon(
                  Icons.attach_file,
                  size: 13 * c,
                  color: cs.onSurfaceVariant,
                ),
                SizedBox(width: 6 * c),
                Text(
                  '${Strings.t('srcAttachmentsTitle')} '
                  '(${data.sourceFiles.length})',
                  style: TextStyle(
                    fontSize: 12 * c,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
            SizedBox(height: 6 * c),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 96 * c,
                mainAxisExtent: 100 * c,
                crossAxisSpacing: 8 * c,
                mainAxisSpacing: 8 * c,
              ),
              itemCount: data.sourceFiles.length,
              itemBuilder: (context, index) => _buildSourceAttachmentTile(
                data,
                data.sourceFiles[index],
                c,
                cs,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSourceAttachmentTile(
    ItemVersionData data,
    VersionFileEntry f,
    double c,
    ColorScheme cs,
  ) {
    final name = f.path.split('/').last;
    final absPath = _sourceAbsPath(data, f.path);
    final isSelected = _selectedSourceFile == f.path;
    final lower = name.toLowerCase();
    final isImage = const [
      '.jpg',
      '.jpeg',
      '.png',
      '.gif',
      '.webp',
    ].any((ext) => lower.endsWith(ext));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      // 只挂 onTap，手判双击：注册 onDoubleTap 会让单击延迟到双击判定超时。
      child: GestureDetector(
        onTap: () => _handleSourceTap(data, f),
        // 吸收右键，避免在附件磁贴上右键时触发页面空白返回。
        onSecondaryTapUp: (_) {},
        child: Tooltip(
          message: name,
          waitDuration: const Duration(milliseconds: 500),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? cs.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              border: isSelected
                  ? Border.all(color: cs.primary, width: 1.5)
                  : null,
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
                  child: isImage
                      ? GifImage(
                          file: File(absPath),
                          gifMode: GifDisplayMode.hover,
                          cacheWidth: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_) => Icon(
                            Icons.attach_file,
                            size: 26 * c,
                            color: cs.onSurfaceVariant,
                          ),
                        )
                      : Icon(
                          Icons.attach_file,
                          size: 26 * c,
                          color: cs.onSurfaceVariant,
                        ),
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
                      color: isSelected ? cs.primary : cs.onSurface,
                      fontWeight: isSelected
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

  Widget _sourceEntryCard(
    SourceEntry entry,
    ItemVersionData data,
    double c,
    ColorScheme cs,
  ) {
    final sourcePaths = data.sourceFiles.map((f) => f.path).toSet();
    final referenced = entry.attachments.where(sourcePaths.contains).toList();
    return Container(
      padding: EdgeInsets.all(10 * c),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8 * c),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.files.isNotEmpty)
            _sourceLine('versionFiles', entry.files.join('、'), c, cs),
          if (entry.platformUrl.trim().isNotEmpty)
            _sourceLine(
              'srcPlatform',
              entry.platformUrl,
              c,
              cs,
              selectable: true,
            ),
          if (entry.downloadUrl.trim().isNotEmpty)
            _sourceLine(
              'srcDownload',
              entry.downloadUrl,
              c,
              cs,
              selectable: true,
            ),
          if (entry.processing.trim().isNotEmpty)
            _sourceLine('srcProcessing', entry.processing, c, cs),
          if (entry.note.trim().isNotEmpty)
            _sourceLine('srcNote', entry.note, c, cs),
          if (referenced.isNotEmpty) ...[
            SizedBox(height: 4 * c),
            Wrap(
              spacing: 6 * c,
              runSpacing: 4 * c,
              children: [
                for (final rel in referenced)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    avatar: Icon(
                      Icons.attach_file,
                      size: 12 * c,
                      color: cs.onSurfaceVariant,
                    ),
                    label: Text(
                      rel.split('/').last,
                      style: TextStyle(fontSize: 10 * c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _openSourceFileRel(data, rel),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _sourceLine(
    String labelKey,
    String value,
    double c,
    ColorScheme cs, {
    bool selectable = false,
  }) {
    final text = selectable
        ? SelectableText(
            value,
            style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
          )
        : Text(
            value,
            style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
          );
    return Padding(
      padding: EdgeInsets.only(bottom: 4 * c),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 65 * c,
            child: Text(
              Strings.t(labelKey),
              style: TextStyle(fontSize: 10 * c, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(child: text),
        ],
      ),
    );
  }

  Widget _buildFiles(ItemVersionData data, double c, ColorScheme cs) {
    if (data.files.isEmpty) {
      return _empty(cs, Strings.t('versionNoFiles'));
    }
    return ListView.builder(
      padding: EdgeInsets.all(12 * c),
      itemCount: data.files.length,
      itemBuilder: (context, index) {
        final f = data.files[index];
        return Container(
          padding: EdgeInsets.symmetric(horizontal: 8 * c, vertical: 6 * c),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: cs.outlineVariant, width: 0.5),
            ),
          ),
          child: Row(
            children: [
              Icon(
                f.isDir ? Icons.folder_outlined : Icons.insert_drive_file,
                size: 15 * c,
                color: f.isDir ? Colors.amber : cs.onSurfaceVariant,
              ),
              SizedBox(width: 7 * c),
              Expanded(
                child: Text(
                  f.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11 * c, color: cs.onSurface),
                ),
              ),
              SizedBox(width: 10 * c),
              if (!f.isDir)
                Text(
                  _formatSize(f.sizeInBytes),
                  style: TextStyle(
                    fontSize: 10 * c,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              SizedBox(width: 12 * c),
              Text(
                _formatDate(f.modifiedTime),
                style: TextStyle(fontSize: 10 * c, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _empty(ColorScheme cs, String text) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history,
            size: 40,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 10),
          Text(
            text,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }
}
