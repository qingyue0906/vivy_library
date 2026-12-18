/// 一个资源库快照的元数据记录。
///
/// [id] 即快照目录名（时间戳+随机后缀，创建后不可变），
/// [name]/[note] 为可编辑的展示名称与备注（存于 index.json），
/// [sourcePath] 是所属资源库的绝对路径（用于返回与归属展示），
/// [groupId] 是所属资源库快照组的稳定目录 ID（不随路径变化），
/// [createdAt] 创建时间，[sizeBytes] 快照逻辑大小（tree.json + 引用的预览图）。
class SnapshotMeta {
  final String id;
  final String name;
  final String note;
  final String sourcePath;
  final String groupId;
  final DateTime createdAt;
  final int sizeBytes;

  const SnapshotMeta({
    required this.id,
    required this.name,
    required this.note,
    required this.sourcePath,
    this.groupId = '',
    required this.createdAt,
    this.sizeBytes = 0,
  });

  factory SnapshotMeta.fromJson(
    Map<String, dynamic> json, {
    String groupId = '',
  }) {
    return SnapshotMeta(
      id: json['id'] as String,
      name: json['name'] as String,
      note: json['note'] as String? ?? '',
      sourcePath: json['sourcePath'] as String,
      groupId: groupId,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      sizeBytes: json['sizeBytes'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'note': note,
    'sourcePath': sourcePath,
    'createdAt': createdAt.toIso8601String(),
    'sizeBytes': sizeBytes,
  };

  SnapshotMeta copyWith({
    String? name,
    String? note,
    int? sizeBytes,
    String? sourcePath,
    String? groupId,
  }) {
    return SnapshotMeta(
      id: id,
      name: name ?? this.name,
      note: note ?? this.note,
      sourcePath: sourcePath ?? this.sourcePath,
      groupId: groupId ?? this.groupId,
      createdAt: createdAt,
      sizeBytes: sizeBytes ?? this.sizeBytes,
    );
  }
}

/// 按资源库归属的快照组（"管理所有快照"页按组展示）。
///
/// [id] 为组目录名，是稳定 ID；[libraryPath] 为可编辑的当前资源库路径；
/// [snapshots] 为该组下的全部快照（顺序=组内 index.json 顺序）。
class SnapshotGroup {
  final String id;
  final String libraryPath;
  final List<SnapshotMeta> snapshots;

  const SnapshotGroup({
    required this.id,
    required this.libraryPath,
    required this.snapshots,
  });
}
