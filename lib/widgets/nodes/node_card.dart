import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../../models/node.dart';
import '../../models/tag_and_focus.dart';
import '../../services/storage/asset_storage_service.dart';
import '../../theme/mind_theme_extension.dart';
import 'attachment_dialog.dart';
import 'image_viewer_dialog.dart';
import 'node_editor_sheet.dart';

class NodeCard extends StatefulWidget {
  const NodeCard({
    super.key,
    required this.node,
    required this.assetStorage,
    required this.isSelected,
    required this.onSelect,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onUpdateNode,
    required this.onToggleCollapse,
    required this.onPortDragStart,
    required this.onPortDragUpdate,
    required this.onPortDragEnd,
    this.isDimmed = false,
    this.isFocusAnchor = false,
    this.activeFilterTags = const {},
    this.onTapTag,
    this.onLongPress,
    this.onHeightChanged,
    this.editTrigger = 0,
    this.onEditingCompleted,
    this.onResizeStart,
    this.onResizeUpdate,
    this.onResizeEnd,
    this.onOpenPortal,
    this.onOpenBoardLink,
  });

  final MindNode node;
  final AssetStorageService assetStorage;
  final bool isSelected;
  final bool isDimmed;
  final bool isFocusAnchor;
  final Set<String> activeFilterTags;
  final ValueChanged<String>? onTapTag;
  final VoidCallback onSelect;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final ValueChanged<MindNode> onUpdateNode;
  final VoidCallback onToggleCollapse;
  final void Function(PortSide side, Offset globalPos) onPortDragStart;
  final ValueChanged<Offset> onPortDragUpdate;
  final ValueChanged<Offset> onPortDragEnd;
  final VoidCallback? onLongPress;
  final ValueChanged<double>? onHeightChanged;
  final int editTrigger;
  final VoidCallback? onEditingCompleted;
  final VoidCallback? onResizeStart;
  final ValueChanged<double>? onResizeUpdate;
  final VoidCallback? onResizeEnd;
  final VoidCallback? onOpenPortal;
  final ValueChanged<String>? onOpenBoardLink;

  @override
  State<NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<NodeCard> {
  static const _uuid = Uuid();
  bool _isEditingInline = false;
  bool _isModalOpen = false;
  double? _lastReportedHeight;
  late TextEditingController _titleController;
  late TextEditingController _contentController;
  late List<NodeAttachment> _draftAttachments;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.title);
    _contentController = TextEditingController(text: widget.node.content);
    _draftAttachments = [...widget.node.attachments];
  }

  @override
  void didUpdateWidget(covariant NodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editTrigger != widget.editTrigger && widget.editTrigger > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openEditor(context);
      });
    }
    if (!_isEditingInline && oldWidget.node != widget.node) {
      _titleController.text = widget.node.title;
      _contentController.text = widget.node.content;
      _draftAttachments = [...widget.node.attachments];
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _openEditor(BuildContext context) {
    final isNarrowOrMobile =
        Platform.isAndroid || MediaQuery.sizeOf(context).width < 600;
    if (isNarrowOrMobile) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => NodeEditorSheet(
          node: widget.node,
          assetStorage: widget.assetStorage,
          onSave: widget.onUpdateNode,
        ),
      );
    } else {
      setState(() {
        _titleController.text = widget.node.title;
        _contentController.text = widget.node.content;
        _draftAttachments = [...widget.node.attachments];
        _isEditingInline = true;
      });
    }
  }

  void _commitInlineEdit() {
    if (!_isEditingInline) return;
    setState(() => _isEditingInline = false);
    final newTitle = _titleController.text.trim().isEmpty
        ? 'Без названия'
        : _titleController.text.trim();
    widget.onUpdateNode(
      widget.node.copyWith(
        title: newTitle,
        content: _contentController.text,
        attachments: _draftAttachments,
      ),
    );
    widget.onEditingCompleted?.call();
  }

  void _cancelInlineEdit() {
    if (!_isEditingInline) return;
    setState(() {
      _isEditingInline = false;
      _titleController.text = widget.node.title;
      _contentController.text = widget.node.content;
      _draftAttachments = [...widget.node.attachments];
    });
    widget.onEditingCompleted?.call();
  }

  Future<void> _pickFileInline() async {
    _isModalOpen = true;
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Прикрепить файл');
      if (files.isEmpty || files.first.path == null) return;
      final imported =
          await widget.assetStorage.importLocalFile(files.first.path!);
      final isImg = NodeAttachment.looksLikeImage(imported.originalName);
      if (!mounted) return;
      setState(() {
        _draftAttachments.add(
          NodeAttachment(
            id: _uuid.v4(),
            type: AttachmentType.file,
            label: imported.originalName,
            target: imported.assetName,
            isImage: isImg,
            showAsButton: !isImg,
          ),
        );
      });
    } finally {
      _isModalOpen = false;
    }
  }

  Future<void> _addLinkInline() async {
    _isModalOpen = true;
    try {
      final result = await showDialog<AddLinkResult>(
        context: context,
        builder: (_) => const AddLinkDialog(),
      );
      if (result == null || !mounted) return;
      setState(() {
        if (result.attachment != null) {
          _draftAttachments.add(result.attachment!);
        }
        if (result.inlineMarkdown != null) {
          final cur = _contentController.text;
          final sep = cur.isEmpty || cur.endsWith('\n') || cur.endsWith(' ')
              ? ''
              : ' ';
          _contentController.text = '$cur$sep${result.inlineMarkdown}';
        }
      });
    } finally {
      _isModalOpen = false;
    }
  }

  Future<void> _renameDraftAttachment(int index) async {
    _isModalOpen = true;
    try {
      final att = _draftAttachments[index];
      final newLabel = await showDialog<String>(
        context: context,
        builder: (_) => RenameAttachmentDialog(initialLabel: att.label),
      );
      if (newLabel != null && mounted) {
        setState(() {
          _draftAttachments[index] = att.copyWith(label: newLabel);
        });
      }
    } finally {
      _isModalOpen = false;
    }
  }

  void _embedFileInWord(int index) {
    final att = _draftAttachments[index];
    final cur = _contentController.text;
    final sep =
        cur.isEmpty || cur.endsWith('\n') || cur.endsWith(' ') ? '' : ' ';
    setState(() {
      _contentController.text = '$cur$sep[${att.label}](file:${att.id})';
      _draftAttachments[index] = att.copyWith(showAsButton: false);
    });
  }

  Future<void> _handleOpenStatus(
    BuildContext context,
    AttachmentOpenStatus status,
  ) async {
    if (!context.mounted) return;
    if (status == AttachmentOpenStatus.unsupportedOnAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Этот файл сохранён внутри .mnode — его можно экспортировать и открыть на Windows.',
          ),
        ),
      );
    } else if (status == AttachmentOpenStatus.notFound) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Файл вложения не найден на устройстве.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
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

    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        opacity: widget.isDimmed ? 0.2 : 1.0,
        child: SizedBox(
          width: widget.node.width + 28,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onSelect,
                  onLongPress: widget.onLongPress != null
                      ? () {
                          HapticFeedback.mediumImpact();
                          widget.onLongPress!();
                        }
                      : null,
                  onPanStart: (_) {
                    if (!_isEditingInline && !widget.node.isLocked) {
                      widget.onDragStart();
                    }
                  },
                  onPanUpdate: (d) {
                    if (!_isEditingInline && !widget.node.isLocked) {
                      widget.onDragUpdate(d.delta);
                    }
                  },
                  onPanEnd: (_) {
                    if (!_isEditingInline && !widget.node.isLocked) {
                      widget.onDragEnd();
                    }
                  },
                  child: widget.node.isImageNode && !_isEditingInline
                      ? _buildImageNodeCard(context, cs, tt)
                      : widget.node.isPortalNode && !_isEditingInline
                          ? _buildPortalNodeCard(context, cs, tt)
                          : Material(
                    color: cs.surfaceContainerLow,
                    elevation: widget.isSelected || widget.isFocusAnchor ? 3 : 1,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: widget.isFocusAnchor
                            ? cs.tertiary
                            : (widget.isSelected
                                ? cs.primary
                                : cs.outlineVariant),
                        width: widget.isSelected || widget.isFocusAnchor
                            ? 2.5
                            : 1.0,
                      ),
                    ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                              _StatusChip(
                                status: widget.node.status,
                                onCycle: () {
                                  const values = NodeStatus.values;
                                  final next = values[(widget.node.status.index +
                                          1) %
                                      values.length];
                                  widget.onUpdateNode(
                                    widget.node.copyWith(status: next),
                                  );
                                },
                              ),
                              if (widget.isFocusAnchor) ...[
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Якорь фокуса ветки',
                                  child: Icon(
                                    Symbols.center_focus_strong_rounded,
                                    size: 16,
                                    color: cs.tertiary,
                                  ),
                                ),
                              ],
                              if (widget.node.isLocked) ...[
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Нода закреплена (разблокировать через меню)',
                                  child: Icon(
                                    Symbols.lock_rounded,
                                    size: 15,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const Spacer(),
                            IconButton(
                              constraints: BoxConstraints(
                                minWidth: isTouch ? 44 : 32,
                                minHeight: isTouch ? 44 : 32,
                              ),
                              padding: EdgeInsets.zero,
                              iconSize: 18,
                              tooltip: 'Редактировать',
                              onPressed: () => _openEditor(context),
                              icon: const Icon(Symbols.edit_rounded),
                            ),
                            IconButton(
                              constraints: BoxConstraints(
                                minWidth: isTouch ? 44 : 32,
                                minHeight: isTouch ? 44 : 32,
                              ),
                              padding: EdgeInsets.zero,
                              iconSize: 18,
                              tooltip: widget.node.isCollapsed
                                  ? 'Развернуть'
                                  : 'Свернуть',
                              onPressed: widget.onToggleCollapse,
                              icon: Icon(
                                widget.node.isCollapsed
                                    ? Symbols.expand_more_rounded
                                    : Symbols.expand_less_rounded,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (_isEditingInline)
                          TapRegion(
                            onTapOutside: (_) {
                              if (!_isModalOpen) _commitInlineEdit();
                            },
                            child: Listener(
                              onPointerSignal: (event) {
                                if (event is PointerScrollEvent) {
                                  GestureBinding.instance.pointerSignalResolver
                                      .register(event, (_) {});
                                }
                              },
                              child: Focus(
                                onKeyEvent: (_, event) {
                                  if (event is! KeyDownEvent) {
                                    return KeyEventResult.ignored;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.escape) {
                                    _cancelInlineEdit();
                                    return KeyEventResult.handled;
                                  }
                                  final isCtrl = HardwareKeyboard
                                          .instance.isControlPressed ||
                                      HardwareKeyboard.instance.isMetaPressed;
                                  if (isCtrl &&
                                      event.logicalKey ==
                                          LogicalKeyboardKey.enter) {
                                    _commitInlineEdit();
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TextField(
                                      controller: _titleController,
                                      autofocus: true,
                                      maxLines: null,
                                      style: tt.titleMedium,
                                      textInputAction: TextInputAction.done,
                                      onSubmitted: (_) => _commitInlineEdit(),
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                        labelText: 'Заголовок',
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: _contentController,
                                      maxLines: null,
                                      minLines: 2,
                                      style: tt.bodyMedium,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                        labelText:
                                            'Заметка (#тег, [слово](url))',
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        ActionChip(
                                          avatar: const Icon(
                                            Symbols.attach_file_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Файл'),
                                          onPressed: _pickFileInline,
                                        ),
                                        ActionChip(
                                          avatar: const Icon(
                                            Symbols.add_link_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Ссылка'),
                                          onPressed: _addLinkInline,
                                        ),
                                      ],
                                    ),
                                    if (_draftAttachments.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      for (var i = 0;
                                          i < _draftAttachments.length;
                                          i++)
                                        Row(
                                          children: [
                                            Icon(
                                              _draftAttachments[i].isImage
                                                  ? Symbols.image_rounded
                                                  : (_draftAttachments[i]
                                                              .type ==
                                                          AttachmentType.file
                                                      ? Symbols.draft_rounded
                                                      : Symbols
                                                          .open_in_new_rounded),
                                              size: 16,
                                              color: cs.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                _draftAttachments[i].label,
                                                style: tt.bodySmall,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (!_draftAttachments[i].isImage)
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                iconSize: 16,
                                                tooltip: 'Переименовать кнопку',
                                                onPressed: () =>
                                                    _renameDraftAttachment(i),
                                                icon: const Icon(
                                                  Symbols.edit_rounded,
                                                ),
                                              ),
                                            if (!_draftAttachments[i].isImage &&
                                                _draftAttachments[i].type ==
                                                    AttachmentType.file &&
                                                _draftAttachments[i]
                                                    .showAsButton)
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                iconSize: 16,
                                                tooltip: 'Встроить в слово',
                                                onPressed: () =>
                                                    _embedFileInWord(i),
                                                icon: const Icon(
                                                  Symbols.link_rounded,
                                                ),
                                              ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              iconSize: 16,
                                              tooltip: 'Удалить',
                                              onPressed: () => setState(
                                                () => _draftAttachments
                                                    .removeAt(i),
                                              ),
                                              icon: const Icon(
                                                Symbols.close_rounded,
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: FilledButton.tonalIcon(
                                        onPressed: _commitInlineEdit,
                                        icon: const Icon(
                                          Symbols.check_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Готово'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else ...[
                          Text(
                            widget.node.title,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                            maxLines: widget.node.isCollapsed ? 1 : null,
                            overflow: widget.node.isCollapsed
                                ? TextOverflow.ellipsis
                                : TextOverflow.visible,
                          ),
                          if (!widget.node.isCollapsed &&
                              widget.node.content.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _NoteContentView(
                              content: widget.node.content,
                              activeFilterTags: widget.activeFilterTags,
                              onTapTag: widget.onTapTag,
                              onOpenBoardLink: widget.onOpenBoardLink,
                              onOpenHref: (href) async {
                                final status = await widget.assetStorage
                                    .openHref(href, widget.node.attachments);
                                if (context.mounted) {
                                  await _handleOpenStatus(context, status);
                                }
                              },
                              onToggleCheckbox: (lineIndex, checked) {
                                final lines = widget.node.content.split('\n');
                                if (lineIndex >= 0 &&
                                    lineIndex < lines.length) {
                                  lines[lineIndex] = checked
                                      ? lines[lineIndex]
                                          .replaceFirst('- [ ]', '- [x]')
                                      : lines[lineIndex]
                                          .replaceFirst('- [x]', '- [ ]');
                                  widget.onUpdateNode(
                                    widget.node.copyWith(
                                      content: lines.join('\n'),
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                          if (!widget.node.isCollapsed &&
                              widget.node.attachments.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _AttachmentsView(
                              attachments: widget.node.attachments,
                              assetStorage: widget.assetStorage,
                              onOpenStatus: (s) =>
                                  _handleOpenStatus(context, s),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 4 порта (handles) по краям с увеличенным hit-target на тач-экранах
            _buildPort(context, PortSide.top, isTouch: isTouch),
            _buildPort(context, PortSide.right, isTouch: isTouch),
            _buildPort(context, PortSide.bottom, isTouch: isTouch),
            _buildPort(context, PortSide.left, isTouch: isTouch),
            // Ручка ресайза по ширине в правом нижнем углу (для выделенной незаблокированной ноды)
            if (widget.isSelected &&
                !widget.node.isLocked &&
                !_isEditingInline &&
                !widget.node.isPortalNode &&
                widget.onResizeUpdate != null)
              Positioned(
                right: 6,
                bottom: 6,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => widget.onResizeStart?.call(),
                    onPanUpdate: (d) => widget.onResizeUpdate?.call(d.delta.dx),
                    onPanEnd: (_) => widget.onResizeEnd?.call(),
                    child: Tooltip(
                      message: 'Потяните для изменения ширины',
                      child: Container(
                        width: isTouch ? 28 : 20,
                        height: isTouch ? 28 : 20,
                        decoration: BoxDecoration(
                          color: cs.primary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: cs.onPrimary,
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          Symbols.open_in_full_rounded,
                          size: isTouch ? 14 : 11,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildImageNodeCard(
    BuildContext context,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final imageAtt = widget.node.attachments
        .where((a) => a.isImage)
        .firstOrNull;
    final hasTitle = widget.node.title.trim().isNotEmpty;

    Widget imageBody;
    if (imageAtt == null) {
      imageBody = SizedBox(
        height: 160,
        child: Center(
          child: Icon(
            Symbols.broken_image_rounded,
            size: 36,
            color: cs.onSurfaceVariant,
          ),
        ),
      );
    } else if (imageAtt.type == AttachmentType.file) {
      final path = widget.assetStorage.resolveAssetPathSync(imageAtt.target);
      final file = File(path);
      imageBody = file.existsSync()
          ? Image.file(
              file,
              width: widget.node.width,
              fit: BoxFit.contain,
              cacheWidth: 2400,
              errorBuilder: (_, _, _) => const SizedBox(
                height: 140,
                child: Center(child: Icon(Symbols.broken_image_rounded)),
              ),
            )
          : const SizedBox(
              height: 140,
              child: Center(child: Icon(Symbols.image_not_supported_rounded)),
            );
    } else {
      imageBody = Image.network(
        imageAtt.target,
        width: widget.node.width,
        fit: BoxFit.contain,
        cacheWidth: 1600,
        errorBuilder: (_, _, _) => const SizedBox(
          height: 140,
          child: Center(child: Icon(Symbols.broken_image_rounded)),
        ),
      );
    }

    return Material(
      color: cs.surfaceContainerLow,
      elevation: widget.isSelected || widget.isFocusAnchor ? 4 : 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: widget.isFocusAnchor
              ? cs.tertiary
              : (widget.isSelected ? cs.primary : cs.outlineVariant),
          width: widget.isSelected || widget.isFocusAnchor ? 2.5 : 1.25,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              GestureDetector(
                onDoubleTap: imageAtt == null
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FullScreenImageViewer(
                              attachment: imageAtt,
                              assetStorage: widget.assetStorage,
                            ),
                          ),
                        );
                      },
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: imageBody,
                  ),
                ),
              ),
              if (widget.node.isLocked || widget.isFocusAnchor)
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.node.isLocked)
                          Icon(
                            Symbols.lock_rounded,
                            size: 13,
                            color: cs.onSurfaceVariant,
                          ),
                        if (widget.node.isLocked && widget.isFocusAnchor)
                          const SizedBox(width: 4),
                        if (widget.isFocusAnchor)
                          Icon(
                            Symbols.center_focus_strong_rounded,
                            size: 13,
                            color: cs.tertiary,
                          ),
                      ],
                    ),
                  ),
                ),
              if (widget.isSelected && imageAtt != null)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: cs.surfaceContainerHigh.withValues(alpha: 0.9),
                    shape: const CircleBorder(),
                    child: IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      tooltip: 'Открыть на весь экран',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FullScreenImageViewer(
                              attachment: imageAtt,
                              assetStorage: widget.assetStorage,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Symbols.fullscreen_rounded),
                    ),
                  ),
                ),
            ],
          ),
          if (hasTitle)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
              child: Text(
                widget.node.title,
                style: tt.labelLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPortalNodeCard(
    BuildContext context,
    ColorScheme cs,
    TextTheme tt,
  ) {
    return Material(
      color: cs.primaryContainer.withValues(alpha: 0.45),
      elevation: widget.isSelected || widget.isFocusAnchor ? 4 : 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: widget.isFocusAnchor
              ? cs.tertiary
              : (widget.isSelected ? cs.primary : cs.primary.withValues(alpha: 0.5)),
          width: widget.isSelected || widget.isFocusAnchor ? 2.5 : 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onDoubleTap: widget.onOpenPortal,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Symbols.dashboard_rounded,
                  size: 18,
                  color: cs.onPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Портал на доску',
                          style: tt.labelSmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (widget.node.isLocked) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Symbols.lock_rounded,
                            size: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.node.title,
                      style: tt.titleSmall?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Перейти на доску',
                onPressed: widget.onOpenPortal,
                icon: Icon(Symbols.arrow_forward_rounded, color: cs.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPort(
    BuildContext context,
    PortSide side, {
    required bool isTouch,
  }) {
    final cs = Theme.of(context).colorScheme;
    const visualSize = 14.0;
    final hitSize = isTouch ? 44.0 : 28.0;
    final offsetAdjust = (hitSize - 28.0) / 2;

    Widget portWidget = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) {
        HapticFeedback.selectionClick();
        widget.onPortDragStart(side, d.globalPosition);
      },
      onPanUpdate: (d) => widget.onPortDragUpdate(d.globalPosition),
      onPanEnd: (d) => widget.onPortDragEnd(d.globalPosition),
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: Center(
          child: Container(
            width: visualSize,
            height: visualSize,
            decoration: BoxDecoration(
              color: widget.isSelected ? cs.primary : cs.surfaceContainerHigh,
              shape: BoxShape.circle,
              border: Border.all(
                color: widget.isSelected ? cs.onPrimary : cs.outline,
                width: 1.5,
              ),
            ),
          ),
        ),
      ),
    );

    return switch (side) {
      PortSide.top => Positioned(
          top: -offsetAdjust,
          left: (widget.node.width + 28) / 2 - hitSize / 2,
          child: portWidget,
        ),
      PortSide.bottom => Positioned(
          bottom: -offsetAdjust,
          left: (widget.node.width + 28) / 2 - hitSize / 2,
          child: portWidget,
        ),
      PortSide.left => Positioned(
          left: -offsetAdjust,
          top: 0,
          bottom: 0,
          child: Center(child: portWidget),
        ),
      PortSide.right => Positioned(
          right: -offsetAdjust,
          top: 0,
          bottom: 0,
          child: Center(child: portWidget),
        ),
    };
  }
}

class _AttachmentsView extends StatelessWidget {
  const _AttachmentsView({
    required this.attachments,
    required this.assetStorage,
    required this.onOpenStatus,
  });

  final List<NodeAttachment> attachments;
  final AssetStorageService assetStorage;
  final ValueChanged<AttachmentOpenStatus> onOpenStatus;

  void _openImageViewer(BuildContext context, NodeAttachment att) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FullScreenImageViewer(
          attachment: att,
          assetStorage: assetStorage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visible =
        attachments.where((a) => a.isImage || a.showAsButton).toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final att in visible) ...[
          if (att.isImage)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 170),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    onTap: () => _openImageViewer(context, att),
                    child: att.type == AttachmentType.file
                        ? _buildLocalImage(context, att, cs)
                        : Image.network(
                            att.target,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _buildAttachmentButton(context, att),
                          ),
                  ),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _buildAttachmentButton(context, att),
            ),
        ],
      ],
    );
  }

  Widget _buildLocalImage(
    BuildContext context,
    NodeAttachment att,
    ColorScheme cs,
  ) {
    final file = assetStorage.resolveAssetFileSync(att.target);
    if (!file.existsSync()) {
      return _buildAttachmentButton(context, att);
    }
    return Image.file(
      file,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _buildAttachmentButton(context, att),
    );
  }

  Widget _buildAttachmentButton(BuildContext context, NodeAttachment att) {
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      onPressed: () async {
        final status = await assetStorage.openAttachment(att);
        onOpenStatus(status);
      },
      icon: Icon(
        att.type == AttachmentType.file
            ? Symbols.draft_rounded
            : Symbols.open_in_new_rounded,
        size: 16,
      ),
      label: Text(
        att.label,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.status,
    required this.onCycle,
  });

  final NodeStatus status;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ext = Theme.of(context).extension<MindThemeExtension>();
    final (bg, fg, icon) = switch (status) {
      NodeStatus.thought => (
          cs.secondaryContainer,
          cs.onSecondaryContainer,
          Symbols.lightbulb_rounded,
        ),
      NodeStatus.argument => (
          cs.primaryContainer,
          cs.onPrimaryContainer,
          Symbols.bolt_rounded,
        ),
      NodeStatus.question => (
          cs.tertiaryContainer,
          cs.onTertiaryContainer,
          Symbols.help_rounded,
        ),
      NodeStatus.summary => (
          cs.surfaceContainerHighest,
          cs.onSurface,
          Symbols.task_alt_rounded,
        ),
    };

    final baseStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ) ??
        TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600);

    return InkWell(
      onTap: onCycle,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: status == NodeStatus.summary
                ? cs.outline
                : cs.outlineVariant.withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
            Text(
              status.label,
              style: ext != null ? ext.applyTagTypography(baseStyle) : baseStyle,
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteContentView extends StatelessWidget {
  const _NoteContentView({
    required this.content,
    required this.onOpenHref,
    required this.onToggleCheckbox,
    this.activeFilterTags = const {},
    this.onTapTag,
    this.onOpenBoardLink,
  });

  final String content;
  final ValueChanged<String> onOpenHref;
  final void Function(int lineIndex, bool checked) onToggleCheckbox;
  final Set<String> activeFilterTags;
  final ValueChanged<String>? onTapTag;
  final ValueChanged<String>? onOpenBoardLink;

  static final RegExp _linkRegex = RegExp(
    r'\[\[([^\]]+)\]\]|\[([^\]]+)\]\(([^)]+)\)',
  );
  static final RegExp _tagTokenRegex = RegExp(
    r'(^|[\s(\[{«"„])(#([a-zA-Zа-яА-ЯёЁ][a-zA-Zа-яА-ЯёЁ0-9_-]{0,39}))',
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final lines = content.split('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < lines.length; i++)
          _buildLine(context, lines[i], i, cs, tt),
      ],
    );
  }

  Widget _buildLine(
    BuildContext context,
    String line,
    int index,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('- [ ] ') || trimmed.startsWith('- [x] ')) {
      final isChecked = trimmed.startsWith('- [x] ');
      final text = trimmed.substring(6);
      return InkWell(
        onTap: () => onToggleCheckbox(index, !isChecked),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isChecked
                    ? Symbols.check_box_rounded
                    : Symbols.check_box_outline_blank_rounded,
                size: 18,
                fill: isChecked ? 1 : 0,
                color: isChecked ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildRichText(
                  text,
                  tt.bodyMedium?.copyWith(
                    color: isChecked ? cs.onSurfaceVariant : cs.onSurface,
                    decoration:
                        isChecked ? TextDecoration.lineThrough : null,
                  ),
                  cs,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: _buildRichText(
        line,
        tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        cs,
      ),
    );
  }

  Widget _buildRichText(String text, TextStyle? baseStyle, ColorScheme cs) {
    final linkMatches = _linkRegex.allMatches(text).toList();
    final spans = <InlineSpan>[];
    var cursor = 0;

    void appendPlainAndTags(String segment) {
      if (segment.isEmpty) return;
      if (!segment.contains('#')) {
        spans.add(TextSpan(text: segment));
        return;
      }
      var segCursor = 0;
      for (final tm in _tagTokenRegex.allMatches(segment)) {
        final prefix = tm.group(1) ?? '';
        final fullTag = tm.group(2) ?? '';
        final normTag = (tm.group(3) ?? '').toLowerCase();
        final tagStart = tm.start + prefix.length;
        if (tagStart > segCursor) {
          spans.add(TextSpan(text: segment.substring(segCursor, tagStart)));
        }
        final isActive = activeFilterTags.contains(normTag);
        spans.add(
          TextSpan(
            text: fullTag,
            style: baseStyle?.copyWith(
              color: isActive ? cs.tertiary : cs.primary,
              fontWeight: FontWeight.w600,
              backgroundColor: isActive
                  ? cs.tertiaryContainer.withValues(alpha: 0.65)
                  : cs.primaryContainer.withValues(alpha: 0.35),
            ),
            recognizer: onTapTag != null && TagAndFocusUtils.hashtagRegex.hasMatch(' $fullTag')
                ? (TapGestureRecognizer()
                  ..onTap = () {
                    HapticFeedback.selectionClick();
                    onTapTag!(normTag);
                  })
                : null,
          ),
        );
        segCursor = tm.end;
      }
      if (segCursor < segment.length) {
        spans.add(TextSpan(text: segment.substring(segCursor)));
      }
    }

    if (linkMatches.isEmpty && !text.contains('#')) {
      return Text(text, style: baseStyle);
    }

    for (final m in linkMatches) {
      if (m.start > cursor) {
        appendPlainAndTags(text.substring(cursor, m.start));
      }
      final boardLinkName = m.group(1);
      if (boardLinkName != null) {
        spans.add(
          TextSpan(
            text: '[[$boardLinkName]]',
            style: baseStyle?.copyWith(
              color: cs.tertiary,
              fontWeight: FontWeight.w600,
              backgroundColor: cs.tertiaryContainer.withValues(alpha: 0.4),
            ),
            recognizer: onOpenBoardLink != null
                ? (TapGestureRecognizer()
                  ..onTap = () {
                    HapticFeedback.selectionClick();
                    onOpenBoardLink!(boardLinkName.trim());
                  })
                : null,
          ),
        );
      } else {
        final label = m.group(2) ?? '';
        final href = m.group(3) ?? '';
        spans.add(
          TextSpan(
            text: label,
            style: baseStyle?.copyWith(
              color: cs.primary,
              decoration: TextDecoration.underline,
              decorationColor: cs.primary,
              fontWeight: FontWeight.w500,
            ),
            recognizer: TapGestureRecognizer()..onTap = () => onOpenHref(href),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      appendPlainAndTags(text.substring(cursor));
    }

    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}
