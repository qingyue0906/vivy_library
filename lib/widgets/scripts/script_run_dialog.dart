import 'package:flutter/material.dart';

import '../../models/script_run.dart';
import '../../services/scripts/script_runner.dart';
import '../../services/translations.dart';
import '../smooth_scroll.dart';

class ScriptRunDialog extends StatelessWidget {
  final ScriptRunJob job;

  const ScriptRunDialog({super.key, required this.job});

  String _duration(Duration d) {
    if (d.inHours > 0) {
      return '${d.inHours}h ${d.inMinutes.remainder(60)}m ${d.inSeconds.remainder(60)}s';
    }
    if (d.inMinutes > 0) {
      return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
    }
    return '${(d.inMilliseconds / 1000).toStringAsFixed(2)}s';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: job,
      builder: (context, _) {
        final running = job.status == ScriptRunStatus.running;
        final statusColor = switch (job.status) {
          ScriptRunStatus.running => cs.primary,
          ScriptRunStatus.success => Colors.green.shade600,
          ScriptRunStatus.failed => Colors.red.shade600,
          ScriptRunStatus.cancelled => Colors.orange.shade700,
        };
        final statusText = switch (job.status) {
          ScriptRunStatus.running => Strings.t('scriptRunInProgress'),
          ScriptRunStatus.success => Strings.t('scriptRunSuccess'),
          ScriptRunStatus.failed => Strings.t('scriptRunFailed'),
          ScriptRunStatus.cancelled => Strings.t('scriptRunCancelled'),
        };
        final hasStdout = job.stdout.isNotEmpty;
        final hasStderr = job.stderr.isNotEmpty;
        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          title: Row(
            children: [
              Icon(Icons.terminal, size: 16, color: statusColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  Strings.tn('scriptRunTitle', {'name': job.scriptName}),
                  style: const TextStyle(fontSize: 14),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                statusText,
                style: TextStyle(fontSize: 11, color: statusColor),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            height: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (running) ...[
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    if (job.exitCode != null)
                      Text(
                        Strings.tn('scriptRunExitCode', {
                          'code': '${job.exitCode}',
                        }),
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    if (job.duration != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        Strings.tn('scriptRunDuration', {
                          'duration': _duration(job.duration!),
                        }),
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (job.errorDetail != null)
                      Flexible(
                        child: Text(
                          job.errorDetail!,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.red.shade600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SmoothScroll(
                    builder: (context, controller, physics) => ListView(
                      controller: controller,
                      physics: physics,
                      children: [
                        if (hasStdout || running)
                          _OutputBlock(
                            title: Strings.t('scriptRunStdout'),
                            text: hasStdout
                                ? job.stdout
                                : Strings.t('scriptRunEmptyOutput'),
                            truncated: job.stdoutTruncated,
                          ),
                        if (hasStderr)
                          _OutputBlock(
                            title: Strings.t('scriptRunStderr'),
                            text: job.stderr,
                            truncated: job.stderrTruncated,
                            error: true,
                          ),
                        if (!hasStdout && !hasStderr && !running)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                Strings.t('scriptRunEmptyOutput'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (running)
              TextButton(
                onPressed: () => job.cancel(),
                child: Text(
                  Strings.t('scriptRunCancel'),
                  style: const TextStyle(fontSize: 12),
                ),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  Strings.t('scriptRunClose'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _OutputBlock extends StatelessWidget {
  final String title;
  final String text;
  final bool truncated;
  final bool error;

  const _OutputBlock({
    required this.title,
    required this.text,
    this.truncated = false,
    this.error = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: error
            ? Colors.red.withValues(alpha: 0.06)
            : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        border: error
            ? Border.all(color: Colors.red.withValues(alpha: 0.25))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            text,
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface,
              fontFamily: 'monospace',
            ),
          ),
          if (truncated) ...[
            const SizedBox(height: 4),
            Text(
              Strings.t('scriptRunTruncated'),
              style: TextStyle(
                fontSize: 10,
                fontStyle: FontStyle.italic,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
