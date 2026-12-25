import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/board.dart';
import '../../providers/graph_provider.dart';
import '../../providers/storage_provider.dart';
import '../../services/storage/board_export_service.dart';
import 'sync_settings_dialog.dart';

class BoardsDrawer extends ConsumerWidget {
  const BoardsDrawer({
    super.key,
    this.onExportPng,
  });

  final VoidCallback? onExportPng;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(graphProvider);
    final notifier = ref.read(graphProvider.notifier);
    final boards = workspace.visibleBoards;

    return NavigationDrawer(
      selectedIndex: boards.indexWhere(
        (b) => b.id == workspace.activeBoardId,
      ),
      onDestinationSelected: (index) {
        if (index >= 0 && index < boards.length) {
          notifier.switchBoard(boards[index].id);
          Navigator.of(context).pop();
        }
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
          child: Row(
            children: [
              Image.asset(
                'assets/app_icon.png',
                width: 28,
                height: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Доски размышлений',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              IconButton(
                tooltip: 'Новая доска',
                onPressed: () => _showCreateDialog(context, notifier),
                icon: const Icon(Symbols.add_rounded),
              ),
            ],
          ),
        ),
        const Divider(),
        for (final board in boards)
          NavigationDrawerDestination(
            icon: const Icon(Symbols.dashboard_rounded),
            selectedIcon: const Icon(Symbols.dashboard_rounded, fill: 1),
            label: SizedBox(
              width: 185,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      board.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Переименовать',
                    onPressed: () =>
                        _showRenameDialog(context, notifier, board),
                    icon: const Icon(Symbols.edit_rounded),
                  ),
                  if (boards.length > 1)
                    IconButton(
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Удалить доску',
                      onPressed: () => notifier.deleteBoard(board.id),
                      icon: const Icon(Symbols.delete_outline_rounded),
                    ),
                ],
              ),
            ),
          ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  showSyncSettings(context);
                },
                icon: const Icon(Symbols.devices_rounded),
                label: const Text('Связь, MCP и бэкапы'),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    final ok = await ref
                        .read(jsonIoProvider)
                        .exportBoard(workspace.activeBoard);
                    if (ok) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Доска экспортирована в архив .mnode'),
                        ),
                      );
                    }
                  } catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Ошибка экспорта: $e')),
                    );
                  }
                },
                icon: const Icon(Symbols.upload_file_rounded),
                label: const Text('Экспорт архива (.mnode)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final nav = Navigator.of(context);
                  try {
                    final imported =
                        await ref.read(jsonIoProvider).importBoard();
                    if (imported != null) {
                      await notifier.importBoard(imported);
                      nav.pop();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Импортирована доска «${imported.title}»'),
                        ),
                      );
                    }
                  } catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Ошибка импорта: $e')),
                    );
                  }
                },
                icon: const Icon(Symbols.download_rounded),
                label: const Text('Импорт (.mnode / .json)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    final ok = await BoardExportService.exportMarkdown(
                      workspace.activeBoard,
                    );
                    if (ok) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Доска экспортирована в Markdown (.md)'),
                        ),
                      );
                    }
                  } catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Ошибка экспорта: $e')),
                    );
                  }
                },
                icon: const Icon(Symbols.markdown_rounded),
                label: const Text('Экспорт в Markdown (.md)'),
              ),
              if (onExportPng != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onExportPng!();
                  },
                  icon: const Icon(Symbols.image_rounded),
                  label: const Text('Экспорт холста в PNG'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    GraphNotifier notifier,
  ) async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая доска'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Название доски',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              notifier.createBoard(controller.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    GraphNotifier notifier,
    MindBoard board,
  ) async {
    final controller = TextEditingController(text: board.title);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать доску'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Название',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              notifier.renameBoard(board.id, controller.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
  }
}
