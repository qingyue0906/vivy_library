import 'package:flutter/material.dart';

import '../../models/script_manifest.dart';
import '../../services/translations.dart';
import '../smooth_scroll.dart';

/// 根据 script.json 的 inputs 生成运行前参数表单。
class ScriptInputsDialog extends StatefulWidget {
  final String scriptName;
  final List<ScriptInputDef> inputs;
  final String language;

  const ScriptInputsDialog({
    super.key,
    required this.scriptName,
    required this.inputs,
    required this.language,
  });

  @override
  State<ScriptInputsDialog> createState() => _ScriptInputsDialogState();
}

class _ScriptInputsDialogState extends State<ScriptInputsDialog> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, dynamic> _values = {};
  final Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    for (final input in widget.inputs) {
      switch (input.type) {
        case ScriptInputType.text:
        case ScriptInputType.textarea:
        case ScriptInputType.number:
          final d = input.defaultValue;
          _controllers[input.key] = TextEditingController(
            text: d == null ? '' : '$d',
          );
          break;
        case ScriptInputType.boolean:
          _values[input.key] = input.defaultValue is bool
              ? input.defaultValue as bool
              : false;
          break;
        case ScriptInputType.select:
          final d = input.defaultValue;
          _values[input.key] =
              d is String && input.options.any((o) => o.value == d)
              ? d
              : null;
          break;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final errors = <String, String>{};
    final result = <String, dynamic>{};
    for (final input in widget.inputs) {
      switch (input.type) {
        case ScriptInputType.text:
        case ScriptInputType.textarea:
          final text = _controllers[input.key]!.text;
          if (input.required && text.trim().isEmpty) {
            errors[input.key] = Strings.t('scriptInputRequired');
          } else if (input.maxLength != null && text.length > input.maxLength!) {
            errors[input.key] = Strings.tn('scriptInputMaxLength', {
              'n': '${input.maxLength}',
            });
          }
          result[input.key] = text;
          break;
        case ScriptInputType.number:
          final raw = _controllers[input.key]!.text.trim();
          if (raw.isEmpty) {
            if (input.required) {
              errors[input.key] = Strings.t('scriptInputRequired');
              break;
            }
            // 非必填数字留空时传 null，让脚本自行决定。
            result[input.key] = null;
            break;
          }
          final parsed = num.tryParse(raw);
          if (parsed == null) {
            errors[input.key] = Strings.t('scriptInputNumberInvalid');
            break;
          }
          if ((input.min != null && parsed < input.min!) ||
              (input.max != null && parsed > input.max!)) {
            errors[input.key] = Strings.tn('scriptInputRange', {
              'min': input.min == null ? '-∞' : _numText(input.min!),
              'max': input.max == null ? '+∞' : _numText(input.max!),
            });
            break;
          }
          result[input.key] = parsed;
          break;
        case ScriptInputType.boolean:
          final v = _values[input.key] == true;
          if (input.required && !v) {
            errors[input.key] = Strings.t('scriptInputMustCheck');
            break;
          }
          result[input.key] = v;
          break;
        case ScriptInputType.select:
          final v = _values[input.key] as String?;
          if (input.required && v == null) {
            errors[input.key] = Strings.t('scriptInputRequired');
            break;
          }
          result[input.key] = v;
          break;
      }
    }
    if (errors.isNotEmpty) {
      setState(() {
        _errors
          ..clear()
          ..addAll(errors);
      });
      return;
    }
    Navigator.of(context).pop(result);
  }

  String _numText(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : '$v';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Text(
        Strings.tn('scriptInputsTitle', {'name': widget.scriptName}),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 420,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: SmoothScroll(
            builder: (context, controller, physics) => SingleChildScrollView(
              controller: controller,
              physics: physics,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final input in widget.inputs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _buildInput(context, input),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(
            Strings.t('scriptInputsRun'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildInput(BuildContext context, ScriptInputDef input) {
    final cs = Theme.of(context).colorScheme;
    final label = input.label.resolve(widget.language);
    final error = _errors[input.key];
    final hint = input.placeholder?.resolve(widget.language);
    Widget field;
    switch (input.type) {
      case ScriptInputType.text:
        field = TextField(
          controller: _controllers[input.key],
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_errors.remove(input.key) != null) setState(() {});
          },
        );
        break;
      case ScriptInputType.textarea:
        field = TextField(
          controller: _controllers[input.key],
          minLines: 3,
          maxLines: 7,
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_errors.remove(input.key) != null) setState(() {});
          },
        );
        break;
      case ScriptInputType.number:
        field = TextField(
          controller: _controllers[input.key],
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_errors.remove(input.key) != null) setState(() {});
          },
        );
        break;
      case ScriptInputType.boolean:
        field = Row(
          children: [
            Switch(
              value: _values[input.key] == true,
              onChanged: (v) => setState(() {
                _values[input.key] = v;
                _errors.remove(input.key);
              }),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                input.required
                    ? Strings.t('scriptInputMustCheck')
                    : Strings.t('scriptInputOptional'),
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        );
        break;
      case ScriptInputType.select:
        field = DropdownButtonFormField<String>(
          initialValue: _values[input.key] as String?,
          isExpanded: true,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: [
            for (final o in input.options)
              DropdownMenuItem(
                value: o.value,
                child: Text(
                  o.label.resolve(widget.language),
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() {
            _values[input.key] = v;
            _errors.remove(input.key);
          }),
        );
        break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              input.required ? '$label *' : label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        if (input.description != null) ...[
          const SizedBox(height: 2),
          Text(
            input.description!.resolve(widget.language),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 4),
        field,
        if (error != null) ...[
          const SizedBox(height: 3),
          Text(
            error,
            style: TextStyle(fontSize: 10, color: Colors.red.shade600),
          ),
        ],
      ],
    );
  }
}
