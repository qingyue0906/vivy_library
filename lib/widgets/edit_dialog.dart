import 'package:flutter/material.dart';
import '../models/item_info.dart';
import '../models/library_item.dart';
import '../models/category_node.dart';
import '../providers/library_state.dart';
import '../services/translations.dart';
import 'item_chip_editor.dart';
import 'reference_editor.dart';
import 'smooth_scroll.dart';

part 'edit_dialog_fields.dart';

const _kDesc = 'kDesc';
const _kCreator = 'kCreator';
const _kRating = 'kRating';
const _kType = 'kType';
const _kContentRating = 'kContentRating';
const _kDefine = 'kDefine';
const _kPreview = 'kPreview';
const _kStar = 'kStar';

class EditDialog extends StatefulWidget {
  final List<LibraryItem> targets;
  final bool isBatch;
  final LibraryState state;
  final List<CategoryNode> folderTargets;

  const EditDialog({
    super.key,
    required this.targets,
    required this.isBatch,
    required this.state,
    this.folderTargets = const [],
  });

  @override
  State<EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _creatorCtrl;
  late TextEditingController _typeCtrl;
  late TextEditingController _contentRatingCtrl;
  late TextEditingController _previewCtrl;
  List<String> _classes = [];
  List<String> _tags = [];
  int _rating = 5;
  String _define = 'item';
  bool _star = false;
  List<String> _references = [];

  bool _showClassInput = false;
  bool _showTagInput = false;
  late TextEditingController _classInputCtrl;
  late TextEditingController _tagInputCtrl;

  bool _isSaving = false;

  bool _cbDesc = false;
  bool _cbCreator = false;
  bool _cbType = false;
  bool _cbContentRating = false;
  bool _cbRating = false;
  bool _cbClass = false;
  bool _cbTags = false;
  bool _cbDefine = false;
  bool _cbPreview = false;
  bool _cbStar = false;
  bool _cbReferences = false;

  String _classMode = 'overwrite';
  String _tagsMode = 'append';
  String _referenceMode = 'overwrite';

  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    _classInputCtrl = TextEditingController();
    _tagInputCtrl = TextEditingController();
    if (widget.folderTargets.isNotEmpty && !widget.isBatch) {
      final info =
          widget.folderTargets.first.info ??
          ItemInfo.defaults(widget.folderTargets.first.name);
      _titleCtrl = TextEditingController(text: info.title);
      _descCtrl = TextEditingController(text: info.description);
      _creatorCtrl = TextEditingController(text: info.creator ?? '');
      _typeCtrl = TextEditingController(text: info.type);
      _contentRatingCtrl = TextEditingController(text: info.contentRating);
      _rating = info.rating;
      _define = info.define;
      _previewCtrl = TextEditingController(text: info.preview ?? '');
      _star = info.star;
      _references = List.of(info.references);
      _classes = List.of(info.classes);
      _tags = List.of(info.tags);
    } else if (widget.folderTargets.isNotEmpty && widget.isBatch) {
      _titleCtrl = TextEditingController();
      _descCtrl = TextEditingController();
      _creatorCtrl = TextEditingController();
      _typeCtrl = TextEditingController();
      _contentRatingCtrl = TextEditingController();
      _previewCtrl = TextEditingController();
    } else if (!widget.isBatch) {
      final info = widget.state.effectiveInfo(widget.targets.first);
      _titleCtrl = TextEditingController(text: info.title);
      _descCtrl = TextEditingController(text: info.description);
      _creatorCtrl = TextEditingController(text: info.creator ?? '');
      _typeCtrl = TextEditingController(text: info.type);
      _contentRatingCtrl = TextEditingController(text: info.contentRating);
      _rating = info.rating;
      _define = info.define;
      _previewCtrl = TextEditingController(text: info.preview ?? '');
      _star = info.star;
      _references = List.of(info.references);
      _classes = List.of(info.classes);
      _tags = List.of(info.tags);
    } else {
      // 批量编辑：默认值使用第一个目标的当前有效 info（含父文件夹继承），
      // 与单编辑保持一致；未勾选的字段不会被写入。
      final defaults = widget.state.effectiveInfo(widget.targets.first);
      _titleCtrl = TextEditingController();
      _descCtrl = TextEditingController();
      _creatorCtrl = TextEditingController();
      _typeCtrl = TextEditingController(text: defaults.type);
      _contentRatingCtrl = TextEditingController(text: defaults.contentRating);
      _rating = defaults.rating;
      _classes = List.of(defaults.classes);
      _tags = List.of(defaults.tags);
      _previewCtrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _creatorCtrl.dispose();
    _typeCtrl.dispose();
    _contentRatingCtrl.dispose();
    _previewCtrl.dispose();
    _classInputCtrl.dispose();
    _tagInputCtrl.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Text(
        widget.folderTargets.isNotEmpty
            ? widget.isBatch
                  ? Strings.tn('batchEditFolder', {
                      'n': '${widget.folderTargets.length}',
                    })
                  : Strings.tn('editFolder', {
                      'name': widget.folderTargets.first.name,
                    })
            : widget.isBatch
            ? Strings.tn('batchEdit', {'n': '${widget.targets.length}'})
            : Strings.tn('editItem', {'name': widget.targets.first.info.title}),
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 420,
        child: SmoothScroll(
          builder: (context, controller, physics) => SingleChildScrollView(
            controller: controller,
            physics: physics,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.isBatch) ...[
                  _buildField(Strings.t('title'), _titleCtrl),
                  const SizedBox(height: 8),
                  _buildField(Strings.t('description'), _descCtrl, maxLines: 4),
                  const SizedBox(height: 8),
                  _buildAutoField(
                    label: Strings.t('creator'),
                    controller: _creatorCtrl,
                    options: widget.state.uniqueCreators,
                  ),
                  const SizedBox(height: 8),
                ],
                if (widget.isBatch) ...[
                  _buildCheckableField(
                    Strings.t('description'),
                    _cbDesc,
                    _buildField('', _descCtrl, maxLines: 4),
                    id: _kDesc,
                  ),
                  const SizedBox(height: 6),
                  _buildCheckableField(
                    Strings.t('creator'),
                    _cbCreator,
                    _buildAutoField(
                      label: '',
                      controller: _creatorCtrl,
                      options: widget.state.uniqueCreators,
                    ),
                    id: _kCreator,
                  ),
                  const SizedBox(height: 6),
                ],
                _buildRowFields(
                  _buildAutoField(
                    label: Strings.t('type'),
                    controller: _typeCtrl,
                    options: widget.state.uniqueTypes,
                    isBatch: widget.isBatch,
                    checked: _cbType,
                    onCheckedChanged: (v) => _cbType = v,
                    id: _kType,
                  ),
                  _buildAutoField(
                    label: Strings.t('contentRating'),
                    controller: _contentRatingCtrl,
                    options: widget.state.uniqueContentRatings,
                    isBatch: widget.isBatch,
                    checked: _cbContentRating,
                    onCheckedChanged: (v) => _cbContentRating = v,
                    id: _kContentRating,
                  ),
                ),
                const SizedBox(height: 8),
                if (!widget.isBatch) _buildRatingSlider(),
                if (widget.isBatch)
                  _buildCheckableField(
                    Strings.t('rating'),
                    _cbRating,
                    _buildRatingSlider(),
                    id: _kRating,
                  ),
                const SizedBox(height: 8),
                _buildChipSection(
                  isClass: true,
                  label: Strings.t('classLabel'),
                  values: _classes,
                  showInput: _showClassInput,
                  suggestions: widget.state.uniqueClasses,
                  inputCtrl: _classInputCtrl,
                  onChanged: (v) => setState(() => _classes = v),
                  onShowInputChanged: (v) =>
                      setState(() => _showClassInput = v),
                  isBatch: widget.isBatch,
                  checked: _cbClass,
                  onCheckedChanged: (v) => _cbClass = v,
                  mode: _classMode,
                  onModeChanged: (v) => _classMode = v,
                ),
                const SizedBox(height: 8),
                _buildChipSection(
                  isClass: false,
                  label: Strings.t('tags'),
                  values: _tags,
                  showInput: _showTagInput,
                  suggestions: widget.state.uniqueTags,
                  inputCtrl: _tagInputCtrl,
                  onChanged: (v) => setState(() => _tags = v),
                  onShowInputChanged: (v) => setState(() => _showTagInput = v),
                  isBatch: widget.isBatch,
                  checked: _cbTags,
                  onCheckedChanged: (v) => _cbTags = v,
                  mode: _tagsMode,
                  onModeChanged: (v) => _tagsMode = v,
                ),
                const SizedBox(height: 8),
                _buildStarField(widget.isBatch),
                const SizedBox(height: 8),
                _buildAdvancedToggle(),
                if (_showAdvanced) ...[
                  const SizedBox(height: 8),
                  _buildDefineField(widget.isBatch),
                  const SizedBox(height: 8),
                  _buildPreviewField(widget.isBatch),
                  const SizedBox(height: 8),
                  _buildReferenceSection(),
                ],
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(
            Strings.t('cancel'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(Strings.t('save'), style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      bool needRescan = false;
      if (widget.isBatch) {
        // 与单编辑一致：类型/分级留空表示不修改，而不是写入空字符串。
        final typeText = _typeCtrl.text.trim();
        final contentRatingText = _contentRatingCtrl.text.trim();
        if (widget.folderTargets.isNotEmpty) {
          needRescan = await widget.state.batchEditFolders(
            folderPaths: widget.folderTargets.map((e) => e.path).toList(),
            description: _cbDesc ? _descCtrl.text.trim() : null,
            creator: _cbCreator ? _creatorCtrl.text.trim() : null,
            type: _cbType && typeText.isNotEmpty ? typeText : null,
            contentRating: _cbContentRating && contentRatingText.isNotEmpty
                ? contentRatingText
                : null,
            rating: _cbRating ? _rating : null,
            tags: _cbTags ? _tags : null,
            classes: _cbClass ? _classes : null,
            classMode: _classMode,
            tagsMode: _tagsMode,
            define: _cbDefine ? _define : null,
            preview: _cbPreview ? _previewCtrl.text.trim() : null,
            star: _cbStar ? _star : null,
            references: _cbReferences ? _references : null,
            referenceMode: _referenceMode,
          );
        } else {
          needRescan = await widget.state.batchEditItems(
            itemPaths: widget.targets.map((e) => e.path).toList(),
            description: _cbDesc ? _descCtrl.text.trim() : null,
            creator: _cbCreator ? _creatorCtrl.text.trim() : null,
            type: _cbType && typeText.isNotEmpty ? typeText : null,
            contentRating: _cbContentRating && contentRatingText.isNotEmpty
                ? contentRatingText
                : null,
            rating: _cbRating ? _rating : null,
            tags: _cbTags ? _tags : null,
            classes: _cbClass ? _classes : null,
            classMode: _classMode,
            tagsMode: _tagsMode,
            define: _cbDefine ? _define : null,
            preview: _cbPreview ? _previewCtrl.text.trim() : null,
            star: _cbStar ? _star : null,
            references: _cbReferences ? _references : null,
            referenceMode: _referenceMode,
          );
        }
      } else {
        final isFolder = widget.folderTargets.isNotEmpty;
        final targetPath = isFolder
            ? widget.folderTargets.first.path
            : widget.targets.first.path;
        final oldInfo = isFolder
            ? widget.folderTargets.first.info ??
                  ItemInfo.defaults(widget.folderTargets.first.name)
            : widget.targets.first.info;
        final newInfo = ItemInfo(
          uuid: oldInfo.uuid,
          define: _define,
          title: _titleCtrl.text.trim(),
          description: _descCtrl.text.trim(),
          creator: _creatorCtrl.text.trim().isEmpty
              ? null
              : _creatorCtrl.text.trim(),
          type: _typeCtrl.text.trim().isEmpty
              ? oldInfo.type
              : _typeCtrl.text.trim(),
          contentRating: _contentRatingCtrl.text.trim().isEmpty
              ? oldInfo.contentRating
              : _contentRatingCtrl.text.trim(),
          rating: _rating,
          tags: _tags,
          classes: _classes,
          preview: _previewCtrl.text.trim().isEmpty
              ? null
              : _previewCtrl.text.trim(),
          references: _references,
          star: _star,
        );
        if (isFolder) {
          needRescan = await widget.state.saveFolderInfo(targetPath, newInfo);
        } else {
          needRescan = await widget.state.saveItemInfo(targetPath, newInfo);
        }
      }
      if (mounted) Navigator.pop(context);
      if (needRescan && mounted) {
        await widget.state.rescan();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Strings.tn('saveFailed', {'error': '$e'})),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}
