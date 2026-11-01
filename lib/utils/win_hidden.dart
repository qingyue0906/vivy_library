import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' show FILE_ATTRIBUTE_HIDDEN, SetFileAttributes;

/// 给目录设置 Windows 隐藏属性（仅 Windows；已隐藏时重复设置无副作用）。
void setHiddenDirectory(String dirPath) {
  if (!Platform.isWindows) return;
  // win32 路径参数用原生分隔符最稳；路径含 '/' 时 SetFileAttributes
  // 通常也能解析，但统一规范化避免边角问题。
  final normalized = dirPath.replaceAll('/', r'\');
  final native = normalized.toNativeUtf16();
  try {
    final ok = SetFileAttributes(native, FILE_ATTRIBUTE_HIDDEN);
    if (ok == 0) {
      // 隐藏失败不影响数据本身，静默降级即可。
      return;
    }
  } finally {
    malloc.free(native);
  }
}
