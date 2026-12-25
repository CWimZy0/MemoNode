import 'dart:math' as math;
import 'package:flutter/material.dart';

class CanvasContextMenuItem {
  const CanvasContextMenuItem({
    required this.label,
    required this.icon,
    required this.onTap,
    this.isDestructive = false,
    this.trailingText,
  }) : isDivider = false;

  const CanvasContextMenuItem.divider()
      : label = '',
        icon = Icons.circle,
        onTap = _noop,
        isDestructive = false,
        trailingText = null,
        isDivider = true;

  static void _noop() {}

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool isDestructive;
  final String? trailingText;
  final bool isDivider;
}

/// Плавающее контекстное меню по ПКМ с защитой от обрезания у краёв экрана.
class CanvasContextMenuPopup extends StatelessWidget {
  const CanvasContextMenuPopup({
    super.key,
    required this.anchorLocal,
    required this.viewportSize,
    required this.items,
    required this.onDismiss,
  });

  final Offset anchorLocal;
  final Size viewportSize;
  final List<CanvasContextMenuItem> items;
  final VoidCallback onDismiss;

  static const double _menuWidth = 248.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    var estimatedHeight = 12.0;
    for (final item in items) {
      estimatedHeight += item.isDivider ? 9.0 : 38.0;
    }

    final maxLeft = math.max(8.0, viewportSize.width - _menuWidth - 8.0);
    final maxTop = math.max(8.0, viewportSize.height - estimatedHeight - 8.0);
    final left = anchorLocal.dx.clamp(8.0, maxLeft);
    final top = anchorLocal.dy.clamp(8.0, maxTop);

    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: cs.surfaceContainerHigh,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: _menuWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items)
                  if (item.isDivider)
                    const Divider(height: 9, indent: 10, endIndent: 10)
                  else
                    InkWell(
                      onTap: () {
                        onDismiss();
                        item.onTap();
                      },
                      child: SizedBox(
                        height: 38,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Icon(
                                item.icon,
                                size: 18,
                                color: item.isDestructive
                                    ? cs.error
                                    : cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyMedium?.copyWith(
                                    color: item.isDestructive
                                        ? cs.error
                                        : cs.onSurface,
                                  ),
                                ),
                              ),
                              if (item.trailingText != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  item.trailingText!,
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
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
