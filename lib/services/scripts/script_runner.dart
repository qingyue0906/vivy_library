import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../models/script_run.dart';
import '../../models/script_runtime.dart';
import 'script_paths.dart';

class ScriptBusyException implements Exception {
  final String detail;
  const ScriptBusyException(this.detail);
  @override
  String toString() => 'ScriptBusyException: $detail';
}

class ScriptRunResult {
  final int exitCode;
  final bool cancelled;
  final Duration duration;
  final String stdout;
  final String stderr;
  final bool stdoutTruncated;
  final bool stderrTruncated;

  const ScriptRunResult({
    required this.exitCode,
    required this.cancelled,
    required this.duration,
    required this.stdout,
    required this.stderr,
    required this.stdoutTruncated,
    required this.stderrTruncated,
  });
}

/// 一次正在运行或已结束的脚本任务，界面可直接监听它获取实时输出。
class ScriptRunJob extends ChangeNotifier {
  final String id;
  final String scriptId;
  final String scriptName;
  final String scriptVersion;
  final String runtimeId;
  final String? managedVersion;
  final ScriptRunMode mode;
  final DateTime startedAt;

  ScriptRunStatus status = ScriptRunStatus.running;
  int? exitCode;
  Duration? duration;
  String? errorCode;
  String? errorDetail;
  int? pid;

  final StringBuffer _stdout = StringBuffer();
  final StringBuffer _stderr = StringBuffer();
  bool stdoutTruncated = false;
  bool stderrTruncated = false;

  final Completer<ScriptRunResult> _done = Completer<ScriptRunResult>();
  Process? _process;
  bool _cancelRequested = false;

  ScriptRunJob({
    required this.id,
    required this.scriptId,
    required this.scriptName,
    required this.scriptVersion,
    required this.runtimeId,
    required this.managedVersion,
    required this.mode,
  }) : startedAt = DateTime.now();

  Future<ScriptRunResult> get done => _done.future;
  bool get isDone => _done.isCompleted;
  String get stdout => _stdout.toString();
  String get stderr => _stderr.toString();

  void _appendStdout(String chunk) {
    if (stdoutTruncated) return;
    final remaining = kScriptOutputLimit - _stdout.length;
    if (remaining <= 0) {
      stdoutTruncated = true;
      return;
    }
    if (chunk.length > remaining) {
      _stdout.write(chunk.substring(0, remaining));
      stdoutTruncated = true;
    } else {
      _stdout.write(chunk);
    }
    notifyListeners();
  }

  void _appendStderr(String chunk) {
    if (stderrTruncated) return;
    final remaining = kScriptOutputLimit - _stderr.length;
    if (remaining <= 0) {
      stderrTruncated = true;
      return;
    }
    if (chunk.length > remaining) {
      _stderr.write(chunk.substring(0, remaining));
      stderrTruncated = true;
    } else {
      _stderr.write(chunk);
    }
    notifyListeners();
  }

  void notifyFinished() => notifyListeners();

  Future<void> cancel() async {
    if (isDone || _cancelRequested) return;
    _cancelRequested = true;
    final proc = _process;
    if (proc == null) return;
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', [
          '/PID',
          '${proc.pid}',
          '/T',
          '/F',
        ], runInShell: false).timeout(const Duration(seconds: 5));
      } catch (_) {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    } else {
      try {
        proc.kill(ProcessSignal.sigterm);
      } catch (_) {}
    }
  }
}

/// 负责启动脚本进程、收集输出、取消任务和终端模式。
class ScriptRunner {
  final ScriptPaths paths;
  final String Function() bootstrapPath;
  final void Function()? onJobsChanged;

  final Map<String, ScriptRunJob> _active = {};

  ScriptRunner({
    required this.paths,
    required this.bootstrapPath,
    this.onJobsChanged,
  });

  List<ScriptRunJob> get activeJobs => List.unmodifiable(_active.values);
  bool get hasActiveJobs => _active.isNotEmpty;

  bool isScriptBusy(String scriptId) =>
      _active.values.any((j) => j.scriptId == scriptId);

  bool isManagedVersionBusy(String versionDir) =>
      _active.values.any((j) => j.managedVersion == versionDir);

  String _newJobId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return '${now}_${Random().nextInt(1 << 30)}';
  }

  Map<String, String> _buildEnvironment() {
    return {
      ...Platform.environment,
      'PYTHONUTF8': '1',
      'PYTHONIOENCODING': 'utf-8',
      'PYTHONDONTWRITEBYTECODE': '1',
      'PYTHONUNBUFFERED': '1',
    };
  }

  List<String> _bootstrapArgs(
    ScriptExecutionRequest req, {
    String? contextFile,
  }) {
    return [
      ...req.runtime.prefixArgs,
      bootstrapPath(),
      '--entry',
      req.entryPath,
      '--package',
      req.packageDir,
      '--deps',
      req.depsDir,
      if (contextFile != null) ...['--context-file', contextFile],
    ];
  }

  /// 启动一次脚本任务。同一脚本同时只允许一个任务运行。
  Future<ScriptRunJob> start(ScriptExecutionRequest req) async {
    if (isScriptBusy(req.scriptId)) {
      throw ScriptBusyException(req.scriptId);
    }
    final job = ScriptRunJob(
      id: _newJobId(),
      scriptId: req.scriptId,
      scriptName: req.scriptName,
      scriptVersion: req.scriptVersion,
      runtimeId: req.runtime.runtimeId,
      managedVersion: req.runtime.managedVersion,
      mode: req.mode,
    );

    // 先占位再 await，确保同一脚本的并发触发严格串行判定。
    _active[job.id] = job;
    onJobsChanged?.call();

    Process process;
    try {
      await Directory(req.dataDir).create(recursive: true);
      process = await Process.start(
        req.runtime.executable,
        _bootstrapArgs(req),
        workingDirectory: req.packageDir,
        environment: _buildEnvironment(),
        runInShell: false,
      );
    } catch (e) {
      _active.remove(job.id);
      onJobsChanged?.call();
      throw ScriptRunException('launchFailed', '$e');
    }

    job._process = process;
    job.pid = process.pid;

    // 写入 stdin：上下文 JSON，随后关闭。
    unawaited(() async {
      try {
        process.stdin.add(utf8.encode(req.contextJson));
        await process.stdin.flush();
        await process.stdin.close();
      } catch (_) {
        // 脚本可能提前退出 / 不读取 stdin，忽略管道关闭错误。
      }
    }());

    const decoder = Utf8Decoder(allowMalformed: true);
    final outDone = Completer<void>();
    final errDone = Completer<void>();
    process.stdout.transform(decoder).listen(
      job._appendStdout,
      onError: (_) {},
      onDone: () {
        if (!outDone.isCompleted) outDone.complete();
      },
    );
    process.stderr.transform(decoder).listen(
      job._appendStderr,
      onError: (_) {},
      onDone: () {
        if (!errDone.isCompleted) errDone.complete();
      },
    );

    unawaited(() async {
      int code;
      Object? waitError;
      try {
        code = await process.exitCode;
      } catch (e) {
        code = -1;
        waitError = e;
      }
      // 等管道把尾部输出全部读完，避免丢失最后几行。
      try {
        await Future.wait([outDone.future, errDone.future])
            .timeout(const Duration(seconds: 3));
      } catch (_) {}

      final result = ScriptRunResult(
        exitCode: code,
        cancelled: job._cancelRequested,
        duration: DateTime.now().difference(job.startedAt),
        stdout: job.stdout,
        stderr: job.stderr,
        stdoutTruncated: job.stdoutTruncated,
        stderrTruncated: job.stderrTruncated,
      );
      job.exitCode = code;
      job.duration = result.duration;
      if (job._cancelRequested) {
        job.status = ScriptRunStatus.cancelled;
      } else if (waitError != null || code != 0) {
        job.status = ScriptRunStatus.failed;
        if (waitError != null) {
          job.errorCode = 'waitFailed';
          job.errorDetail = '$waitError';
        }
      } else {
        job.status = ScriptRunStatus.success;
      }
      _active.remove(job.id);
      onJobsChanged?.call();
      job.notifyFinished();
      if (!job._done.isCompleted) job._done.complete(result);
    }());

    return job;
  }

  /// 在独立控制台窗口中启动脚本（Windows）。
  Future<void> launchTerminal(ScriptExecutionRequest req) async {
    if (!Platform.isWindows) {
      throw const ScriptRunException(
        'terminalUnsupported',
        'Terminal mode is only supported on Windows',
      );
    }
    final tmpDir = Directory(paths.tmpDir);
    await tmpDir.create(recursive: true);
    final jobId = _newJobId();
    final contextFile = File(p.join(tmpDir.path, 'context-$jobId.json'));
    final launcher = File(p.join(tmpDir.path, 'run-$jobId.cmd'));
    try {
      await contextFile.writeAsString(req.contextJson, encoding: utf8, flush: true);
    } catch (e) {
      throw ScriptRunException('launchFailed', '$e');
    }

    String q(String value) => '"${value.replaceAll('%', '%%')}"';
    final commandParts = <String>[
      q(req.runtime.executable),
      ...req.runtime.prefixArgs.map(q),
      q(bootstrapPath()),
      '--entry',
      q(req.entryPath),
      '--package',
      q(req.packageDir),
      '--deps',
      q(req.depsDir),
      '--context-file',
      q(contextFile.path),
    ];
    final script = StringBuffer()
      ..writeln('@echo off')
      ..writeln('chcp 65001 >nul')
      ..writeln('set "PYTHONUTF8=1"')
      ..writeln('set "PYTHONIOENCODING=utf-8"')
      ..writeln('set "PYTHONDONTWRITEBYTECODE=1"')
      ..writeln('set "PYTHONUNBUFFERED=1"')
      ..writeln(commandParts.join(' '));
    try {
      await launcher.writeAsString(script.toString(), encoding: utf8, flush: true);
      await Process.start(
        'cmd',
        ['/c', 'start', '', 'cmd', '/k', 'call', launcher.path],
        workingDirectory: req.packageDir,
        environment: _buildEnvironment(),
        runInShell: false,
      );
    } catch (e) {
      try {
        if (await contextFile.exists()) await contextFile.delete();
      } catch (_) {}
      throw ScriptRunException('launchFailed', '$e');
    }
  }

  /// 清理上次遗留的终端临时文件（启动时调用）。
  Future<void> cleanupTempFiles() async {
    try {
      final tmp = Directory(paths.tmpDir);
      if (!await tmp.exists()) return;
      final cutoff = DateTime.now().subtract(const Duration(days: 1));
      await for (final e in tmp.list(followLinks: false)) {
        if (e is! File) continue;
        try {
          final stat = await e.stat();
          if (stat.modified.isBefore(cutoff)) await e.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// 把解析好的 Python 转成运行器需要的轻量引用。
ResolvedPythonRef runtimeRefOf(ResolvedPython r) => ResolvedPythonRef(
  runtimeId: r.runtimeId,
  label: r.label,
  executable: r.executable,
  prefixArgs: r.prefixArgs,
  managedVersion: r.managedVersion,
);
