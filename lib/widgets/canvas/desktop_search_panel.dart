import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/node.dart';
import '../../providers/graph_provider.dart';
import '../../theme/mind_theme_extension.dart';
import 'desktop_dock.dart';

/// Сворачиваемая панель поиска и фильтрации в левом верхнем углу (Desktop).
class DesktopCollapsibleSearch extends StatefulWidget {
  const DesktopCollapsibleSearch({
    super.key,
    required this.isExpanded,
    required this.maxWidth,
    required this.maxHeight,
    required this.searchController,
    required this.searchFocusNode,
    required this.nodes,
    required this.workspace,
    required this.boardTags,
    required this.ext,
    required this.onExpand,
    required this.onCollapse,
    required this.onClearAll,
    required this.onQueryChanged,
    required this.onToggleTag,
    required this.onToggleStatus,
    required this.onClearBranchFocus,
    required this.onSelectNode,
  });

  final bool isExpanded;
  final double maxWidth;
  final double maxHeight;
  final SearchController searchController;
  final FocusNode searchFocusNode;
  final List<MindNode> nodes;
  final GraphWorkspaceState workspace;
  final List<({String tag, int count})> boardTags;
  final MindThemeExtension? ext;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final VoidCallback onClearAll;
  final VoidCallback onQueryChanged;
  final ValueChanged<String> onToggleTag;
  final ValueChanged<NodeStatus> onToggleStatus;
  final VoidCallback onClearBranchFocus;
  final ValueChanged<MindNode> onSelectNode;

  @override
  State<DesktopCollapsibleSearch> createState() =>
      _DesktopCollapsibleSearchState();
}

class _DesktopCollapsibleSearchState extends State<DesktopCollapsibleSearch>
    with SingleTickerProviderStateMixin {
  static const double _collapsedSize = 44.0;

  late final AnimationController _controller;
  late final Animation<double> _curved;
  late final Animation<Offset> _chipsSlide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: widget.isExpanded ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _chipsSlide = Tween<Offset>(
      begin: const Offset(0, -0.06),
      end: Offset.zero,
    ).animate(_curved);
  }

  @override
  void didUpdateWidget(covariant DesktopCollapsibleSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isExpanded != widget.isExpanded) {
      final disableAnim = MediaQuery.disableAnimationsOf(context);
      if (disableAnim) {
        _controller.value = widget.isExpanded ? 1.0 : 0.0;
      } else if (widget.isExpanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasQuery = widget.searchController.text.trim().isNotEmpty;
    final hasActiveFilter = hasQuery || widget.workspace.hasSoftFilter;
    final expandedWidth = math.min(440.0, math.max(220.0, widget.maxWidth));

    final query = widget.searchController.text.trim().toLowerCase();
    final matches = query.isEmpty
        ? const <MindNode>[]
        : widget.nodes
            .where(
              (n) =>
                  n.title.toLowerCase().contains(query) ||
                  n.content.toLowerCase().contains(query) ||
                  n.status.label.toLowerCase().contains(query),
            )
            .take(15)
            .toList();

    final focusedNode = widget.workspace.focusedNodeId != null
        ? widget.nodes
            .where((n) => n.id == widget.workspace.focusedNodeId)
            .firstOrNull
        : null;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _curved.value;
        final currentWidth =
            _collapsedSize + (expandedWidth - _collapsedSize) * t;
        final showPanel = widget.isExpanded || t > 0.001;
        final showBadge = hasActiveFilter && t < 0.35;
        final badgeOpacity = (1.0 - t / 0.35).clamp(0.0, 1.0);

        final searchBar = Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: cs.surfaceContainerHigh,
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(
                  color: (hasActiveFilter && !widget.isExpanded)
                      ? cs.primary
                      : cs.outlineVariant,
                  width: (hasActiveFilter && !widget.isExpanded) ? 1.5 : 1.0,
                ),
              ),
              child: SizedBox(
                width: currentWidth,
                height: _collapsedSize,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: expandedWidth,
                    maxWidth: expandedWidth,
                    minHeight: _collapsedSize,
                    maxHeight: _collapsedSize,
                    child: SizedBox(
                      width: expandedWidth,
                      height: _collapsedSize,
                      child: Row(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: widget.isExpanded ? null : widget.onExpand,
                            child: SizedBox(
                              width: _collapsedSize,
                              height: _collapsedSize,
                              child: Icon(
                                Symbols.search_rounded,
                                size: 20,
                                color: widget.isExpanded
                                    ? cs.onSurfaceVariant
                                    : cs.onSurface,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ExcludeFocus(
                              excluding: !widget.isExpanded,
                              child: IgnorePointer(
                                ignoring: !widget.isExpanded,
                                child: FadeTransition(
                                  opacity: _curved,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: widget.searchController,
                                          focusNode: widget.searchFocusNode,
                                          onChanged: (_) =>
                                              widget.onQueryChanged(),
                                          decoration: InputDecoration(
                                            hintText:
                                                'Поиск и #теги (${widget.nodes.length})...',
                                            border: InputBorder.none,
                                            isDense: true,
                                            contentPadding: EdgeInsets.zero,
                                          ),
                                          textInputAction:
                                              TextInputAction.search,
                                          onSubmitted: (_) {
                                            if (matches.isNotEmpty) {
                                              widget
                                                  .onSelectNode(matches.first);
                                            }
                                          },
                                        ),
                                      ),
                                      if (widget.searchController.text
                                              .isNotEmpty ||
                                          widget.workspace.hasSoftFilter)
                                        IconButton(
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 36,
                                          ),
                                          padding: EdgeInsets.zero,
                                          tooltip: 'Очистить поиск и фильтры',
                                          onPressed: widget.onClearAll,
                                          icon: const Icon(
                                            Symbols.close_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      IconButton(
                                        constraints: const BoxConstraints(
                                          minWidth: 38,
                                          minHeight: 38,
                                        ),
                                        padding: EdgeInsets.zero,
                                        tooltip: 'Свернуть поиск (Esc)',
                                        onPressed: widget.onCollapse,
                                        icon: const Icon(
                                          Symbols.chevron_left_rounded,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showBadge)
              Positioned(
                top: 2,
                right: 2,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: badgeOpacity,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: cs.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: cs.surfaceContainerHigh,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

        final wrappedSearchBar = !widget.isExpanded && t == 0.0
            ? RightSideTooltip(
                message: hasActiveFilter
                    ? 'Поиск и фильтры (активен фильтр · Ctrl+F)'
                    : 'Поиск и фильтры (Ctrl+F)',
                child: searchBar,
              )
            : searchBar;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            wrappedSearchBar,
            if (showPanel)
              IgnorePointer(
                ignoring: !widget.isExpanded,
                child: SizeTransition(
                  sizeFactor: _curved,
                  axisAlignment: -1.0,
                  child: FadeTransition(
                    opacity: _curved,
                    child: SlideTransition(
                      position: _chipsSlide,
                      child: SizedBox(
                        width: expandedWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            Material(
                              color:
                                  cs.surfaceContainerHigh.withValues(alpha: 0.96),
                              elevation: 2,
                              clipBehavior: Clip.antiAlias,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                                side: BorderSide(color: cs.outlineVariant),
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: math.max(
                                    96.0,
                                    math.min(240.0, widget.maxHeight * 0.48),
                                  ),
                                ),
                                child: Stack(
                                  children: [
                                    SingleChildScrollView(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        10,
                                        10,
                                        12,
                                      ),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (focusedNode != null)
                                            InputChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              selected: true,
                                              showCheckmark: false,
                                              avatar: Icon(
                                                Symbols
                                                    .center_focus_strong_rounded,
                                                size: 16,
                                                color: cs.tertiary,
                                              ),
                                              label: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                  maxWidth: 160,
                                                ),
                                                child: Text(
                                                  'Ветка: ${focusedNode.title}',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              onPressed: () => widget
                                                  .onSelectNode(focusedNode),
                                              onDeleted:
                                                  widget.onClearBranchFocus,
                                            ),
                                          for (final item in widget.boardTags)
                                            FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              selected: widget
                                                  .workspace.activeFilterTags
                                                  .contains(item.tag),
                                              label: Text(
                                                '#${item.tag} · ${item.count}',
                                                style: widget.ext
                                                    ?.applyTagTypography(
                                                  const TextStyle(fontSize: 12),
                                                ),
                                              ),
                                              onSelected: (_) =>
                                                  widget.onToggleTag(item.tag),
                                            ),
                                          for (final status
                                              in NodeStatus.values)
                                            FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              selected: widget.workspace
                                                  .activeFilterStatuses
                                                  .contains(status),
                                              label: Text(status.label),
                                              onSelected: (_) =>
                                                  widget.onToggleStatus(status),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      height: 10,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                cs.surfaceContainerHigh
                                                    .withValues(alpha: 0.0),
                                                cs.surfaceContainerHigh,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (query.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Material(
                                color: cs.surfaceContainerHigh,
                                elevation: 4,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: cs.outlineVariant),
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: math.max(
                                      80.0,
                                      math.min(220.0, widget.maxHeight * 0.45),
                                    ),
                                  ),
                                  child: matches.isEmpty
                                      ? const Padding(
                                          padding: EdgeInsets.all(14),
                                          child: Text('Ничего не найдено'),
                                        )
                                      : ListView.builder(
                                          shrinkWrap: true,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 4,
                                          ),
                                          itemCount: matches.length,
                                          itemBuilder: (context, index) {
                                            final n = matches[index];
                                            return ListTile(
                                              dense: true,
                                              leading: const Icon(
                                                Symbols.sticky_note_2_rounded,
                                                size: 18,
                                              ),
                                              title: Text(
                                                n.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              subtitle: Text(
                                                n.status.label,
                                                maxLines: 1,
                                              ),
                                              onTap: () =>
                                                  widget.onSelectNode(n),
                                            );
                                          },
                                        ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
