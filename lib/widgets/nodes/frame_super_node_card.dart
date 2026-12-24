import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/frame.dart';
import '../../models/node.dart';
import '../../theme/mind_theme_extension.dart';

class FrameSuperNodeCard extends StatefulWidget {
  const FrameSuperNodeCard({
    super.key,
    required this.frame,
    required this.memberNodes,
    required this.isSelected,
    required this.isDimmed,
    required this.onSelect,
    required this.onExpand,
    required this.onOpenMenu,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    this.onHeightChanged,
  });

  final MindFrame frame;
  final List<MindNode> memberNodes;
  final bool isSelected;
  final bool isDimmed;
  final VoidCallback onSelect;
  final VoidCallback onExpand;
  final VoidCallback onOpenMenu;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final ValueChanged<double>? onHeightChanged;

  @override
  State<FrameSuperNodeCard> createState() => _FrameSuperNodeCardState();
}

class _FrameSuperNodeCardState extends State<FrameSuperNodeCard> {
  double? _lastReportedHeight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ext = Theme.of(context).extension<MindThemeExtension>();
    final isTouch = Platform.isAndroid || MediaQuery.sizeOf(context).width < 600;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && widget.onHeightChanged != null) {
        final h = box.size.height;
        if (_lastReportedHeight != h) {
          _lastReportedHeight = h;
          widget.onHeightChanged!(h);
        }
      }
    });

    final (containerColor, onContainerColor, accentColor) =
        switch (widget.frame.accent) {
      FrameAccent.primary => (
          cs.primaryContainer,
          cs.onPrimaryContainer,
          cs.primary,
        ),
      FrameAccent.secondary => (
          cs.secondaryContainer,
          cs.onSecondaryContainer,
          cs.secondary,
        ),
      FrameAccent.tertiary => (
          cs.tertiaryContainer,
          cs.onTertiaryContainer,
          cs.tertiary,
        ),
      FrameAccent.neutral => (
          cs.surfaceContainerHighest,
          cs.onSurface,
          cs.outline,
        ),
    };

    final count = widget.memberNodes.length;
    final previewTitles = widget.memberNodes
        .take(3)
        .map((n) => n.title.trim())
        .where((t) => t.isNotEmpty)
        .join(' · ');

    final badgeBaseStyle = tt.labelSmall?.copyWith(
          color: onContainerColor,
          fontWeight: FontWeight.w600,
        ) ??
        TextStyle(
          color: onContainerColor,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        );

    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        opacity: widget.isDimmed ? 0.2 : 1.0,
        child: SizedBox(
          width: MindFrame.collapsedCardWidth + 28,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onSelect,
              onDoubleTap: () {
                HapticFeedback.lightImpact();
                widget.onExpand();
              },
              onLongPress: () {
                HapticFeedback.mediumImpact();
                widget.onOpenMenu();
              },
              onPanStart: (_) => widget.onDragStart(),
              onPanUpdate: (d) => widget.onDragUpdate(d.delta),
              onPanEnd: (_) => widget.onDragEnd(),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Фоновый «слой стопки карточек»
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: -5,
                    height: 16,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: containerColor.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ),
                  Material(
                    color: cs.surfaceContainerHigh,
                    elevation: widget.isSelected ? 4 : 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(
                        color: widget.isSelected ? cs.primary : accentColor,
                        width: widget.isSelected ? 2.5 : 1.5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: containerColor,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Symbols.workspaces_rounded,
                                      size: 13,
                                      color: onContainerColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Фрейм · $count',
                                      style: ext != null
                                          ? ext.applyTagTypography(
                                              badgeBaseStyle,
                                            )
                                          : badgeBaseStyle,
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                constraints: BoxConstraints(
                                  minWidth: isTouch ? 44 : 32,
                                  minHeight: isTouch ? 44 : 32,
                                ),
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                tooltip: 'Настройки фрейма',
                                onPressed: widget.onOpenMenu,
                                icon: const Icon(Symbols.more_vert_rounded),
                              ),
                              IconButton(
                                constraints: BoxConstraints(
                                  minWidth: isTouch ? 44 : 32,
                                  minHeight: isTouch ? 44 : 32,
                                ),
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                tooltip: 'Развернуть фрейм',
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  widget.onExpand();
                                },
                                icon: const Icon(Symbols.open_in_full_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.frame.title,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (previewTitles.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              previewTitles,
                              style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ] else ...[
                            const SizedBox(height: 4),
                            Text(
                              count == 0
                                  ? 'Пустой фрейм'
                                  : 'Свёрнуто карточек: $count',
                              style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
