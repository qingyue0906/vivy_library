/// 文件大小 → 易读字符串（B / KB / MB / GB）。
String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// 时间 → `yyyy-MM-dd HH:mm`，[withSeconds] 为 true 时追加 `:ss`。
String formatDateTime(DateTime dt, {bool withSeconds = false}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final base =
      '${dt.year}-${two(dt.month)}-${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}';
  return withSeconds ? '$base:${two(dt.second)}' : base;
}
