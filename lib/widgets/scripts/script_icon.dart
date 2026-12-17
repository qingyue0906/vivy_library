import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../models/script_manifest.dart';

/// 内置图标名称 → 固定的 IconData 映射。
///
/// 使用静态映射而不是动态构造 IconData，避免 Flutter 的图标树摇裁剪。
const Map<String, IconData> kBuiltinScriptIcons = {
  'auto_awesome': Icons.auto_awesome,
  'book': Icons.book,
  'brush': Icons.brush,
  'build': Icons.build,
  'cleaning_services': Icons.cleaning_services,
  'code': Icons.code,
  'collections': Icons.collections,
  'content_cut': Icons.content_cut,
  'delete': Icons.delete_outline,
  'description': Icons.description,
  'download': Icons.download,
  'edit': Icons.edit,
  'extension': Icons.extension,
  'file_copy': Icons.file_copy,
  'filter_alt': Icons.filter_alt,
  'folder': Icons.folder,
  'folder_open': Icons.folder_open,
  'image': Icons.image,
  'info': Icons.info_outline,
  'label': Icons.label,
  'language': Icons.language,
  'list': Icons.list,
  'movie': Icons.movie,
  'music_note': Icons.music_note,
  'play_arrow': Icons.play_arrow,
  'refresh': Icons.refresh,
  'rename_box': Icons.drive_file_rename_outline,
  'save': Icons.save,
  'search': Icons.search,
  'settings': Icons.settings,
  'sort': Icons.sort,
  'star': Icons.star,
  'sync': Icons.sync,
  'terminal': Icons.terminal,
  'translate': Icons.translate,
  'upload': Icons.upload,
  'visibility': Icons.visibility,
  'work': Icons.work,
  'zip': Icons.folder_zip,
};

IconData builtinScriptIcon(String? name) =>
    kBuiltinScriptIcons[name] ?? Icons.extension;

class ScriptIcon extends StatelessWidget {
  final ScriptIconSpec icon;
  final String packageDir;
  final double size;

  const ScriptIcon({
    super.key,
    required this.icon,
    required this.packageDir,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    if (icon.type == ScriptIconType.builtin) {
      return Icon(
        builtinScriptIcon(icon.name),
        size: size,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }
    final rel = icon.path ?? '';
    final file = File(p.join(packageDir, rel));
    return _ScriptFileIcon(file: file, size: size);
  }
}

class _ScriptFileIcon extends StatefulWidget {
  final File file;
  final double size;

  const _ScriptFileIcon({required this.file, required this.size});

  @override
  State<_ScriptFileIcon> createState() => _ScriptFileIconState();
}

class _ScriptFileIconState extends State<_ScriptFileIcon> {
  Future<_IconData?>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ScriptFileIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) _load();
  }

  void _load() {
    final file = widget.file;
    String key = file.path;
    try {
      final stat = file.statSync();
      key = '${file.path}|${stat.modified.microsecondsSinceEpoch}|${stat.size}';
    } catch (_) {}
    _future = _IconCache.load(key, file);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_IconData?>(
      future: _future,
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) {
          return Icon(
            Icons.extension,
            size: widget.size,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );
        }
        if (data.svg != null) {
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: SvgPicture.memory(
              data.svg!,
              fit: BoxFit.contain,
              placeholderBuilder: (_) => _fallback(context),
            ),
          );
        }
        return Image.memory(
          data.raster!,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _fallback(context),
        );
      },
    );
  }

  Widget _fallback(BuildContext context) => Icon(
    Icons.extension,
    size: widget.size,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

class _IconData {
  final Uint8List? raster;
  final Uint8List? svg;

  const _IconData({this.raster, this.svg});
}

class _IconCache {
  static final Map<String, Future<_IconData?>> _cache = {};

  static Future<_IconData?> load(String key, File file) {
    return _cache.putIfAbsent(key, () async {
      try {
        if (!await file.exists()) return null;
        final bytes = await file.readAsBytes();
        final lower = file.path.toLowerCase();
        if (lower.endsWith('.svg')) {
          return _IconData(svg: bytes);
        }
        if (lower.endsWith('.ico')) {
          final decoded = img.decodeIco(bytes);
          if (decoded == null) return null;
          return _IconData(raster: Uint8List.fromList(img.encodePng(decoded)));
        }
        if (lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp') ||
            lower.endsWith('.gif')) {
          return _IconData(raster: bytes);
        }
        return null;
      } catch (_) {
        return null;
      }
    });
  }
}
