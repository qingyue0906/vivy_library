enum ScriptRunStatus { running, success, failed, cancelled }

/// 一次运行请求。上下文以字符串形式传入，运行器不解析业务内容。
class ScriptExecutionRequest {
  final String scriptId;
  final String scriptName;
  final String scriptVersion;
  final ResolvedPythonRef runtime;
  final String packageDir;
  final String entryPath;
  final String dataDir;
  final String depsDir;
  final String contextJson;
  final ScriptRunMode mode;

  const ScriptExecutionRequest({
    required this.scriptId,
    required this.scriptName,
    required this.scriptVersion,
    required this.runtime,
    required this.packageDir,
    required this.entryPath,
    required this.dataDir,
    required this.depsDir,
    required this.contextJson,
    required this.mode,
  });
}

enum ScriptRunMode { result, terminal, silent }

/// 运行器只需要运行时的这几个字段；避免模型层依赖服务层。
class ResolvedPythonRef {
  final String runtimeId;
  final String label;
  final String executable;
  final List<String> prefixArgs;
  final String? managedVersion;

  const ResolvedPythonRef({
    required this.runtimeId,
    required this.label,
    required this.executable,
    this.prefixArgs = const [],
    this.managedVersion,
  });
}

class ScriptRunException implements Exception {
  final String code;
  final String detail;

  const ScriptRunException(this.code, this.detail);

  @override
  String toString() => 'ScriptRunException($code): $detail';
}

const int kScriptOutputLimit = 512 * 1024;
