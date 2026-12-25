import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Лёгкий тултип, открывающийся СПРАВА от элемента (для левого вертикального дока).
class RightSideTooltip extends StatefulWidget {
  const RightSideTooltip({
    super.key,
    required this.message,
    required this.child,
  });

  final String message;
  final Widget child;

  @override
  State<RightSideTooltip> createState() => _RightSideTooltipState();
}

class _RightSideTooltipState extends State<RightSideTooltip> {
  final OverlayPortalController _controller = OverlayPortalController();
  Timer? _showTimer;
  Offset _anchorGlobal = Offset.zero;
  Size _anchorSize = Size.zero;

  @override
  void dispose() {
    _showTimer?.cancel();
    super.dispose();
  }

  void _onEnter() {
    if (widget.message.isEmpty) return;
    _showTimer?.cancel();
    _showTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      _anchorGlobal = box.localToGlobal(Offset.zero);
      _anchorSize = box.size;
      if (!_controller.isShowing) {
        _controller.show();
      }
    });
  }

  void _onExit() {
    _showTimer?.cancel();
    _showTimer = null;
    if (_controller.isShowing) {
      _controller.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _onEnter(),
      onExit: (_) => _onExit(),
      child: Listener(
        onPointerDown: (_) => _onExit(),
        child: OverlayPortal(
          controller: _controller,
          overlayChildBuilder: (overlayContext) {
            final screen = MediaQuery.sizeOf(overlayContext);
            final cs = Theme.of(overlayContext).colorScheme;
            final tt = Theme.of(overlayContext).textTheme;

            final desiredLeft = _anchorGlobal.dx + _anchorSize.width + 10.0;
            final maxLeft = math.max(8.0, screen.width - 260.0);
            final left = desiredLeft.clamp(8.0, maxLeft).toDouble();
            final top = (_anchorGlobal.dy + _anchorSize.height / 2 - 15.0)
                .clamp(8.0, math.max(8.0, screen.height - 44.0))
                .toDouble();

            return Positioned(
              left: left,
              top: top,
              child: IgnorePointer(
                child: Material(
                  color: cs.inverseSurface,
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: cs.outlineVariant),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 250),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        widget.message,
                        style: tt.labelMedium?.copyWith(
                          color: cs.onInverseSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Вертикальный плавающий док у левого края холста (только для desktop).
class DesktopLeftDock extends StatelessWidget {
  const DesktopLeftDock({
    super.key,
    required this.onOpenBoards,
    required this.onAddNode,
    required this.onImportImageNode,
    required this.onAddFrame,
    required this.selectedNodesCount,
    required this.hasSingleSelectedNode,
    required this.isBranchFocused,
    required this.onToggleBranchFocus,
    required this.hasSelectedFrame,
    required this.onToggleCollapseFrame,
    required this.onOpenFrameEditor,
    required this.onDeleteSelected,
    required this.onOpenCommandPalette,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
    required this.zoomPercent,
    required this.onZoomIn,
    required this.onZoomReset,
    required this.onZoomOut,
    required this.onFitToScreen,
    required this.onAutoLayout,
    required this.showMinimap,
    required this.onToggleMinimap,
    required this.onLoadDemoGraph,
    this.addNodeKey,
    this.cameraBlockKey,
  });

  final VoidCallback onOpenBoards;
  final VoidCallback onAddNode;
  final VoidCallback onImportImageNode;
  final VoidCallback onAddFrame;
  final int selectedNodesCount;
  final bool hasSingleSelectedNode;
  final bool isBranchFocused;
  final VoidCallback onToggleBranchFocus;
  final bool hasSelectedFrame;
  final VoidCallback onToggleCollapseFrame;
  final VoidCallback onOpenFrameEditor;
  final VoidCallback onDeleteSelected;
  final VoidCallback onOpenCommandPalette;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final int zoomPercent;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomReset;
  final VoidCallback onZoomOut;
  final VoidCallback onFitToScreen;
  final VoidCallback onAutoLayout;
  final bool showMinimap;
  final VoidCallback onToggleMinimap;
  final VoidCallback onLoadDemoGraph;
  final GlobalKey? addNodeKey;
  final GlobalKey? cameraBlockKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    Widget frameIcon = const Icon(Symbols.workspaces_rounded, size: 20);
    if (selectedNodesCount > 0) {
      frameIcon = Badge(
        backgroundColor: cs.primary,
        textColor: cs.onPrimary,
        label: Text('$selectedNodesCount'),
        child: frameIcon,
      );
    }

    return Material(
      color: cs.surfaceContainerHigh,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 52,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _DockButton(
                  tooltip: 'Доски и экспорт',
                  onPressed: onOpenBoards,
                  icon: const Icon(Symbols.menu_rounded, size: 20),
                ),
                const Divider(height: 12, indent: 6, endIndent: 6),
                _DockButton(
                  key: addNodeKey,
                  tooltip: 'Добавить ноду',
                  onPressed: onAddNode,
                  filled: true,
                  icon: const Icon(Symbols.add_rounded, size: 20),
                ),
                const SizedBox(height: 4),
                _DockButton(
                  tooltip: 'Вставить картинку на холст (или Ctrl+V)',
                  onPressed: onImportImageNode,
                  icon: const Icon(Symbols.add_photo_alternate_rounded, size: 20),
                ),
                const SizedBox(height: 4),
                _DockButton(
                  tooltip: selectedNodesCount > 0
                      ? 'Обернуть выделение во фрейм ($selectedNodesCount)'
                      : 'Добавить фрейм (Ctrl+Shift+G)',
                  onPressed: onAddFrame,
                  icon: frameIcon,
                ),
                if (selectedNodesCount > 0 || hasSelectedFrame) ...[
                  const SizedBox(height: 4),
                  _DockButton(
                    tooltip: selectedNodesCount > 1
                        ? 'Удалить выбранные ноды ($selectedNodesCount) · Del'
                        : 'Удалить выбранное (Del)',
                    onPressed: onDeleteSelected,
                    icon: selectedNodesCount > 1
                        ? Badge(
                            backgroundColor: cs.error,
                            textColor: cs.onError,
                            label: Text('$selectedNodesCount'),
                            child: Icon(
                              Symbols.delete_rounded,
                              size: 20,
                              color: cs.error,
                            ),
                          )
                        : Icon(
                            Symbols.delete_rounded,
                            size: 20,
                            color: cs.error,
                          ),
                  ),
                ],
                if (hasSingleSelectedNode) ...[
                  const SizedBox(height: 4),
                  _DockButton(
                    tooltip: 'Подсветить ветку выбранной ноды (Alt+Click)',
                    onPressed: onToggleBranchFocus,
                    icon: Icon(
                      Symbols.center_focus_strong_rounded,
                      size: 20,
                      fill: isBranchFocused ? 1 : 0,
                      color: isBranchFocused ? cs.tertiary : null,
                    ),
                  ),
                ],
                if (hasSelectedFrame) ...[
                  const SizedBox(height: 4),
                  _DockButton(
                    tooltip: 'Свернуть / развернуть выбранный фрейм',
                    onPressed: onToggleCollapseFrame,
                    icon: const Icon(Symbols.close_fullscreen_rounded, size: 20),
                  ),
                  const SizedBox(height: 4),
                  _DockButton(
                    tooltip: 'Настройки выбранного фрейма',
                    onPressed: onOpenFrameEditor,
                    icon: const Icon(Symbols.edit_note_rounded, size: 20),
                  ),
                ],
                const Divider(height: 12, indent: 6, endIndent: 6),
                Column(
                  key: cameraBlockKey,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DockButton(
                      tooltip: 'Отменить (Ctrl+Z)',
                      onPressed: canUndo ? onUndo : null,
                      icon: const Icon(Symbols.undo_rounded, size: 20),
                    ),
                    const SizedBox(height: 4),
                    _DockButton(
                      tooltip: 'Повторить (Ctrl+Shift+Z)',
                      onPressed: canRedo ? onRedo : null,
                      icon: const Icon(Symbols.redo_rounded, size: 20),
                    ),
                    const Divider(height: 12, indent: 6, endIndent: 6),
                    _DockButton(
                      tooltip: 'Приблизить (Ctrl+Scroll вверх)',
                      onPressed: onZoomIn,
                      icon: const Icon(Symbols.zoom_in_rounded, size: 20),
                    ),
                    RightSideTooltip(
                      message:
                          'Масштаб: $zoomPercent% (нажмите для сброса на 100%)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onZoomReset,
                        child: SizedBox(
                          width: 40,
                          height: 26,
                          child: Center(
                            child: Text(
                              '$zoomPercent%',
                              style: tt.labelSmall?.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _DockButton(
                      tooltip: 'Отдалить (Ctrl+Scroll вниз)',
                      onPressed: onZoomOut,
                      icon: const Icon(Symbols.zoom_out_rounded, size: 20),
                    ),
                    const SizedBox(height: 4),
                    _DockButton(
                      tooltip: 'Вписать граф в экран',
                      onPressed: onFitToScreen,
                      icon: const Icon(Symbols.fit_screen_rounded, size: 20),
                    ),
                  ],
                ),
                const Divider(height: 12, indent: 6, endIndent: 6),
                _DockButton(
                  tooltip: 'Командная палитра и глобальный поиск (Ctrl+K)',
                  onPressed: onOpenCommandPalette,
                  icon: const Icon(Symbols.bolt_rounded, size: 20),
                ),
                const SizedBox(height: 4),
                _DockButton(
                  tooltip: 'Авто-раскладка графа',
                  onPressed: onAutoLayout,
                  icon: const Icon(Symbols.account_tree_rounded, size: 20),
                ),
                const SizedBox(height: 4),
                _DockButton(
                  tooltip: showMinimap ? 'Скрыть миникарту' : 'Показать миникарту',
                  onPressed: onToggleMinimap,
                  icon: Icon(
                    Symbols.map_rounded,
                    size: 20,
                    fill: showMinimap ? 1 : 0,
                  ),
                ),
                const SizedBox(height: 4),
                _DockButton(
                  tooltip: 'Загрузить демо-граф (67 нод + фреймы)',
                  onPressed: onLoadDemoGraph,
                  icon: const Icon(Symbols.auto_awesome_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    this.filled = false,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final button = filled
        ? IconButton.filled(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: EdgeInsets.zero,
            onPressed: onPressed,
            icon: icon,
          )
        : IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: EdgeInsets.zero,
            onPressed: onPressed,
            icon: icon,
          );

    return RightSideTooltip(
      message: tooltip,
      child: button,
    );
  }
}
