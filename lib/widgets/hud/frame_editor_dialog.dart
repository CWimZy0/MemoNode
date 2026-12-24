import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/frame.dart';

Future<void> showFrameEditorDialog({
  required BuildContext context,
  required MindFrame frame,
  required int memberCount,
  required ValueChanged<MindFrame> onSave,
  required VoidCallback onToggleCollapse,
  required void Function({required bool deleteNodes}) onDelete,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _FrameEditorDialog(
      frame: frame,
      memberCount: memberCount,
      onSave: onSave,
      onToggleCollapse: onToggleCollapse,
      onDelete: onDelete,
    ),
  );
}

class _FrameEditorDialog extends StatefulWidget {
  const _FrameEditorDialog({
    required this.frame,
    required this.memberCount,
    required this.onSave,
    required this.onToggleCollapse,
    required this.onDelete,
  });

  final MindFrame frame;
  final int memberCount;
  final ValueChanged<MindFrame> onSave;
  final VoidCallback onToggleCollapse;
  final void Function({required bool deleteNodes}) onDelete;

  @override
  State<_FrameEditorDialog> createState() => _FrameEditorDialogState();
}

class _FrameEditorDialogState extends State<_FrameEditorDialog> {
  late final TextEditingController _titleController;
  late FrameAccent _selectedAccent;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.frame.title);
    _selectedAccent = widget.frame.accent;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Настройки фрейма'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Заголовок фрейма',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Оттенок контейнера',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final accent in FrameAccent.values)
                  ChoiceChip(
                    label: Text(accent.label),
                    selected: _selectedAccent == accent,
                    onSelected: (_) =>
                        setState(() => _selectedAccent = accent),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onToggleCollapse();
              },
              icon: Icon(
                widget.frame.isCollapsed
                    ? Symbols.open_in_full_rounded
                    : Symbols.close_fullscreen_rounded,
                size: 18,
              ),
              label: Text(
                widget.frame.isCollapsed
                    ? 'Развернуть на холсте (${widget.memberCount} нод)'
                    : 'Свернуть в супер-ноду (${widget.memberCount} нод)',
              ),
            ),
            const Divider(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: cs.error),
              onPressed: () {
                Navigator.of(context).pop();
                widget.onDelete(deleteNodes: false);
              },
              icon: const Icon(Symbols.layers_clear_rounded, size: 18),
              label: const Text('Удалить только рамку фрейма'),
            ),
            if (widget.memberCount > 0) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: cs.error),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onDelete(deleteNodes: true);
                },
                icon: const Icon(Symbols.delete_forever_rounded, size: 18),
                label: Text('Удалить фрейм и ноды (${widget.memberCount})'),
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
            final title = _titleController.text.trim().isEmpty
                ? 'Фрейм'
                : _titleController.text.trim();
            widget.onSave(
              widget.frame.copyWith(title: title, accent: _selectedAccent),
            );
            Navigator.of(context).pop();
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
