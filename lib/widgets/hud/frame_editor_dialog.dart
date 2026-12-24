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
}) async {
  final titleController = TextEditingController(text: frame.title);
  var selectedAccent = frame.accent;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Настройки фрейма'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Заголовок фрейма',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Оттенок контейнера',
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final accent in FrameAccent.values)
                      ChoiceChip(
                        label: Text(accent.label),
                        selected: selectedAccent == accent,
                        onSelected: (_) =>
                            setDialogState(() => selectedAccent = accent),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    onToggleCollapse();
                  },
                  icon: Icon(
                    frame.isCollapsed
                        ? Symbols.open_in_full_rounded
                        : Symbols.close_fullscreen_rounded,
                    size: 18,
                  ),
                  label: Text(
                    frame.isCollapsed
                        ? 'Развернуть на холсте ($memberCount нод)'
                        : 'Свернуть в супер-ноду ($memberCount нод)',
                  ),
                ),
                const Divider(height: 24),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: cs.error),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    onDelete(deleteNodes: false);
                  },
                  icon: const Icon(Symbols.layers_clear_rounded, size: 18),
                  label: const Text('Удалить только рамку фрейма'),
                ),
                if (memberCount > 0) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onDelete(deleteNodes: true);
                    },
                    icon: const Icon(Symbols.delete_forever_rounded, size: 18),
                    label: Text('Удалить фрейм и ноды ($memberCount)'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final title = titleController.text.trim().isEmpty
                    ? 'Фрейм'
                    : titleController.text.trim();
                onSave(frame.copyWith(title: title, accent: selectedAccent));
                Navigator.of(ctx).pop();
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      );
    },
  );
  titleController.dispose();
}
