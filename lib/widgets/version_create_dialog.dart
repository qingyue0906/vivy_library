import 'package:flutter/material.dart';

import '../services/translations.dart';

/// “保存为过往版本”对话框：返回名称与备注。
class VersionCreateDialog extends StatefulWidget {
  final String defaultName;

  const VersionCreateDialog({super.key, required this.defaultName});

  @override
  State<VersionCreateDialog> createState() => _VersionCreateDialogState();
}

class _VersionCreateDialogState extends State<VersionCreateDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.defaultName,
  );
  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((name: name, note: _noteCtrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        Strings.t('versionSaveAs'),
        style: const TextStyle(fontSize: 15),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: Strings.t('versionName'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            style: const TextStyle(fontSize: 13),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            decoration: InputDecoration(
              labelText: Strings.t('versionNote'),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            style: const TextStyle(fontSize: 13),
            maxLines: 2,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(Strings.t('cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(Strings.t('versionSaveAs')),
        ),
      ],
    );
  }
}
