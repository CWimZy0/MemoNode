import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../../models/node.dart';
import '../../services/storage/asset_storage_service.dart';
import 'attachment_dialog.dart';

class NodeEditorSheet extends StatefulWidget {
  const NodeEditorSheet({
    super.key,
    required this.node,
    required this.assetStorage,
    required this.onSave,
  });

  final MindNode node;
  final AssetStorageService assetStorage;
  final ValueChanged<MindNode> onSave;

  @override
  State<NodeEditorSheet> createState() => _NodeEditorSheetState();
}

class _NodeEditorSheetState extends State<NodeEditorSheet> {
  static const _uuid = Uuid();
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late NodeStatus _status;
  late List<NodeAttachment> _attachments;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.title);
    _contentController = TextEditingController(text: widget.node.content);
    _status = widget.node.status;
    _attachments = [...widget.node.attachments];
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Прикрепить файл');
    if (files.isEmpty || files.first.path == null) return;
    final imported =
        await widget.assetStorage.importLocalFile(files.first.path!);
    final isImg = NodeAttachment.looksLikeImage(imported.originalName);
    setState(() {
      _attachments.add(
        NodeAttachment(
          id: _uuid.v4(),
          type: AttachmentType.file,
          label: imported.originalName,
          target: imported.assetName,
          isImage: isImg,
          showAsButton: !isImg,
        ),
      );
    });
  }

  Future<void> _addLink() async {
    final result = await showDialog<AddLinkResult>(
      context: context,
      builder: (_) => const AddLinkDialog(),
    );
    if (result == null) return;
    setState(() {
      if (result.attachment != null) {
        _attachments.add(result.attachment!);
      }
      if (result.inlineMarkdown != null) {
        _insertAtCursorOrEnd(result.inlineMarkdown!);
      }
    });
  }

  void _insertAtCursorOrEnd(String snippet) {
    final sel = _contentController.selection;
    final text = _contentController.text;
    if (sel.isValid && sel.start >= 0 && sel.end <= text.length) {
      final replaced = text.replaceRange(sel.start, sel.end, snippet);
      _contentController.value = TextEditingValue(
        text: replaced,
        selection: TextSelection.collapsed(offset: sel.start + snippet.length),
      );
    } else {
      final sep =
          text.isEmpty || text.endsWith('\n') || text.endsWith(' ') ? '' : ' ';
      _contentController.text = '$text$sep$snippet';
    }
  }

  /// Оборачивает выделенный текст в `[слово](url)` или `[слово](file:<id>)`.
  Future<void> _wrapSelectionInLink() async {
    final sel = _contentController.selection;
    final text = _contentController.text;
    final hasSelection =
        sel.isValid && !sel.isCollapsed && sel.start >= 0 && sel.end <= text.length;
    final selectedWord =
        hasSelection ? text.substring(sel.start, sel.end).trim() : '';

    final urlController = TextEditingController();
    final wordController = TextEditingController(text: selectedWord);
    String? pickedFileAttachmentId;

    final fileAttachments =
        _attachments.where((a) => a.type == AttachmentType.file).toList();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Встроить ссылку в слово'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: wordController,
                  decoration: const InputDecoration(
                    labelText: 'Слово в тексте',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlController,
                  enabled: pickedFileAttachmentId == null,
                  decoration: const InputDecoration(
                    labelText: 'URL сайта',
                    hintText: 'https://...',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (fileAttachments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Или привязать к файлу ноды:',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final att in fileAttachments)
                        ChoiceChip(
                          label: Text(att.label),
                          selected: pickedFileAttachmentId == att.id,
                          onSelected: (v) => setDialogState(() {
                            pickedFileAttachmentId = v ? att.id : null;
                          }),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Встроить'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      final word = wordController.text.trim();
      if (pickedFileAttachmentId != null) {
        final att = fileAttachments
            .where((a) => a.id == pickedFileAttachmentId)
            .firstOrNull;
        if (att != null) {
          final label = word.isEmpty ? att.label : word;
          setState(() {
            _insertAtCursorOrEnd('[$label](file:${att.id})');
            final idx = _attachments.indexWhere((a) => a.id == att.id);
            if (idx != -1) {
              _attachments[idx] = _attachments[idx].copyWith(showAsButton: false);
            }
          });
        }
      } else {
        final rawUrl = urlController.text.trim();
        if (rawUrl.isNotEmpty) {
          final url = rawUrl.contains('://') ? rawUrl : 'https://$rawUrl';
          final label =
              word.isEmpty ? NodeAttachment.defaultLabelForUrl(url) : word;
          setState(() {
            _insertAtCursorOrEnd('[$label]($url)');
          });
        }
      }
    }

    urlController.dispose();
    wordController.dispose();
  }

  Future<void> _renameAttachment(int index) async {
    final att = _attachments[index];
    final newLabel = await showDialog<String>(
      context: context,
      builder: (_) => RenameAttachmentDialog(initialLabel: att.label),
    );
    if (newLabel != null) {
      setState(() {
        _attachments[index] = att.copyWith(label: newLabel);
      });
    }
  }

  void _cycleStatus() {
    const values = NodeStatus.values;
    setState(() {
      _status = values[(_status.index + 1) % values.length];
    });
  }

  void _saveAndClose() {
    widget.onSave(
      widget.node.copyWith(
        title: _titleController.text.trim().isEmpty
            ? 'Без названия'
            : _titleController.text.trim(),
        content: _contentController.text,
        status: _status,
        attachments: _attachments,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom + mq.padding.bottom;
    final cs = Theme.of(context).colorScheme;
    final isShort = mq.size.height < 520;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.92),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Редактирование заметки',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _saveAndClose,
                        icon: const Icon(Symbols.check_rounded, size: 18),
                        label: const Text('Сохранить'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final s in NodeStatus.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Text(s.label),
                              selected: _status == s,
                              onSelected: (_) => setState(() => _status = s),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _titleController,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: 'Заголовок',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _contentController,
                    maxLines: isShort ? 3 : 6,
                    minLines: isShort ? 2 : 3,
                    decoration: const InputDecoration(
                      labelText: 'Текст заметки (#тег, - [ ], [слово](url))',
                      isDense: true,
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (_attachments.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (var i = 0; i < _attachments.length; i++)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _attachments[i].isImage
                              ? Symbols.image_rounded
                              : (_attachments[i].type == AttachmentType.file
                                  ? Symbols.draft_rounded
                                  : Symbols.open_in_new_rounded),
                        ),
                        title: Text(
                          _attachments[i].label,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_attachments[i].isImage)
                              IconButton(
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                tooltip: 'Переименовать кнопку',
                                iconSize: 18,
                                onPressed: () => _renameAttachment(i),
                                icon: const Icon(Symbols.edit_rounded),
                              ),
                            IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              tooltip: 'Удалить',
                              iconSize: 18,
                              onPressed: () =>
                                  setState(() => _attachments.removeAt(i)),
                              icon: const Icon(Symbols.close_rounded),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          // Компактная строка действий прямо над клавиатурой
          Container(
            padding: EdgeInsets.fromLTRB(12, 6, 12, 8 + bottomInset),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    avatar: const Icon(Symbols.label_rounded, size: 16),
                    label: Text(_status.label),
                    onPressed: _cycleStatus,
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Symbols.attach_file_rounded, size: 16),
                    label: const Text('Файл'),
                    onPressed: _pickFile,
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Symbols.add_link_rounded, size: 16),
                    label: const Text('URL'),
                    onPressed: _addLink,
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Symbols.link_rounded, size: 16),
                    label: const Text('В слово'),
                    onPressed: _wrapSelectionInLink,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
