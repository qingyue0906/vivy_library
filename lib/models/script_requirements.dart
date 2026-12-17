enum RequirementStatus {
  satisfied,
  missing,
  mismatch,
  skipped,
  invalid,
  unsupported,
}

class RequirementEntry {
  final int line;
  final String raw;

  /// 去除注释后的规范依赖声明，可直接作为 pip 参数。
  final String? spec;
  final String? name;
  final String? specifier;
  final RequirementStatus status;
  final String? installedVersion;
  final String? reason;

  const RequirementEntry({
    required this.line,
    required this.raw,
    this.spec,
    this.name,
    this.specifier,
    required this.status,
    this.installedVersion,
    this.reason,
  });

  bool get installable =>
      spec != null &&
      (status == RequirementStatus.satisfied ||
          status == RequirementStatus.missing ||
          status == RequirementStatus.mismatch);

  bool get needsInstall =>
      status == RequirementStatus.missing ||
      status == RequirementStatus.mismatch;

  static RequirementStatus parseStatus(dynamic value) {
    switch (value) {
      case 'satisfied':
        return RequirementStatus.satisfied;
      case 'missing':
        return RequirementStatus.missing;
      case 'mismatch':
        return RequirementStatus.mismatch;
      case 'skipped':
        return RequirementStatus.skipped;
      case 'unsupported':
        return RequirementStatus.unsupported;
      case 'invalid':
      default:
        return RequirementStatus.invalid;
    }
  }
}

class RequirementReport {
  final List<RequirementEntry> entries;
  final String? error;
  final bool parsed;

  const RequirementReport({
    this.entries = const [],
    this.error,
    this.parsed = true,
  });

  bool get hasFile => entries.isNotEmpty || error != null;
  bool get hasIssues => entries.any(
    (e) =>
        e.status == RequirementStatus.missing ||
        e.status == RequirementStatus.mismatch ||
        e.status == RequirementStatus.invalid ||
        e.status == RequirementStatus.unsupported,
  );
  bool get hasMissing => entries.any((e) => e.needsInstall);
  List<RequirementEntry> get missing =>
      entries.where((e) => e.needsInstall && e.installable).toList();
  List<RequirementEntry> get installable =>
      entries.where((e) => e.installable).toList();
  List<RequirementEntry> get blocked => entries
      .where(
        (e) =>
            e.status == RequirementStatus.invalid ||
            e.status == RequirementStatus.unsupported,
      )
      .toList();
}

class DependencyInstallResult {
  final String scriptId;
  final String? abiTag;
  final bool success;
  final int exitCode;
  final String output;
  final String? error;

  const DependencyInstallResult({
    required this.scriptId,
    required this.abiTag,
    required this.success,
    this.exitCode = -1,
    this.output = '',
    this.error,
  });
}

class ScriptDependencyException implements Exception {
  final String code;
  final String detail;

  const ScriptDependencyException(this.code, this.detail);

  @override
  String toString() => 'ScriptDependencyException($code): $detail';
}
