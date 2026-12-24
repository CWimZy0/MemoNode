import 'dart:io';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/edge.dart';

Future<void> showEdgeEditor({
  required BuildContext context,
  required MindEdge edge,
  required ValueChanged<MindEdge> onSave,
  required VoidCallback onDelete,
}) {
  final isCompact = Platform.isAndroid || MediaQuery.sizeOf(context).width < 600;
  if (isCompact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _EdgeEditorSheet(
        edge: edge,
        onSave: onSave,
        onDelete: onDelete,
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => EdgeEditorDialog(
      edge: edge,
      onSave: onSave,
      onDelete: onDelete,
    ),
  );
}

class EdgeEditorDialog extends StatefulWidget {
  const EdgeEditorDialog({
    super.key,
    required this.edge,
    required this.onSave,
    required this.onDelete,
  });

  final MindEdge edge;
  final ValueChanged<MindEdge> onSave;
  final VoidCallback onDelete;

  @override
  State<EdgeEditorDialog> createState() => _EdgeEditorDialogState();
}

class _EdgeEditorDialogState extends State<EdgeEditorDialog> {
  late final TextEditingController _labelController;
  late EdgeMeaning _meaning;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.edge.label);
    _meaning = widget.edge.meaning;
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Редактировать связь'),
      content: SizedBox(
        width: 380,
        child: _EdgeEditorBody(
          labelController: _labelController,
          meaning: _meaning,
          onMeaningChanged: (m) {
            setState(() {
              _meaning = m;
              if (_labelController.text.trim().isEmpty &&
                  m != EdgeMeaning.custom) {
                _labelController.text = m.defaultLabel;
              }
            });
          },
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            widget.onDelete();
            Navigator.of(context).pop();
          },
          icon: Icon(Symbols.delete_rounded, color: cs.error),
          label: Text('Удалить', style: TextStyle(color: cs.error)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            widget.onSave(
              widget.edge.copyWith(
                label: _labelController.text.trim(),
                meaning: _meaning,
              ),
            );
            Navigator.of(context).pop();
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

class _EdgeEditorSheet extends StatefulWidget {
  const _EdgeEditorSheet({
    required this.edge,
    required this.onSave,
    required this.onDelete,
  });

  final MindEdge edge;
  final ValueChanged<MindEdge> onSave;
  final VoidCallback onDelete;

  @override
  State<_EdgeEditorSheet> createState() => _EdgeEditorSheetState();
}

class _EdgeEditorSheetState extends State<_EdgeEditorSheet> {
  late final TextEditingController _labelController;
  late EdgeMeaning _meaning;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.edge.label);
    _meaning = widget.edge.meaning;
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final bottom = mq.viewInsets.bottom + mq.padding.bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Редактировать связь',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 12),
          _EdgeEditorBody(
            labelController: _labelController,
            meaning: _meaning,
            onMeaningChanged: (m) {
              setState(() {
                _meaning = m;
                if (_labelController.text.trim().isEmpty &&
                    m != EdgeMeaning.custom) {
                  _labelController.text = m.defaultLabel;
                }
              });
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  widget.onDelete();
                  Navigator.of(context).pop();
                },
                icon: Icon(Symbols.delete_rounded, color: cs.error),
                label: Text('Удалить', style: TextStyle(color: cs.error)),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () {
                  widget.onSave(
                    widget.edge.copyWith(
                      label: _labelController.text.trim(),
                      meaning: _meaning,
                    ),
                  );
                  Navigator.of(context).pop();
                },
                child: const Text('Сохранить'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EdgeEditorBody extends StatelessWidget {
  const _EdgeEditorBody({
    required this.labelController,
    required this.meaning,
    required this.onMeaningChanged,
  });

  final TextEditingController labelController;
  final EdgeMeaning meaning;
  final ValueChanged<EdgeMeaning> onMeaningChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Смысл связи',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in EdgeMeaning.values)
              FilterChip(
                label: Text(m.defaultLabel),
                selected: meaning == m,
                onSelected: (_) => onMeaningChanged(m),
              ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: labelController,
          decoration: const InputDecoration(
            labelText: 'Подпись на линии',
            hintText: 'Например: следовательно, но, пример',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
