import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../models/script_run.dart';
import '../../models/script_runtime.dart';
import '../../providers/library_state.dart';
import '../../services/scripts/python_runtime_service.dart';
import '../../services/scripts/script_context_builder.dart';
import '../../services/scripts/script_runner.dart';
import '../../services/scripts/script_service.dart';
import '../../services/translations.dart';
import 'script_error_text.dart';
import 'script_inputs_dialog.dart';
import 'script_run_dialog.dart';

Future<void> showScriptErrorDialog(
  BuildContext context,
  String title,
  String message,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 420,
        child: SelectableText(message, style: const TextStyle(fontSize: 12)),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(
            Strings.t('scriptRunClose'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

/// 统一负责：参数表单 → 解析 Python → 生成上下文 → 运行 → 展示结果。
class ScriptLauncher {
  final ScriptService service;
  final LibraryState state;
  final Uuid _uuid = const Uuid();
  static String? _cachedAppVersion;

  ScriptLauncher({required this.service, required this.state});

  Future<String> _appVersion() async {
    if (_cachedAppVersion != null) return _cachedAppVersion!;
    try {
      final info = await PackageInfo.fromPlatform();
      _cachedAppVersion = info.version;
    } catch (_) {
      _cachedAppVersion = '0.1.4';
    }
    return _cachedAppVersion!;
  }

  Future<void> launch(
    BuildContext context,
    InstalledScript script, {
    required ScriptMenuLocation location,
    required ScriptTargetData target,
    ScriptAction? action,
  }) async {
    if (state.isSnapshotMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('scriptSnapshotDisabled')),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    if (service.runner.isScriptBusy(script.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings.t('scriptBusy')),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    // 先解析运行时，避免用户填完表单才发现 Python 不可用。
    final runtimes = service.runtimes;
    late final ResolvedPython resolved;
    try {
      resolved = await runtimes.resolve();
    } on PythonRuntimeException catch (e) {
      if (context.mounted) {
        await showScriptErrorDialog(
          context,
          Strings.t('scriptRuntimeMissingTitle'),
          pythonRuntimeErrorText(e),
        );
      }
      return;
    }
    if (!context.mounted) return;

    final manifest = script.manifest;
    final resolvedAction = action ?? manifest.effectiveActions.first;
    final actionLabel = resolvedAction.label.resolve(Strings.languageTag);
    var params = <String, dynamic>{};
    if (resolvedAction.inputs.isNotEmpty) {
      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ScriptInputsDialog(
          scriptName: actionLabel,
          inputs: resolvedAction.inputs,
          language: Strings.languageTag,
        ),
      );
      if (result == null || !context.mounted) return;
      params = result;
    }

    final installedManifest = manifest.packageDir == script.packageDir
        ? manifest
        : manifest.withPackageDir(script.packageDir);
    final dataDir = service.dependencies.dataDir(script.id);
    final depsDir = service.dependencies.overlayDir(script.id, resolved.abiTag);
    final contextMap = ScriptContextBuilder.build(
      state: state,
      manifest: installedManifest,
      location: location,
      target: target,
      params: params,
      dataDir: dataDir,
      language: Strings.languageTag,
      appVersion: await _appVersion(),
      invocationId: _uuid.v4(),
      actionId: resolvedAction.id,
    );
    final contextJson = jsonEncode(contextMap);
    final runMode = switch (resolvedAction.executionMode) {
      ScriptExecMode.result => ScriptRunMode.result,
      ScriptExecMode.terminal => ScriptRunMode.terminal,
      ScriptExecMode.silent => ScriptRunMode.silent,
    };
    final request = ScriptExecutionRequest(
      scriptId: script.id,
      scriptName: actionLabel,
      scriptVersion: script.version,
      runtime: runtimeRefOf(resolved),
      packageDir: script.packageDir,
      entryPath: p.join(script.packageDir, manifest.entry),
      dataDir: dataDir,
      depsDir: depsDir,
      contextJson: contextJson,
      mode: runMode,
    );

    if (!context.mounted) return;
    if (runMode == ScriptRunMode.terminal) {
      try {
        await service.runner.launchTerminal(request);
      } catch (e) {
        if (context.mounted) {
          await showScriptErrorDialog(
            context,
            Strings.t('scriptLaunchFailedTitle'),
            scriptRunErrorText(e),
          );
        }
      }
      return;
    }

    ScriptRunJob job;
    try {
      job = await service.runner.start(request);
    } catch (e) {
      if (context.mounted) {
        await showScriptErrorDialog(
          context,
          Strings.t('scriptLaunchFailedTitle'),
          scriptRunErrorText(e),
        );
      }
      return;
    }

    if (runMode == ScriptRunMode.result) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ScriptRunDialog(job: job),
      );
      return;
    }

    // 静默模式：成功不打扰，失败提示并提供详情。
    unawaited(() async {
      await job.done;
      if (job.status == ScriptRunStatus.success) return;
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            job.status == ScriptRunStatus.cancelled
                ? Strings.t('scriptRunCancelled')
                : Strings.t('scriptRunFailedToast'),
          ),
          backgroundColor: job.status == ScriptRunStatus.failed
              ? Colors.red.shade700
              : null,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: Strings.t('scriptRunViewDetails'),
            onPressed: () {
              if (!context.mounted) return;
              showDialog<void>(
                context: context,
                builder: (_) => ScriptRunDialog(job: job),
              );
            },
          ),
        ),
      );
    }());
  }
}
