enum PythonSelectionKind { auto, managed, custom }

class PythonSelection {
  final PythonSelectionKind kind;
  final String? managedVersion;
  final String? customPath;

  const PythonSelection.auto()
    : kind = PythonSelectionKind.auto,
      managedVersion = null,
      customPath = null;

  const PythonSelection.managed(String this.managedVersion)
    : kind = PythonSelectionKind.managed,
      customPath = null;

  const PythonSelection.custom(String this.customPath)
    : kind = PythonSelectionKind.custom,
      managedVersion = null;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (managedVersion != null) 'version': managedVersion,
    if (customPath != null) 'path': customPath,
  };

  static PythonSelection? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    switch (kind) {
      case 'auto':
        return const PythonSelection.auto();
      case 'managed':
        final v = raw['version'];
        if (v is String &&
            RegExp(r'^[0-9A-Za-z._-]+$').hasMatch(v) &&
            v != '.' &&
            v != '..') {
          return PythonSelection.managed(v);
        }
        return null;
      case 'custom':
        final p = raw['path'];
        if (p is String && p.isNotEmpty) return PythonSelection.custom(p);
        return null;
      default:
        return null;
    }
  }

  String get storageKey {
    switch (kind) {
      case PythonSelectionKind.auto:
        return 'auto';
      case PythonSelectionKind.managed:
        return 'managed:$managedVersion';
      case PythonSelectionKind.custom:
        return 'custom:$customPath';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PythonSelection && other.storageKey == storageKey;

  @override
  int get hashCode => storageKey.hashCode;
}

/// 探针得到的 Python 解释器信息。
class PythonInfo {
  final String version;
  final String cacheTag;
  final String platformTag;
  final bool hasPip;

  const PythonInfo({
    required this.version,
    required this.cacheTag,
    required this.platformTag,
    required this.hasPip,
  });

  String get abiTag {
    final raw = '$cacheTag-$platformTag';
    final safe = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return safe.isEmpty ? 'unknown' : safe;
  }

  int get majorMinor {
    final parts = version.split('.');
    if (parts.length < 2) return 0;
    final major = int.tryParse(parts[0]) ?? 0;
    final minor = int.tryParse(parts[1]) ?? 0;
    return major * 100 + minor;
  }
}

class PythonProbeException implements Exception {
  final String code;
  final String detail;

  const PythonProbeException(this.code, this.detail);

  @override
  String toString() => 'PythonProbeException($code): $detail';
}

/// 已解析、可直接用于启动脚本的 Python。
class ResolvedPython {
  final PythonSelection selection;
  final String runtimeId;
  final String label;
  final String executable;
  final List<String> prefixArgs;
  final String? managedVersion;
  final String? managedDir;
  final PythonInfo info;

  const ResolvedPython({
    required this.selection,
    required this.runtimeId,
    required this.label,
    required this.executable,
    this.prefixArgs = const [],
    this.managedVersion,
    this.managedDir,
    required this.info,
  });

  String get abiTag => info.abiTag;
  bool get hasPip => info.hasPip;
}

/// python/ 目录下的托管版本。
class ManagedPythonRuntime {
  final String versionDir;
  final String directory;
  final String executable;
  final PythonInfo? info;
  final String? error;
  final int? sizeInBytes;

  const ManagedPythonRuntime({
    required this.versionDir,
    required this.directory,
    required this.executable,
    this.info,
    this.error,
    this.sizeInBytes,
  });

  bool get isValid => info != null && error == null;
  String get displayVersion => info?.version ?? versionDir;
}

enum PythonDownloadPhase { downloading, extracting, preparingPip, verifying, done }

class PythonDownloadState {
  final String version;
  final PythonDownloadPhase phase;
  final int receivedBytes;
  final int? totalBytes;
  final bool cancelling;

  const PythonDownloadState({
    required this.version,
    required this.phase,
    this.receivedBytes = 0,
    this.totalBytes,
    this.cancelling = false,
  });

  double? get progress {
    final total = totalBytes;
    if (phase != PythonDownloadPhase.downloading) return null;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  PythonDownloadState copyWith({
    PythonDownloadPhase? phase,
    int? receivedBytes,
    int? totalBytes,
    bool? cancelling,
  }) => PythonDownloadState(
    version: version,
    phase: phase ?? this.phase,
    receivedBytes: receivedBytes ?? this.receivedBytes,
    totalBytes: totalBytes ?? this.totalBytes,
    cancelling: cancelling ?? this.cancelling,
  );
}

class PythonDownloadException implements Exception {
  final String code;
  final String detail;

  const PythonDownloadException(this.code, this.detail);

  @override
  String toString() => 'PythonDownloadException($code): $detail';
}

class PythonDownloadCancelled implements Exception {
  const PythonDownloadCancelled();
}
