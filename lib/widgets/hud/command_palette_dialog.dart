import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/app_settings.dart';
import '../../models/board.dart';
import '../../providers/graph_provider.dart';
import '../../providers/settings_provider.dart';

class CommandPaletteCallbacks {
  const CommandPaletteCallbacks({
    required this.onAddNode,
    required this.onImportImageNode,
    required this.onAddPortalNode,
    required this.onAddFrame,
    required this.onFitToScreen,
    required this.onAutoLayout,
    required this.onExportMarkdown,
    required this.onExportPng,
    required this.onReplayOnboarding,
    required this.onJumpToNode,
  });

  final VoidCallback onAddNode;
  final VoidCallback onImportImageNode;
  final VoidCallback onAddPortalNode;
  final VoidCallback onAddFrame;
  final VoidCallback onFitToScreen;
  final VoidCallback onAutoLayout;
  final VoidCallback onExportMarkdown;
  final VoidCallback onExportPng;
  final VoidCallback onReplayOnboarding;
  final void Function(String boardId, String nodeId) onJumpToNode;
}

Future<void> showCommandPalette(
  BuildContext context, {
  required CommandPaletteCallbacks callbacks,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _CommandPaletteDialog(callbacks: callbacks),
  );
}

class _PaletteEntry {
  const _PaletteEntry({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.category,
    required this.onExecute,
    this.shortcut,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String category;
  final VoidCallback onExecute;
  final String? shortcut;
}

class _CommandPaletteDialog extends ConsumerStatefulWidget {
  const _CommandPaletteDialog({required this.callbacks});

  final CommandPaletteCallbacks callbacks;

  @override
  ConsumerState<_CommandPaletteDialog> createState() =>
      _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends ConsumerState<_CommandPaletteDialog> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  List<_PaletteEntry> _buildEntries(
    GraphWorkspaceState workspace,
    GraphNotifier graphNotifier,
    SettingsNotifier settingsNotifier,
  ) {
    final q = _queryController.text.trim().toLowerCase();
    final cb = widget.callbacks;
    final results = <_PaletteEntry>[];

    // 1. Быстрые действия
    final actions = <_PaletteEntry>[
      _PaletteEntry(
        title: 'Создать ноду',
        subtitle: 'Добавить текстовую карточку в центр экрана',
        icon: Symbols.add_rounded,
        category: 'Действие',
        onExecute: cb.onAddNode,
      ),
      _PaletteEntry(
        title: 'Импортировать картинку на холст',
        subtitle: 'Вставить изображение целиком в рамке MD3',
        icon: Symbols.add_photo_alternate_rounded,
        category: 'Действие',
        shortcut: 'Ctrl+V',
        onExecute: cb.onImportImageNode,
      ),
      _PaletteEntry(
        title: 'Создать портал на другую доску',
        subtitle: 'Карточка-ссылка для перехода между досками',
        icon: Symbols.dashboard_rounded,
        category: 'Действие',
        onExecute: cb.onAddPortalNode,
      ),
      _PaletteEntry(
        title: 'Создать фрейм',
        subtitle: 'Обернуть выделенные ноды или добавить пустой фрейм',
        icon: Symbols.workspaces_rounded,
        category: 'Действие',
        shortcut: 'Ctrl+Shift+G',
        onExecute: cb.onAddFrame,
      ),
      _PaletteEntry(
        title: 'Вписать граф в экран',
        subtitle: 'Показать всю текущую доску целиком',
        icon: Symbols.fit_screen_rounded,
        category: 'Камера',
        onExecute: cb.onFitToScreen,
      ),
      _PaletteEntry(
        title: 'Авто-раскладка графа',
        subtitle: 'Упорядочить ноды на текущей доске',
        icon: Symbols.account_tree_rounded,
        category: 'Действие',
        onExecute: cb.onAutoLayout,
      ),
      _PaletteEntry(
        title: 'Экспорт доски в Markdown (.md)',
        subtitle: 'Сохранить иерархический конспект доски',
        icon: Symbols.markdown_rounded,
        category: 'Экспорт',
        onExecute: cb.onExportMarkdown,
      ),
      _PaletteEntry(
        title: 'Экспорт холста в PNG',
        subtitle: 'Сохранить изображение текущей области холста',
        icon: Symbols.image_rounded,
        category: 'Экспорт',
        onExecute: cb.onExportPng,
      ),
      _PaletteEntry(
        title: 'Тема: Светлая',
        subtitle: 'Переключить режим оформления',
        icon: Symbols.light_mode_rounded,
        category: 'Тема',
        onExecute: () => settingsNotifier.setAppearance(AppThemeAppearance.light),
      ),
      _PaletteEntry(
        title: 'Тема: Тёмная',
        subtitle: 'Переключить режим оформления',
        icon: Symbols.dark_mode_rounded,
        category: 'Тема',
        onExecute: () => settingsNotifier.setAppearance(AppThemeAppearance.dark),
      ),
      _PaletteEntry(
        title: 'Тема: Amoled (#000000)',
        subtitle: 'Переключить режим оформления',
        icon: Symbols.contrast_rounded,
        category: 'Тема',
        onExecute: () =>
            settingsNotifier.setAppearance(AppThemeAppearance.amoled),
      ),
      _PaletteEntry(
        title: 'Пройти гайд заново',
        subtitle: 'Запустить интерактивный обзор интерфейса',
        icon: Symbols.school_rounded,
        category: 'Справка',
        onExecute: cb.onReplayOnboarding,
      ),
    ];

    for (final a in actions) {
      if (q.isEmpty ||
          a.title.toLowerCase().contains(q) ||
          a.subtitle.toLowerCase().contains(q) ||
          a.category.toLowerCase().contains(q)) {
        results.add(a);
      }
    }

    // 2. Переключение досок
    for (final MindBoard board in workspace.visibleBoards) {
      if (q.isEmpty || board.title.toLowerCase().contains(q)) {
        final isCurrent = board.id == workspace.activeBoardId;
        results.add(
          _PaletteEntry(
            title: board.title,
            subtitle: isCurrent
                ? 'Текущая доска · ${board.activeNodes.length} нод'
                : 'Переключиться на доску · ${board.activeNodes.length} нод',
            icon: Symbols.dashboard_rounded,
            category: 'Доска',
            onExecute: () => graphNotifier.switchBoard(board.id),
          ),
        );
      }
    }

    // 3. Глобальный поиск по всем нодам на всех досках
    if (q.isNotEmpty) {
      var nodeHits = 0;
      for (final board in workspace.visibleBoards) {
        for (final node in board.activeNodes) {
          final match = node.title.toLowerCase().contains(q) ||
              node.content.toLowerCase().contains(q) ||
              node.status.label.toLowerCase().contains(q);
          if (!match) continue;
          results.add(
            _PaletteEntry(
              title: node.title.trim().isEmpty ? 'Без названия' : node.title,
              subtitle: '${board.title} · ${node.isImageNode ? 'Картинка' : node.status.label}',
              icon: node.isImageNode
                  ? Symbols.image_rounded
                  : (node.isPortalNode
                      ? Symbols.dashboard_rounded
                      : Symbols.sticky_note_2_rounded),
              category: 'Нода',
              onExecute: () => cb.onJumpToNode(board.id, node.id),
            ),
          );
          nodeHits++;
          if (nodeHits >= 30) break;
        }
        if (nodeHits >= 30) break;
      }
    }

    return results;
  }

  void _runEntry(_PaletteEntry entry) {
    Navigator.of(context).pop();
    entry.onExecute();
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(graphProvider);
    final graphNotifier = ref.read(graphProvider.notifier);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final entries = _buildEntries(workspace, graphNotifier, settingsNotifier);
    final safeIndex = entries.isEmpty
        ? 0
        : _selectedIndex.clamp(0, entries.length - 1);

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final screen = MediaQuery.sizeOf(context);
    final dialogWidth = math.min(540.0, screen.width - 32.0);
    final dialogMaxHeight = math.min(480.0, screen.height * 0.72);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            if (entries.isNotEmpty) {
              setState(() => _selectedIndex = (safeIndex + 1) % entries.length);
            }
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            if (entries.isNotEmpty) {
              setState(
                () => _selectedIndex =
                    (safeIndex - 1 + entries.length) % entries.length,
              );
            }
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            if (entries.isNotEmpty) {
              _runEntry(entries[safeIndex]);
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SizedBox(
          width: dialogWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: dialogMaxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                  child: Row(
                    children: [
                      Icon(Symbols.search_rounded, color: cs.primary, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _queryController,
                          focusNode: _inputFocusNode,
                          onChanged: (_) => setState(() => _selectedIndex = 0),
                          decoration: const InputDecoration(
                            hintText:
                                'Поиск по всем доскам, нодам и командам...',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (_queryController.text.isNotEmpty)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _queryController.clear();
                            setState(() => _selectedIndex = 0);
                          },
                          icon: const Icon(Symbols.close_rounded, size: 18),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: entries.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Ничего не найдено',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final item = entries[index];
                            final selected = index == safeIndex;
                            return ListTile(
                              dense: true,
                              selected: selected,
                              selectedTileColor:
                                  cs.primaryContainer.withValues(alpha: 0.45),
                              leading: Icon(
                                item.icon,
                                size: 20,
                                color: selected
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                              title: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: item.shortcut != null
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cs.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: cs.outlineVariant,
                                        ),
                                      ),
                                      child: Text(
                                        item.shortcut!,
                                        style: tt.labelSmall,
                                      ),
                                    )
                                  : Text(
                                      item.category,
                                      style: tt.labelSmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                              onTap: () => _runEntry(item),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
