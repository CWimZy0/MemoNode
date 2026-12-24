import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';

class AddLinkResult {
  const AddLinkResult({
    this.attachment,
    this.inlineMarkdown,
  });

  final NodeAttachment? attachment;
  final String? inlineMarkdown;
}

class AddLinkDialog extends StatefulWidget {
  const AddLinkDialog({super.key});

  @override
  State<AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<AddLinkDialog> {
  static const _uuid = Uuid();
  final _urlController = TextEditingController();
  final _labelController = TextEditingController();
  final _wordController = TextEditingController();

  bool _isImage = false;
  bool _embedInWord = false;
  bool _userEditedLabel = false;

  @override
  void initState() {
    super.initState();
    _urlController.addListener(_onUrlChanged);
  }

  void _onUrlChanged() {
    final url = _urlController.text.trim();
    final autoImage = NodeAttachment.looksLikeImage(url);
    if (autoImage != _isImage) {
      setState(() => _isImage = autoImage);
    }
    if (!_userEditedLabel && url.isNotEmpty) {
      _labelController.text = NodeAttachment.defaultLabelForUrl(url);
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _labelController.dispose();
    _wordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Добавить ссылку'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _urlController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'URL (например, https://eblo.id/... или сайт)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Это картинка — показать сразу'),
              subtitle: const Text('Вставит превью изображения прямо в карточку'),
              value: _isImage,
              onChanged: (v) => setState(() => _isImage = v),
            ),
            if (!_isImage) ...[
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Кнопкой'),
                    icon: Icon(Symbols.smart_button_rounded),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Встроить в слово'),
                    icon: Icon(Symbols.link_rounded),
                  ),
                ],
                selected: {_embedInWord},
                onSelectionChanged: (s) =>
                    setState(() => _embedInWord = s.first),
              ),
              const SizedBox(height: 12),
              if (_embedInWord)
                TextField(
                  controller: _wordController,
                  decoration: const InputDecoration(
                    labelText: 'Слово в тексте',
                    hintText: 'Например: документация',
                    border: OutlineInputBorder(),
                  ),
                )
              else
                TextField(
                  controller: _labelController,
                  onChanged: (_) => _userEditedLabel = true,
                  decoration: const InputDecoration(
                    labelText: 'Название кнопки',
                    hintText: 'Например: Открыть GitHub',
                    border: OutlineInputBorder(),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final rawUrl = _urlController.text.trim();
            if (rawUrl.isEmpty) return;
            final url = rawUrl.contains('://') ? rawUrl : 'https://$rawUrl';

            if (!_isImage && _embedInWord) {
              final word = _wordController.text.trim().isEmpty
                  ? NodeAttachment.defaultLabelForUrl(url)
                  : _wordController.text.trim();
              Navigator.of(context).pop(
                AddLinkResult(inlineMarkdown: '[$word]($url)'),
              );
              return;
            }

            final label = _labelController.text.trim().isEmpty
                ? NodeAttachment.defaultLabelForUrl(url)
                : _labelController.text.trim();

            Navigator.of(context).pop(
              AddLinkResult(
                attachment: NodeAttachment(
                  id: _uuid.v4(),
                  type: AttachmentType.link,
                  label: label,
                  target: url,
                  isImage: _isImage,
                  showAsButton: !_isImage,
                ),
              ),
            );
          },
          child: const Text('Добавить'),
        ),
      ],
    );
  }
}

class RenameAttachmentDialog extends StatefulWidget {
  const RenameAttachmentDialog({
    super.key,
    required this.initialLabel,
  });

  final String initialLabel;

  @override
  State<RenameAttachmentDialog> createState() => _RenameAttachmentDialogState();
}

class _RenameAttachmentDialogState extends State<RenameAttachmentDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialLabel);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Название кнопки'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Подпись на кнопке',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final text = _controller.text.trim();
            if (text.isNotEmpty) {
              Navigator.of(context).pop(text);
            }
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
