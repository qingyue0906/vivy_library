import 'dart:io' show File;

import 'script_manifest.dart';

class InstalledScript {
  final ScriptManifest manifest;
  final String packageDir;
  final bool enabled;

  const InstalledScript({
    required this.manifest,
    required this.packageDir,
    required this.enabled,
  });

  String get id => manifest.id;
  String get version => manifest.version;

  InstalledScript copyWith({bool? enabled}) => InstalledScript(
    manifest: manifest,
    packageDir: packageDir,
    enabled: enabled ?? this.enabled,
  );
}

class InvalidScriptPackage {
  final String directoryName;
  final String path;
  final String error;

  const InvalidScriptPackage({
    required this.directoryName,
    required this.path,
    required this.error,
  });
}

/// prepareImport 生成的暂存导入计划；提交或取消后必须清理暂存目录。
class ScriptImportPlan {
  final String stagingRoot;
  final String packageRoot;
  final ScriptManifest manifest;
  final bool isUpdate;
  final String? existingVersion;

  const ScriptImportPlan({
    required this.stagingRoot,
    required this.packageRoot,
    required this.manifest,
    required this.isUpdate,
    this.existingVersion,
  });

  bool get hasRequirementsFile {
    try {
      return File('$packageRoot/requirements.txt').existsSync();
    } catch (_) {
      return false;
    }
  }
}
