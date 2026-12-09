import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/item_info.dart';

/// 项目/文件夹 `info.json` 的读写辅助。
///
/// 集中处理“uuid 为空时生成”和缩进 JSON 写盘，避免各编辑入口各写一份。
class ItemInfoWriter {
  ItemInfoWriter._();

  /// uuid 为空时生成 v4；已有则原样返回。
  static ItemInfo ensureUuid(ItemInfo info) {
    if (info.uuid == null || info.uuid!.isEmpty) {
      return info.copyWith(uuid: const Uuid().v4());
    }
    return info;
  }

  /// 把 [info] 写入 [folderPath]/info.json。
  static Future<void> write(String folderPath, ItemInfo info) async {
    final file = File('$folderPath${Platform.pathSeparator}info.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(info.toJson()),
    );
  }
}
