/// 项目内部自动发现的子项目。
///
/// 子项目不写入 info.json，完全由文件系统派生：
/// - 从项目根目录向下查找“最近的后代项目”（带 info.json 且 define 不是 dir/hide）；
/// - 找到项目后不再继续向下扫描，它自己的子项目归它自己。
class SubprojectEntry {
  /// 父项目根目录绝对路径。
  final String parentPath;

  /// 子项目目录绝对路径。
  final String path;

  /// 相对父项目的路径，统一使用 / 分隔，用于提示和去重。
  final String relativePath;

  /// 展示标题：info.title 优先，空则回退文件夹名。
  final String title;

  /// 子项目 info 中的类型，可能为空。
  final String type;

  /// 子项目 info 中的 uuid，可能为空。
  final String? uuid;

  const SubprojectEntry({
    required this.parentPath,
    required this.path,
    required this.relativePath,
    required this.title,
    this.type = '',
    this.uuid,
  });

  factory SubprojectEntry.fromJson(
    Map<String, dynamic> json, {
    String parentPath = '',
  }) {
    return SubprojectEntry(
      parentPath: parentPath,
      path: json['path'] as String? ?? '',
      relativePath: json['relativePath'] as String? ?? '',
      title: json['title'] as String? ?? '',
      type: json['type'] as String? ?? '',
      uuid: json['uuid'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'relativePath': relativePath,
        'title': title,
        if (type.isNotEmpty) 'type': type,
        if (uuid != null && uuid!.isNotEmpty) 'uuid': uuid,
      };
}
