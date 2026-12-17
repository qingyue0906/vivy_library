import 'package:path/path.dart' as p;

import '../app_data_service.dart';

/// 脚本子系统统一目录布局：
///
/// ```text
/// <baseDir>/scripts/
///   installed/<id>/         脚本包
///   data/state.json         启用状态
///   data/<id>/data/         脚本持久化数据
///   data/<id>/deps/<abi>/   按脚本与 Python ABI 隔离的依赖
///   python/<version>/       便携 Python
///   runtime/                bootstrap 与依赖探针
///   cache/                  版本目录缓存、下载/导入/恢复暂存、终端临时文件
///   backup/                 旧脚本隔离备份
/// ```
class ScriptPaths {
  const ScriptPaths();

  String get baseDir => AppDataService.baseDir;
  String get scriptsRoot => p.join(baseDir, 'scripts');
  String get installedDir => p.join(scriptsRoot, 'installed');
  String get dataRoot => p.join(scriptsRoot, 'data');
  String get statePath => p.join(dataRoot, 'state.json');
  String get pythonDir => p.join(scriptsRoot, 'python');
  String get cacheDir => p.join(scriptsRoot, 'cache');
  String get runtimeDir => p.join(scriptsRoot, 'runtime');
  String get backupDir => p.join(scriptsRoot, 'backup');

  String get bootstrapPath => p.join(runtimeDir, 'bootstrap.py');
  String get probeScriptPath => p.join(runtimeDir, 'requirements_probe.py');
  String get tmpDir => p.join(cacheDir, 'tmp');
  String get downloadsDir => p.join(cacheDir, 'downloads');
  String get importsDir => p.join(cacheDir, 'imports');
  String get restoreDir => p.join(cacheDir, 'restore');
  String get validateDir => p.join(cacheDir, 'validate');
  String get stagingDir => p.join(cacheDir, 'staging');
  String get catalogCachePath => p.join(cacheDir, 'python-catalog.json');

  String scriptDataRoot(String scriptId) => p.join(dataRoot, scriptId);
  String scriptDataDir(String scriptId) => p.join(scriptDataRoot(scriptId), 'data');
  String depsDir(String scriptId, String abiTag) =>
      p.join(scriptDataRoot(scriptId), 'deps', abiTag);
}
