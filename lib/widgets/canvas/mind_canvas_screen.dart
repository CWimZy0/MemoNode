import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../../models/edge.dart';
import '../../models/frame.dart';
import '../../models/node.dart';
import '../../models/tag_and_focus.dart';
import '../../providers/graph_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/storage_provider.dart';
import '../../providers/sync_provider.dart';
import '../../services/desktop/clipboard_image_service.dart';
import '../../services/storage/board_export_service.dart';
import '../../theme/mind_theme_extension.dart';
import '../hud/boards_drawer.dart';
import '../hud/command_palette_dialog.dart';
import '../hud/conflict_resolution_sheet.dart';
import '../hud/edge_editor_dialog.dart';
import '../hud/frame_editor_dialog.dart';
import '../hud/settings_end_drawer.dart';
import '../hud/sync_settings_dialog.dart';
import '../hud/theme_settings_dialog.dart';
import '../nodes/frame_super_node_card.dart';
import '../nodes/node_card.dart';
import '../nodes/node_editor_sheet.dart';
import '../onboarding/onboarding_overlay.dart';
import '../onboarding/onboarding_step.dart';
import 'canvas_background_painter.dart';
import 'canvas_context_menu.dart';
import 'canvas_geometry.dart';
import 'desktop_dock.dart';
import 'desktop_search_panel.dart';
import 'minimap_widget.dart';

class MindCanvasScreen extends ConsumerStatefulWidget {
  const MindCanvasScreen({super.key});

  @override
  ConsumerState<MindCanvasScreen> createState() => _MindCanvasScreenState();
}

class _MindCanvasScreenState extends ConsumerState<MindCanvasScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TransformationController _transformController =
      TransformationController();
  final FocusNode _canvasFocusNode = FocusNode();
  final SearchController _searchController = SearchController();
  final FocusNode _searchFocusNode = FocusNode();

  late final AnimationController _cameraAnimController;
  Offset _animBeginWorldCenter = const Offset(12500, 12500);
  Offset _animEndWorldCenter = const Offset(12500, 12500);
  double _animBeginScale = 1;
  double _animEndScale = 1;
  bool _animIsDesktopLayout = false;

  Size _viewportSize = const Size(1280, 720);
  bool _hasInitializedViewport = false;
  Matrix4 _lastCulledMatrix = Matrix4.identity();
  bool? _showMinimapOverride;
  final Map<String, double> _nodeHeights = {};
  int _heightsVersion = 0;

  // Кэш маршрутов рёбер
  List<MindNode>? _cachedNodesRef;
  List<MindEdge>? _cachedEdgesRef;
  List<MindFrame>? _cachedFramesRef;
  int _cachedHeightsVersion = -1;
  Map<String, EdgeRoute> _cachedRoutes = const {};
  List<MindEdge> _cachedDisplayEdges = const [];

  // Состояния жестов
  bool _isSpacePressed = false;
  bool _isDraggingNode = false;
  List<MindNode>? _beforeDragNodes;
  Map<String, ({double x, double y})>? _dragStartPositions;
  Offset _dragAccumulatedDelta = Offset.zero;
  List<({Offset start, Offset end})> _snapGuides = const [];

  // Ресайз ширины ноды (текстовой или картинки)
  String? _resizingNodeId;
  List<MindNode>? _beforeResizeNodes;
  double _resizeStartWidth = 264.0;
  double _resizeAccumulatedDx = 0.0;
  final GlobalKey _canvasRepaintKey =
      GlobalKey(debugLabel: 'canvasExportBoundary');
  bool _pngExportTransparent = false;
  static const _uuid = Uuid();

  // Перетаскивание и ресайз развёрнутых/свёрнутых фреймов
  MindFrame? _draggingFrame;
  bool _isResizingFrame = false;
  Offset? _framePointerStartScreen;
  Rect? _frameStartRectWorld;
  List<MindFrame>? _beforeFrameTransformFrames;
  List<MindNode>? _beforeFrameTransformNodes;
  Map<String, ({double x, double y})>? _frameMemberStartPositions;
  DateTime? _lastFrameHeaderTapTime;
  String? _lastFrameHeaderTapId;
  bool _showFilterBar = false;

  // Вытягивание связи из порта
  String? _draftSourceId;
  PortSide? _draftSourcePort;
  Offset? _draftStartWorld;
  Offset? _draftEndWorld;
  Timer? _autoScrollTimer;
  Offset? _lastPortDragLocal;

  // Переподключение готовой связи за стрелку/начало
  MindEdge? _reconnectingEdge;
  bool _reconnectingTargetEnd = true;
  Offset? _edgePointerDownScreen;
  bool _hasDraggedReconnectingEdge = false;

  // Marquee selection (десктоп)
  Offset? _marqueeStartScreen;
  Rect? _marqueeRectScreen;

  // Средняя кнопка / Space+ЛКМ панорамирование
  bool _isMiddleOrSpacePanning = false;
  double _lastTrackpadScale = 1.0;

  // Десктопный сворачиваемый поиск и ПКМ-контекстное меню
  bool _isSearchExpanded = false;
  Offset? _contextMenuAnchorLocal;
  List<CanvasContextMenuItem> _contextMenuItems = const [];
  final Map<String, int> _nodeEditTriggers = {};

  // Двойной тап по пустому фону на тач-экране
  DateTime? _lastEmptyTapTime;
  Offset? _lastEmptyTapPos;
  bool _multiSelectMode = false;

  // Интерактивный гайд первого запуска (Spotlight / Coach Marks)
  final GlobalKey _desktopDockKey = GlobalKey(debugLabel: 'onboardingDesktopDock');
  final GlobalKey _desktopAddNodeKey =
      GlobalKey(debugLabel: 'onboardingDesktopAddNode');
  final GlobalKey _desktopCameraBlockKey =
      GlobalKey(debugLabel: 'onboardingDesktopCameraBlock');
  final GlobalKey _desktopSearchKey =
      GlobalKey(debugLabel: 'onboardingDesktopSearch');
  final GlobalKey _desktopSettingsKey =
      GlobalKey(debugLabel: 'onboardingDesktopSettings');
  final GlobalKey _minimapKey = GlobalKey(debugLabel: 'onboardingMinimap');
  final GlobalKey _mobileBottomDockKey =
      GlobalKey(debugLabel: 'onboardingMobileBottomDock');
  final GlobalKey _mobileAddNodeKey =
      GlobalKey(debugLabel: 'onboardingMobileAddNode');
  final GlobalKey _mobileSearchKey =
      GlobalKey(debugLabel: 'onboardingMobileSearch');
  final GlobalKey _mobileSettingsKey =
      GlobalKey(debugLabel: 'onboardingMobileSettings');

  OverlayEntry? _onboardingEntry;
  bool _isOnboardingActive = false;
  bool _didScheduleFirstRunOnboarding = false;
  OnboardingPlatformMode _onboardingMode = OnboardingPlatformMode.desktop;
  Timer? _onboardingReplayTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_cameraAnimController.value);
        final s = _animBeginScale + (_animEndScale - _animBeginScale) * t;
        final worldCenter = Offset.lerp(
          _animBeginWorldCenter,
          _animEndWorldCenter,
          t,
        )!;
        final viewCenter = _visibleCanvasCenter(
          isDesktopLayout: _animIsDesktopLayout,
        );
        final tx = viewCenter.dx - worldCenter.dx * s;
        final ty = viewCenter.dy - worldCenter.dy * s;
        _transformController.value = _buildCameraMatrix(tx, ty, s);
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _lastCulledMatrix = _transformController.value.clone();
          setState(() {});
        }
      });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerCameraOn(const Offset(12500, 12500));
      _scheduleFirstRunOnboarding();
    });
    _transformController.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _onboardingReplayTimer?.cancel();
    _onboardingEntry?.remove();
    _onboardingEntry = null;
    WidgetsBinding.instance.removeObserver(this);
    _autoScrollTimer?.cancel();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _cameraAnimController.dispose();
    _canvasFocusNode.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  int _lastHandledFocusNonce = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(ref.read(graphProvider.notifier).flushPendingSave());
    } else if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      unawaited(ref.read(syncProvider.notifier).checkPcPresence());
    }
  }

  void _onTransformChanged() {
    final current = _transformController.value;
    final dx = (current.storage[12] - _lastCulledMatrix.storage[12]).abs();
    final dy = (current.storage[13] - _lastCulledMatrix.storage[13]).abs();
    final ds = (CanvasGeometry.matrixScale(current) -
            CanvasGeometry.matrixScale(_lastCulledMatrix))
        .abs();
    if (dx > 40 || dy > 40 || ds > 0.05) {
      _lastCulledMatrix = current.clone();
      setState(() {});
    }
  }

  bool get _isDesktopLayoutActive =>
      !Platform.isAndroid && _viewportSize.width >= 600;

  Offset _visibleCanvasCenter({bool? isDesktopLayout}) {
    final desktop = isDesktopLayout ?? _isDesktopLayoutActive;
    final leftInset = desktop ? 76.0 : 0.0;
    final w = math.max(_viewportSize.width, 1.0);
    final h = math.max(_viewportSize.height, 1.0);
    return Offset(leftInset + (w - leftInset) / 2, h / 2);
  }

  Offset _screenToWorld(Offset screenPos) {
    final m = _transformController.value;
    final scale = CanvasGeometry.matrixScale(m).clamp(0.2, 2.5);
    final tx = m.storage[12].isFinite ? m.storage[12] : 0.0;
    final ty = m.storage[13].isFinite ? m.storage[13] : 0.0;
    return Offset((screenPos.dx - tx) / scale, (screenPos.dy - ty) / scale);
  }

  Matrix4 _buildCameraMatrix(double tx, double ty, double scale) {
    final safeScale = scale.isFinite ? scale.clamp(0.2, 2.5) : 1.0;
    const margin = 2000.0;
    final minTx =
        _viewportSize.width - (CanvasGeometry.virtualSize + margin) * safeScale;
    final maxTx = margin * safeScale;
    final minTy = _viewportSize.height -
        (CanvasGeometry.virtualSize + margin) * safeScale;
    final maxTy = margin * safeScale;

    final rawTx = tx.isFinite ? tx : 0.0;
    final rawTy = ty.isFinite ? ty : 0.0;
    final safeTx = minTx <= maxTx ? rawTx.clamp(minTx, maxTx) : rawTx;
    final safeTy = minTy <= maxTy ? rawTy.clamp(minTy, maxTy) : rawTy;

    final m = Matrix4.identity();
    m.storage[0] = safeScale;
    m.storage[5] = safeScale;
    m.storage[10] = 1.0;
    m.storage[12] = safeTx;
    m.storage[13] = safeTy;
    return m;
  }

  void _cancelCameraAnimation() {
    if (_cameraAnimController.isAnimating) {
      _cameraAnimController.stop();
    }
  }

  void _panCameraByScreenDelta(Offset delta) {
    if (!delta.dx.isFinite || !delta.dy.isFinite) return;
    _cancelCameraAnimation();
    final cur = _transformController.value;
    final scale = CanvasGeometry.matrixScale(cur);
    final tx = cur.storage[12] + delta.dx;
    final ty = cur.storage[13] + delta.dy;
    _transformController.value = _buildCameraMatrix(tx, ty, scale);
  }

  void _zoomCameraAt(Offset screenFocalPoint, double scaleFactor) {
    if (!scaleFactor.isFinite || scaleFactor <= 0) return;
    _cancelCameraAnimation();
    final cur = _transformController.value;
    final oldScale = CanvasGeometry.matrixScale(cur).clamp(0.2, 2.5);
    final newScale = (oldScale * scaleFactor).clamp(0.2, 2.5);
    if ((newScale - oldScale).abs() < 1e-5) return;

    final worldFocal = _screenToWorld(screenFocalPoint);
    final newTx = screenFocalPoint.dx - worldFocal.dx * newScale;
    final newTy = screenFocalPoint.dy - worldFocal.dy * newScale;
    _transformController.value = _buildCameraMatrix(newTx, newTy, newScale);
  }

  void _zoomByFactorFromCenter(double factor) {
    final center = _visibleCanvasCenter();
    final targetWorld = _screenToWorld(center);
    final safeCur =
        CanvasGeometry.matrixScale(_transformController.value).clamp(0.2, 2.5);
    final targetScale = (safeCur * factor).clamp(0.2, 2.5);
    _centerCameraOn(targetWorld, animate: true, targetScale: targetScale);
  }

  void _resetZoom100() {
    final center = _visibleCanvasCenter();
    final targetWorld = _screenToWorld(center);
    _centerCameraOn(targetWorld, animate: true, targetScale: 1.0);
  }

  void _centerCameraOn(
    Offset worldPoint, {
    bool animate = false,
    double? targetScale,
    bool? isDesktopLayout,
  }) {
    if (!worldPoint.dx.isFinite || !worldPoint.dy.isFinite) return;
    if (_viewportSize.width <= 0 || _viewportSize.height <= 0) return;

    final desktop = isDesktopLayout ?? _isDesktopLayoutActive;
    final viewCenter = _visibleCanvasCenter(isDesktopLayout: desktop);
    final cur = _transformController.value;
    final safeCurScale = CanvasGeometry.matrixScale(cur).clamp(0.2, 2.5);
    final scale = (targetScale ?? safeCurScale).clamp(0.2, 2.5);
    final tx = viewCenter.dx - worldPoint.dx * scale;
    final ty = viewCenter.dy - worldPoint.dy * scale;
    final target = _buildCameraMatrix(tx, ty, scale);

    final disableAnim = mounted && MediaQuery.disableAnimationsOf(context);

    if (!animate || disableAnim) {
      _cancelCameraAnimation();
      _transformController.value = target;
      _lastCulledMatrix = target.clone();
      if (mounted) setState(() {});
      return;
    }

    _cancelCameraAnimation();
    _animIsDesktopLayout = desktop;
    _animBeginWorldCenter = _screenToWorld(viewCenter);
    _animEndWorldCenter = worldPoint;
    _animBeginScale = safeCurScale;
    _animEndScale = scale;
    _cameraAnimController.forward(from: 0);
  }

  void _fitGraphToScreen(
    List<MindNode> nodes, {
    List<MindFrame> frames = const [],
  }) {
    if (nodes.isEmpty && frames.isEmpty) {
      _centerCameraOn(
        const Offset(12500, 12500),
        animate: true,
        targetScale: 1.0,
      );
      return;
    }
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    final collapsedIds = {
      for (final f in frames)
        if (f.isCollapsed) f.id,
    };

    for (final f in frames) {
      if (!f.x.isFinite || !f.y.isFinite) continue;
      final r = f.isCollapsed
          ? CanvasGeometry.collapsedFrameOuterRect(
              f,
              actualHeight:
                  _nodeHeights[CanvasGeometry.superNodeProxyId(f.id)],
            )
          : f.worldRect;
      if (r.left < minX) minX = r.left;
      if (r.top < minY) minY = r.top;
      if (r.right > maxX) maxX = r.right;
      if (r.bottom > maxY) maxY = r.bottom;
    }

    for (final n in nodes) {
      if (n.frameId != null && collapsedIds.contains(n.frameId)) continue;
      if (!n.x.isFinite || !n.y.isFinite) continue;
      final r = CanvasGeometry.outerRect(n, actualHeight: _nodeHeights[n.id]);
      if (r.left < minX) minX = r.left;
      if (r.top < minY) minY = r.top;
      if (r.right > maxX) maxX = r.right;
      if (r.bottom > maxY) maxY = r.bottom;
    }

    if (!minX.isFinite || !minY.isFinite || !maxX.isFinite || !maxY.isFinite) {
      _centerCameraOn(
        const Offset(12500, 12500),
        animate: true,
        targetScale: 1.0,
      );
      return;
    }

    final desktop = _isDesktopLayoutActive;
    final graphW = math.max(maxX - minX, 280.0);
    final graphH = math.max(maxY - minY, 180.0);
    final availW = math.max(
      _viewportSize.width - (desktop ? 120.0 : 72.0),
      160.0,
    );
    final availH = math.max(
      _viewportSize.height - (desktop ? 104.0 : 210.0),
      140.0,
    );
    final scale = math.min(availW / graphW, availH / graphH).clamp(0.25, 1.15);
    final center = Offset((minX + maxX) / 2, (minY + maxY) / 2);

    HapticFeedback.lightImpact();
    _centerCameraOn(
      center,
      animate: true,
      targetScale: scale,
      isDesktopLayout: desktop,
    );
  }

  void _handleViewportResize(Size newSize) {
    if (newSize.width <= 0 || newSize.height <= 0) return;
    if (!_hasInitializedViewport) {
      _viewportSize = newSize;
      _hasInitializedViewport = true;
      return;
    }
    if ((newSize.width - _viewportSize.width).abs() < 1 &&
        (newSize.height - _viewportSize.height).abs() < 1) {
      return;
    }
    final prevCenterWorld = _screenToWorld(_visibleCanvasCenter());
    _viewportSize = newSize;
    final nextOnboardingMode = _isDesktopLayoutActive
        ? OnboardingPlatformMode.desktop
        : OnboardingPlatformMode.mobile;
    final onboardingModeChanged =
        _isOnboardingActive && nextOnboardingMode != _onboardingMode;
    if (onboardingModeChanged) {
      _onboardingMode = nextOnboardingMode;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _centerCameraOn(prevCenterWorld, animate: false);
        if (_isOnboardingActive) {
          _onboardingEntry?.markNeedsBuild();
        }
      }
    });
  }

  List<MindNode> _cullVisibleNodes(
    List<MindNode> allNodes, {
    Set<String> collapsedFrameIds = const {},
  }) {
    final m = _transformController.value;
    final scale = CanvasGeometry.matrixScale(m);
    final tx = m.storage[12];
    final ty = m.storage[13];

    const margin = 320.0;
    final viewLeft = -tx / scale - margin;
    final viewTop = -ty / scale - margin;
    final viewRight = (_viewportSize.width - tx) / scale + margin;
    final viewBottom = (_viewportSize.height - ty) / scale + margin;

    return allNodes.where((n) {
      if (n.frameId != null && collapsedFrameIds.contains(n.frameId)) {
        return false;
      }
      final nr = n.x + n.width + 28;
      final nb = n.y + (_nodeHeights[n.id] ?? (n.estimatedHeight + 28));
      return nr >= viewLeft &&
          n.x <= viewRight &&
          nb >= viewTop &&
          n.y <= viewBottom;
    }).toList();
  }

  List<MindFrame> _cullVisibleCollapsedFrames(List<MindFrame> allFrames) {
    final m = _transformController.value;
    final scale = CanvasGeometry.matrixScale(m);
    final tx = m.storage[12];
    final ty = m.storage[13];

    const margin = 320.0;
    final viewLeft = -tx / scale - margin;
    final viewTop = -ty / scale - margin;
    final viewRight = (_viewportSize.width - tx) / scale + margin;
    final viewBottom = (_viewportSize.height - ty) / scale + margin;

    return allFrames.where((f) {
      if (!f.isCollapsed) return false;
      final proxyId = CanvasGeometry.superNodeProxyId(f.id);
      final fr = f.x + MindFrame.collapsedCardWidth + 28;
      final fb = f.y +
          (_nodeHeights[proxyId] ?? (MindFrame.collapsedCardHeight + 28));
      return fr >= viewLeft &&
          f.x <= viewRight &&
          fb >= viewTop &&
          f.y <= viewBottom;
    }).toList();
  }

  bool _isTextFieldFocused() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus == null) return false;
    final ctx = primaryFocus.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _expandSearch({bool selectAll = false}) {
    if (!_isSearchExpanded) {
      setState(() => _isSearchExpanded = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
      if (selectAll && _searchController.text.isNotEmpty) {
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      }
    });
  }

  void _collapseSearch({bool returnFocusToCanvas = true}) {
    if (_isSearchExpanded) {
      setState(() => _isSearchExpanded = false);
    }
    if (returnFocusToCanvas) {
      _canvasFocusNode.requestFocus();
    }
  }

  void _closeContextMenu() {
    if (_contextMenuAnchorLocal != null) {
      setState(() {
        _contextMenuAnchorLocal = null;
        _contextMenuItems = const [];
      });
    }
  }

  void _openContextMenuAt(
    Offset localPos,
    List<MindNode> activeNodes,
    List<MindEdge> activeEdges,
    List<MindFrame> activeFrames,
    Set<String> collapsedFrameIds,
  ) {
    final worldPos = _screenToWorld(localPos);
    final notifier = ref.read(graphProvider.notifier);
    final workspace = ref.read(graphProvider);
    final items = <CanvasContextMenuItem>[];

    // 1. Проверка попадания в ноду (сверху вниз)
    MindNode? hitNode;
    for (var i = activeNodes.length - 1; i >= 0; i--) {
      final n = activeNodes[i];
      if (n.frameId != null && collapsedFrameIds.contains(n.frameId)) continue;
      final rect = CanvasGeometry.cardRect(n, actualHeight: _nodeHeights[n.id]);
      if (rect.contains(worldPos)) {
        hitNode = n;
        break;
      }
    }

    if (hitNode != null) {
      final targetNode = hitNode;
      if (!workspace.selectedNodeIds.contains(targetNode.id)) {
        notifier.selectNode(targetNode.id);
      }
      final isFocused = workspace.focusedNodeId == targetNode.id;
      const statusValues = NodeStatus.values;
      final nextStatus =
          statusValues[(targetNode.status.index + 1) % statusValues.length];

      items.addAll([
        CanvasContextMenuItem(
          label: 'Редактировать',
          icon: Symbols.edit_rounded,
          onTap: () {
            setState(() {
              _nodeEditTriggers[targetNode.id] =
                  (_nodeEditTriggers[targetNode.id] ?? 0) + 1;
            });
          },
        ),
        CanvasContextMenuItem(
          label: 'Статус: ${targetNode.status.label} → ${nextStatus.label}',
          icon: Symbols.label_rounded,
          onTap: () => notifier.updateNode(
            targetNode.copyWith(status: nextStatus),
          ),
        ),
        CanvasContextMenuItem(
          label: targetNode.frameId != null
              ? 'Отвязать от фрейма'
              : 'Обернуть во фрейм',
          icon: Symbols.workspaces_rounded,
          onTap: () {
            if (targetNode.frameId != null) {
              notifier.updateNode(targetNode.copyWith(clearFrameId: true));
            } else {
              notifier.addFrame(nodeHeights: _nodeHeights);
            }
          },
        ),
        CanvasContextMenuItem(
          label: isFocused ? 'Снять фокус ветки' : 'Фокус ветки',
          icon: isFocused
              ? Symbols.filter_center_focus_rounded
              : Symbols.center_focus_strong_rounded,
          trailingText: 'Alt+Click',
          onTap: () => notifier.toggleBranchFocus(targetNode.id),
        ),
        CanvasContextMenuItem(
          label: targetNode.isCollapsed ? 'Развернуть' : 'Свернуть',
          icon: targetNode.isCollapsed
              ? Symbols.expand_more_rounded
              : Symbols.expand_less_rounded,
          onTap: () => notifier.toggleCollapseNode(targetNode.id),
        ),
        CanvasContextMenuItem(
          label: targetNode.isLocked ? 'Открепить' : 'Закрепить',
          icon: targetNode.isLocked
              ? Symbols.lock_open_rounded
              : Symbols.lock_rounded,
          onTap: () => notifier.toggleLockNode(targetNode.id),
        ),
        CanvasContextMenuItem(
          label: 'Копировать текст',
          icon: Symbols.content_copy_rounded,
          onTap: () {
            final text = targetNode.content.trim().isEmpty
                ? targetNode.title
                : '${targetNode.title}\n\n${targetNode.content}';
            Clipboard.setData(ClipboardData(text: text));
          },
        ),
        const CanvasContextMenuItem.divider(),
        CanvasContextMenuItem(
          label: 'Удалить',
          icon: Symbols.delete_rounded,
          isDestructive: true,
          trailingText: 'Del',
          onTap: () {
            notifier.selectNode(targetNode.id);
            notifier.deleteSelected();
          },
        ),
      ]);
    } else {
      // 2. Проверка попадания в свёрнутую супер-ноду или развёрнутый фрейм
      MindFrame? hitFrame;
      for (var i = activeFrames.length - 1; i >= 0; i--) {
        final f = activeFrames[i];
        if (!f.isCollapsed) continue;
        final proxyId = CanvasGeometry.superNodeProxyId(f.id);
        final rect = CanvasGeometry.collapsedFrameOuterRect(
          f,
          actualHeight: _nodeHeights[proxyId],
        );
        if (rect.contains(worldPos)) {
          hitFrame = f;
          break;
        }
      }
      hitFrame ??= _hitTestExpandedFrame(
        localPos,
        activeFrames,
        workspace.selectedFrameId,
      )?.frame;

      if (hitFrame != null) {
        final targetFrame = hitFrame;
        notifier.selectFrame(targetFrame.id);
        items.addAll([
          CanvasContextMenuItem(
            label: targetFrame.isCollapsed
                ? 'Развернуть фрейм'
                : 'Свернуть фрейм',
            icon: targetFrame.isCollapsed
                ? Symbols.open_in_full_rounded
                : Symbols.close_fullscreen_rounded,
            onTap: () => notifier.toggleCollapseFrame(targetFrame.id),
          ),
          CanvasContextMenuItem(
            label: 'Переименовать / настроить',
            icon: Symbols.edit_note_rounded,
            onTap: () => _openFrameEditor(targetFrame),
          ),
          CanvasContextMenuItem(
            label: targetFrame.isLocked ? 'Открепить фрейм' : 'Закрепить фрейм',
            icon: targetFrame.isLocked
                ? Symbols.lock_open_rounded
                : Symbols.lock_rounded,
            onTap: () => notifier.toggleLockFrame(targetFrame.id),
          ),
          CanvasContextMenuItem(
            label: 'Расформировать фрейм',
            icon: Symbols.layers_clear_rounded,
            onTap: () => notifier.deleteFrame(
              targetFrame.id,
              deleteContainedNodes: false,
            ),
          ),
          const CanvasContextMenuItem.divider(),
          CanvasContextMenuItem(
            label: 'Удалить с нодами',
            icon: Symbols.delete_rounded,
            isDestructive: true,
            onTap: () => notifier.deleteFrame(
              targetFrame.id,
              deleteContainedNodes: true,
            ),
          ),
        ]);
      } else {
        // 3. Проверка попадания в связь
        final hitEdge = _hitTestEdge(
          localPos,
          activeNodes,
          activeEdges,
          activeFrames,
        );
        if (hitEdge != null) {
          notifier.selectEdge(hitEdge.id);
          items.addAll([
            CanvasContextMenuItem(
              label: 'Редактировать связь',
              icon: Symbols.edit_rounded,
              onTap: () => _openEdgeEditor(hitEdge),
            ),
            const CanvasContextMenuItem.divider(),
            CanvasContextMenuItem(
              label: 'Удалить связь',
              icon: Symbols.delete_rounded,
              isDestructive: true,
              onTap: () => notifier.deleteEdge(hitEdge.id),
            ),
          ]);
        } else {
          // 4. Пустой холст
          items.addAll([
            CanvasContextMenuItem(
              label: 'Создать ноду здесь',
              icon: Symbols.add_rounded,
              onTap: () => notifier.addNode(
                x: worldPos.dx - 132,
                y: worldPos.dy - 60,
              ),
            ),
            CanvasContextMenuItem(
              label: 'Вставить картинку здесь',
              icon: Symbols.add_photo_alternate_rounded,
              onTap: () => unawaited(_importImageNode(worldPos: worldPos)),
            ),
            CanvasContextMenuItem(
              label: 'Создать портал на доску',
              icon: Symbols.dashboard_rounded,
              onTap: () => unawaited(_showAddPortalDialog(worldPos: worldPos)),
            ),
            CanvasContextMenuItem(
              label: 'Создать фрейм здесь',
              icon: Symbols.workspaces_rounded,
              onTap: () => notifier.addFrame(
                x: worldPos.dx - 260,
                y: worldPos.dy - 180,
                nodeHeights: _nodeHeights,
              ),
            ),
            const CanvasContextMenuItem.divider(),
            CanvasContextMenuItem(
              label: 'Вместить граф в экран',
              icon: Symbols.fit_screen_rounded,
              onTap: () => _fitGraphToScreen(
                activeNodes,
                frames: activeFrames,
              ),
            ),
            CanvasContextMenuItem(
              label: 'Сбросить масштаб (100%)',
              icon: Symbols.restart_alt_rounded,
              onTap: _resetZoom100,
            ),
          ]);
        }
      }
    }

    setState(() {
      _contextMenuAnchorLocal = localPos;
      _contextMenuItems = items;
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_isOnboardingActive) {
      return KeyEventResult.handled;
    }
    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    if (event is KeyDownEvent &&
        isCtrl &&
        event.logicalKey == LogicalKeyboardKey.keyK) {
      _closeContextMenu();
      _openCommandPalette();
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent &&
        isCtrl &&
        event.logicalKey == LogicalKeyboardKey.keyF) {
      if (_isDesktopLayoutActive) {
        _expandSearch(selectAll: true);
      } else {
        _searchFocusNode.requestFocus();
      }
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (_contextMenuAnchorLocal != null) {
        _closeContextMenu();
        return KeyEventResult.handled;
      }
      if (_isDesktopLayoutActive && _isSearchExpanded) {
        _collapseSearch();
        return KeyEventResult.handled;
      }
    }

    if (_isTextFieldFocused()) {
      if (_isSpacePressed) {
        setState(() => _isSpacePressed = false);
      }
      return KeyEventResult.ignored;
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      final down = event is KeyDownEvent || event is KeyRepeatEvent;
      if (_isSpacePressed != down) {
        setState(() => _isSpacePressed = down);
      }
    }

    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final graphNotifier = ref.read(graphProvider.notifier);

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      final ws = ref.read(graphProvider);
      if (ws.selectedNodeIds.isNotEmpty ||
          ws.selectedEdgeId != null ||
          ws.selectedFrameId != null) {
        graphNotifier.clearSelection();
        return KeyEventResult.handled;
      }
      if (ws.hasSoftFilter) {
        graphNotifier.clearSoftFilters();
        return KeyEventResult.handled;
      }
    }

    if (isCtrl && isShift && event.logicalKey == LogicalKeyboardKey.keyG) {
      final centerWorld = _screenToWorld(_visibleCanvasCenter());
      graphNotifier.addFrame(
        x: centerWorld.dx - 290,
        y: centerWorld.dy - 200,
        nodeHeights: _nodeHeights,
      );
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      final created = graphNotifier.createChildFromSelected();
      if (created != null) {
        _centerCameraOn(
          Offset(created.x + created.width / 2, created.y + 80),
          animate: true,
        );
        return KeyEventResult.handled;
      }
    }

    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      graphNotifier.deleteSelected();
      return KeyEventResult.handled;
    }

    if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (isShift) {
        graphNotifier.redo();
      } else {
        graphNotifier.undo();
      }
      return KeyEventResult.handled;
    }

    if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyY) {
      graphNotifier.redo();
      return KeyEventResult.handled;
    }

    if (isCtrl &&
        Platform.isWindows &&
        event.logicalKey == LogicalKeyboardKey.keyV) {
      unawaited(_pasteImageFromClipboard());
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  PortSide _autoBoundaryPort(MindNode from, MindNode to) {
    final fromCenter =
        CanvasGeometry.cardRect(from, actualHeight: _nodeHeights[from.id]).center;
    final toCenter =
        CanvasGeometry.cardRect(to, actualHeight: _nodeHeights[to.id]).center;
    final dx = toCenter.dx - fromCenter.dx;
    final dy = toCenter.dy - fromCenter.dy;
    if (dx.abs() >= dy.abs()) {
      return dx >= 0 ? PortSide.right : PortSide.left;
    }
    return dy >= 0 ? PortSide.bottom : PortSide.top;
  }

  ({Map<String, EdgeRoute> routes, List<MindEdge> displayEdges})
      _getOrComputeRoutes(
    List<MindNode> nodes,
    List<MindEdge> edges,
    List<MindFrame> frames,
  ) {
    if (identical(_cachedNodesRef, nodes) &&
        identical(_cachedEdgesRef, edges) &&
        identical(_cachedFramesRef, frames) &&
        _cachedHeightsVersion == _heightsVersion) {
      return (routes: _cachedRoutes, displayEdges: _cachedDisplayEdges);
    }

    final collapsedFrames = {
      for (final f in frames)
        if (f.isCollapsed) f.id: f,
    };

    final routingNodesById = <String, MindNode>{};
    final realNodesById = <String, MindNode>{for (final n in nodes) n.id: n};

    for (final n in nodes) {
      if (n.frameId != null && collapsedFrames.containsKey(n.frameId)) continue;
      routingNodesById[n.id] = n;
    }
    for (final f in collapsedFrames.values) {
      final proxy = CanvasGeometry.buildCollapsedFrameProxyNode(f);
      routingNodesById[proxy.id] = proxy;
    }

    final routes = <String, EdgeRoute>{};
    final displayEdges = <MindEdge>[];
    final seenCollapsedPairs = <String>{};

    for (final edge in edges) {
      final rawS = realNodesById[edge.sourceId];
      final rawT = realNodesById[edge.targetId];
      if (rawS == null || rawT == null) continue;

      final sCollapsedFrame =
          rawS.frameId != null ? collapsedFrames[rawS.frameId!] : null;
      final tCollapsedFrame =
          rawT.frameId != null ? collapsedFrames[rawT.frameId!] : null;

      // Связь целиком внутри одного свёрнутого фрейма скрывается вместе с ним
      if (sCollapsedFrame != null &&
          tCollapsedFrame != null &&
          sCollapsedFrame.id == tCollapsedFrame.id) {
        continue;
      }

      final effectiveSrcId = sCollapsedFrame != null
          ? CanvasGeometry.superNodeProxyId(sCollapsedFrame.id)
          : rawS.id;
      final effectiveTgtId = tCollapsedFrame != null
          ? CanvasGeometry.superNodeProxyId(tCollapsedFrame.id)
          : rawT.id;

      final sNode = routingNodesById[effectiveSrcId];
      final tNode = routingNodesById[effectiveTgtId];
      if (sNode == null || tNode == null) continue;

      // Дедупликация параллельных внешних связей одной свёрнутой супер-ноды
      if (sCollapsedFrame != null || tCollapsedFrame != null) {
        final pairKey = '$effectiveSrcId->$effectiveTgtId';
        if (!seenCollapsedPairs.add(pairKey)) continue;
      }

      final effectiveEdge = (sCollapsedFrame != null || tCollapsedFrame != null)
          ? edge.copyWith(
              sourceId: effectiveSrcId,
              sourcePort: sCollapsedFrame != null
                  ? _autoBoundaryPort(sNode, tNode)
                  : edge.sourcePort,
              targetId: effectiveTgtId,
              targetPort: tCollapsedFrame != null
                  ? _autoBoundaryPort(tNode, sNode)
                  : edge.targetPort,
            )
          : edge;

      displayEdges.add(effectiveEdge);
      routes[effectiveEdge.id] = CanvasGeometry.computeEdgeRoute(
        sNode,
        tNode,
        effectiveEdge,
        nodesById: routingNodesById,
        nodeHeights: _nodeHeights,
      );
    }

    _cachedNodesRef = nodes;
    _cachedEdgesRef = edges;
    _cachedFramesRef = frames;
    _cachedHeightsVersion = _heightsVersion;
    _cachedRoutes = routes;
    _cachedDisplayEdges = displayEdges;
    return (routes: routes, displayEdges: displayEdges);
  }

  ({MindEdge edge, bool isTargetEnd})? _hitTestEdgeEndpoint(
    Offset screenPos,
    List<MindNode> nodes,
    List<MindEdge> edges,
    List<MindFrame> frames,
  ) {
    final worldPos = _screenToWorld(screenPos);
    final computed = _getOrComputeRoutes(nodes, edges, frames);
    final routes = computed.routes;
    final scale = CanvasGeometry.matrixScale(_transformController.value);
    final radius = (Platform.isAndroid ? 28.0 : 22.0) / scale;

    final collapsedIds = {
      for (final f in frames)
        if (f.isCollapsed) f.id,
    };
    final nodesById = {for (final n in nodes) n.id: n};

    ({MindEdge edge, bool isTargetEnd})? best;
    var bestDist = radius;

    for (final edge in edges) {
      final s = nodesById[edge.sourceId];
      final t = nodesById[edge.targetId];
      if (s == null || t == null) continue;
      // Виртуально переброшенные на супер-ноду стрелки не переподключаем, пока фрейм свёрнут
      if ((s.frameId != null && collapsedIds.contains(s.frameId)) ||
          (t.frameId != null && collapsedIds.contains(t.frameId))) {
        continue;
      }
      final route = routes[edge.id];
      if (route == null) continue;

      final tipDist = (worldPos - route.arrowTip).distance;
      if (tipDist < bestDist) {
        bestDist = tipDist;
        best = (edge: edge, isTargetEnd: true);
      }

      final startPt = route.isBezier
          ? route.p0
          : (route.points.isNotEmpty ? route.points.first : Offset.zero);
      final startDist = (worldPos - startPt).distance;
      if (startDist < bestDist) {
        bestDist = startDist;
        best = (edge: edge, isTargetEnd: false);
      }
    }
    return best;
  }

  MindEdge? _hitTestEdge(
    Offset screenPos,
    List<MindNode> nodes,
    List<MindEdge> edges,
    List<MindFrame> frames,
  ) {
    final worldPos = _screenToWorld(screenPos);
    final routes = _getOrComputeRoutes(nodes, edges, frames).routes;
    final scale = CanvasGeometry.matrixScale(_transformController.value);
    final threshold = (Platform.isAndroid ? 22.0 : 14.0) / scale;

    for (final edge in edges) {
      final route = routes[edge.id];
      if (route == null) continue;
      if (route.distanceTo(worldPos) <= threshold) {
        return edge;
      }
    }
    return null;
  }

  void _openEdgeEditor(MindEdge edge) {
    final notifier = ref.read(graphProvider.notifier);
    showEdgeEditor(
      context: context,
      edge: edge,
      onSave: notifier.updateEdge,
      onDelete: () => notifier.deleteEdge(edge.id),
    );
  }

  void _startAutoScrollIfNeeded(Offset localPos) {
    _lastPortDragLocal = localPos;
    const edgeMargin = 56.0;
    final nearEdge = localPos.dx < edgeMargin ||
        localPos.dx > _viewportSize.width - edgeMargin ||
        localPos.dy < edgeMargin ||
        localPos.dy > _viewportSize.height - edgeMargin;

    if (!nearEdge) {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = null;
      return;
    }

    _autoScrollTimer ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) {
        final pos = _lastPortDragLocal;
        if (pos == null || _draftStartWorld == null) {
          _autoScrollTimer?.cancel();
          _autoScrollTimer = null;
          return;
        }
        var dx = 0.0;
        var dy = 0.0;
        const speed = 10.0;
        if (pos.dx < edgeMargin) dx = speed;
        if (pos.dx > _viewportSize.width - edgeMargin) dx = -speed;
        if (pos.dy < edgeMargin) dy = speed;
        if (pos.dy > _viewportSize.height - edgeMargin) dy = -speed;
        if (dx == 0 && dy == 0) return;

        _panCameraByScreenDelta(Offset(dx, dy));
        if (mounted) {
          setState(() {
            _draftEndWorld = _screenToWorld(pos);
          });
        }
      },
    );
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _lastPortDragLocal = null;
  }

  void _openFrameEditor(MindFrame frame) {
    final notifier = ref.read(graphProvider.notifier);
    final board = ref.read(graphProvider).activeBoard;
    final memberCount =
        board.activeNodes.where((n) => n.frameId == frame.id).length;
    showFrameEditorDialog(
      context: context,
      frame: frame,
      memberCount: memberCount,
      onSave: (updated) => notifier.updateFrame(
        updated,
        nodeHeights: _nodeHeights,
      ),
      onToggleCollapse: () => notifier.toggleCollapseFrame(frame.id),
      onDelete: ({required deleteNodes}) => notifier.deleteFrame(
        frame.id,
        deleteContainedNodes: deleteNodes,
      ),
    );
  }

  ({MindFrame frame, bool hitCollapseButton, bool hitResizeCorner})?
      _hitTestExpandedFrame(
    Offset screenPos,
    List<MindFrame> frames,
    String? selectedFrameId,
  ) {
    final worldPos = _screenToWorld(screenPos);
    final scale = CanvasGeometry.matrixScale(_transformController.value);
    final resizeRadius = (Platform.isAndroid ? 28.0 : 18.0) / scale;

    // 1. Проверяем ручку ресайза правого нижнего угла выделенного фрейма
    if (selectedFrameId != null) {
      final sel = frames
          .where((f) => f.id == selectedFrameId && !f.isCollapsed)
          .firstOrNull;
      if (sel != null) {
        final corner = sel.worldRect.bottomRight;
        if ((worldPos - corner).distance <= resizeRadius) {
          return (
            frame: sel,
            hitCollapseButton: false,
            hitResizeCorner: true,
          );
        }
      }
    }

    // 2. Проверяем шапки развёрнутых фреймов (сверху вниз по порядку отрисовки)
    for (var i = frames.length - 1; i >= 0; i--) {
      final f = frames[i];
      if (f.isCollapsed) continue;
      final header = f.headerRect;
      if (header.contains(worldPos)) {
        final collapseZone = Rect.fromCenter(
          center: Offset(f.x + f.width - 18.0, f.y + MindFrame.headerHeight / 2),
          width: 34.0,
          height: MindFrame.headerHeight,
        );
        return (
          frame: f,
          hitCollapseButton: f.width > 120.0 && collapseZone.contains(worldPos),
          hitResizeCorner: false,
        );
      }
    }

    // 3. Проверяем клик по рамке развёрнутого фрейма (тонкая полоса у границ)
    final borderHit = (Platform.isAndroid ? 16.0 : 10.0) / scale;
    for (var i = frames.length - 1; i >= 0; i--) {
      final f = frames[i];
      if (f.isCollapsed) continue;
      final outer = f.worldRect.inflate(borderHit);
      final inner = f.worldRect.deflate(borderHit);
      if (outer.contains(worldPos) && !inner.contains(worldPos)) {
        return (
          frame: f,
          hitCollapseButton: false,
          hitResizeCorner: false,
        );
      }
    }
    return null;
  }

  void _showNodeContextMenu(MindNode node) {
    final notifier = ref.read(graphProvider.notifier);
    final workspace = ref.read(graphProvider);
    final assetStorage = ref.read(assetStorageProvider);
    final cs = Theme.of(context).colorScheme;
    final isFocused = workspace.focusedNodeId == node.id;
    final nodeTags = TagAndFocusUtils.extractNodeTags(node).toList();

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  isFocused
                      ? Symbols.filter_center_focus_rounded
                      : Symbols.center_focus_strong_rounded,
                  color: isFocused ? cs.tertiary : null,
                ),
                title: Text(
                  isFocused
                      ? 'Снять фокус с ветки'
                      : 'Подсветить ветку (предки и потомки)',
                ),
                subtitle: const Text('На ПК: Alt + клик по карточке'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  HapticFeedback.selectionClick();
                  notifier.toggleBranchFocus(node.id);
                },
              ),
              ListTile(
                leading: const Icon(Symbols.add_photo_alternate_rounded),
                title: const Text('Вставить картинку на холст'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_importImageNode());
                },
              ),
              ListTile(
                leading: const Icon(Symbols.dashboard_rounded),
                title: const Text('Создать портал на доску'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_showAddPortalDialog());
                },
              ),
              ListTile(
                leading: const Icon(Symbols.bolt_rounded),
                title: const Text('Командная палитра и глобальный поиск'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openCommandPalette();
                },
              ),
              ListTile(
                leading: const Icon(Symbols.workspaces_rounded),
                title: Text(
                  node.frameId != null
                      ? 'Отвязать от фрейма'
                      : 'Обернуть во фрейм',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  HapticFeedback.lightImpact();
                  if (node.frameId != null) {
                    notifier.updateNode(node.copyWith(clearFrameId: true));
                  } else {
                    if (!workspace.selectedNodeIds.contains(node.id)) {
                      notifier.selectNode(node.id);
                    }
                    notifier.addFrame(nodeHeights: _nodeHeights);
                  }
                },
              ),
              if (nodeTags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in nodeTags)
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('#$tag'),
                            selected: workspace.activeFilterTags.contains(tag),
                            onSelected: (_) {
                              notifier.toggleFilterTag(tag);
                              Navigator.of(ctx).pop();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ListTile(
                leading: const Icon(Symbols.edit_rounded),
                title: const Text('Редактировать заметку'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) => NodeEditorSheet(
                      node: node,
                      assetStorage: assetStorage,
                      onSave: notifier.updateNode,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Symbols.label_rounded),
                title: const Text('Сменить статус'),
                subtitle: Text('Текущий: ${node.status.label}'),
                onTap: () {
                  const values = NodeStatus.values;
                  final next = values[(node.status.index + 1) % values.length];
                  notifier.updateNode(node.copyWith(status: next));
                  Navigator.of(ctx).pop();
                },
              ),
              ListTile(
                leading: const Icon(Symbols.add_link_rounded),
                title: const Text('Создать связанную ноду'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  HapticFeedback.lightImpact();
                  final created = notifier.addConnectedNode(
                    sourceNodeId: node.id,
                    sourcePort: PortSide.right,
                    x: node.x + node.width + 110.0,
                    y: node.y,
                    targetPort: PortSide.left,
                  );
                  _centerCameraOn(
                    Offset(created.x + created.width / 2, created.y + 80),
                    animate: true,
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  Symbols.checklist_rounded,
                  fill: _multiSelectMode ? 1 : 0,
                ),
                title: Text(
                  _multiSelectMode
                      ? 'Выключить мультивыделение'
                      : 'Мультивыделение',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _multiSelectMode = !_multiSelectMode);
                  notifier.selectNode(node.id, additive: true);
                },
              ),
              ListTile(
                leading: Icon(Symbols.delete_rounded, color: cs.error),
                title: Text('Удалить ноду', style: TextStyle(color: cs.error)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.selectNode(node.id);
                  notifier.deleteSelected();
                },
              ),
              ListTile(
                leading: Icon(
                  node.isLocked
                      ? Symbols.lock_open_rounded
                      : Symbols.lock_rounded,
                ),
                title: Text(node.isLocked ? 'Открепить ноду' : 'Закрепить ноду'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.toggleLockNode(node.id);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCompactMoreMenu(bool showMinimap) {
    final notifier = ref.read(graphProvider.notifier);
    final workspace = ref.read(graphProvider);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Symbols.add_photo_alternate_rounded),
                title: const Text('Вставить картинку на холст'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_importImageNode());
                },
              ),
              ListTile(
                leading: const Icon(Symbols.dashboard_rounded),
                title: const Text('Создать портал на доску'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(_showAddPortalDialog());
                },
              ),
              ListTile(
                leading: const Icon(Symbols.bolt_rounded),
                title: const Text('Командная палитра и глобальный поиск'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openCommandPalette();
                },
              ),
              ListTile(
                leading: const Icon(Symbols.workspaces_rounded),
                title: Text(
                  workspace.selectedNodeIds.isNotEmpty
                      ? 'Обернуть выделение во фрейм (${workspace.selectedNodeIds.length})'
                      : 'Добавить фрейм-контейнер',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  HapticFeedback.lightImpact();
                  final centerWorld = _screenToWorld(
                    Offset(_viewportSize.width / 2, _viewportSize.height / 2),
                  );
                  notifier.addFrame(
                    x: centerWorld.dx - 260,
                    y: centerWorld.dy - 180,
                    nodeHeights: _nodeHeights,
                  );
                },
              ),
              if (workspace.hasSoftFilter)
                ListTile(
                  leading: const Icon(Symbols.filter_alt_off_rounded),
                  title: const Text('Сбросить фильтры и фокус ветки'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    notifier.clearSoftFilters();
                  },
                ),
              ListTile(
                leading: const Icon(Symbols.account_tree_rounded),
                title: const Text('Авто-раскладка графа'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.autoLayout();
                  final b = ref.read(graphProvider).activeBoard;
                  _fitGraphToScreen(
                    b.activeNodes,
                    frames: b.activeFrames,
                  );
                },
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.map_rounded),
                title: const Text('Миникарта'),
                value: showMinimap,
                onChanged: (v) {
                  setState(() => _showMinimapOverride = v);
                  Navigator.of(ctx).pop();
                },
              ),
              ListTile(
                leading: const Icon(Symbols.auto_awesome_rounded),
                title: const Text('Загрузить демо-граф (67 нод + фреймы)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  notifier.loadDemoGraph();
                  final b = ref.read(graphProvider).activeBoard;
                  _fitGraphToScreen(
                    b.activeNodes,
                    frames: b.activeFrames,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openThemeDialogFromDrawer() {
    _scaffoldKey.currentState?.closeEndDrawer();
    showDialog<void>(
      context: context,
      builder: (_) => const ThemeSettingsDialog(),
    );
  }

  void _openSyncSettingsFromDrawer() {
    _scaffoldKey.currentState?.closeEndDrawer();
    showSyncSettings(context);
  }

  void _openConflictsFromDrawer() {
    _scaffoldKey.currentState?.closeEndDrawer();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ConflictResolutionSheet(),
    );
  }

  Future<void> _importImageNode({Offset? worldPos}) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Импортировать картинку на холст',
      type: FileType.image,
    );
    if (files.isEmpty || files.first.path == null || !mounted) return;
    final assetStorage = ref.read(assetStorageProvider);
    try {
      final imported = await assetStorage.importLocalFile(files.first.path!);
      final att = NodeAttachment(
        id: _uuid.v4(),
        type: AttachmentType.file,
        label: imported.originalName,
        target: imported.assetName,
        isImage: true,
        showAsButton: false,
      );
      final targetPos = worldPos ?? _screenToWorld(_visibleCanvasCenter());
      ref.read(graphProvider.notifier).addImageNode(
            x: targetPos.dx - 160,
            y: targetPos.dy - 120,
            imageAttachment: att,
          );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось импортировать картинку: $e')),
      );
    }
  }

  Future<void> _pasteImageFromClipboard() async {
    if (!Platform.isWindows) return;
    final assetStorage = ref.read(assetStorageProvider);
    final att = await ClipboardImageService.importFromClipboard(assetStorage);
    if (att == null || !mounted) return;
    final targetPos = _screenToWorld(_visibleCanvasCenter());
    ref.read(graphProvider.notifier).addImageNode(
          x: targetPos.dx - 160,
          y: targetPos.dy - 120,
          imageAttachment: att,
        );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        content: Text('Картинка из буфера добавлена на холст'),
      ),
    );
  }

  Future<void> _showAddPortalDialog({Offset? worldPos}) async {
    final workspace = ref.read(graphProvider);
    final otherBoards = workspace.visibleBoards
        .where((b) => b.id != workspace.activeBoardId)
        .toList();
    if (otherBoards.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала создайте вторую доску в меню досок.'),
        ),
      );
      return;
    }

    final picked = await showDialog<({String id, String title})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Создать портал на доску'),
        content: SizedBox(
          width: 320,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: otherBoards.length,
            itemBuilder: (_, i) {
              final b = otherBoards[i];
              return ListTile(
                leading: const Icon(Symbols.dashboard_rounded),
                title: Text(b.title),
                subtitle: Text('${b.activeNodes.length} нод'),
                onTap: () => Navigator.of(ctx).pop((id: b.id, title: b.title)),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
        ],
      ),
    );

    if (picked == null || !mounted) return;
    final targetPos = worldPos ?? _screenToWorld(_visibleCanvasCenter());
    ref.read(graphProvider.notifier).addPortalNode(
          x: targetPos.dx - 124,
          y: targetPos.dy - 48,
          targetBoardId: picked.id,
          targetBoardTitle: picked.title,
        );
  }

  void _openBoardByIdOrName({String? boardId, String? boardName}) {
    final workspace = ref.read(graphProvider);
    final boards = workspace.visibleBoards;
    final target = boardId != null
        ? boards.where((b) => b.id == boardId).firstOrNull
        : (boardName != null
            ? boards
                .where(
                  (b) => b.title.trim().toLowerCase() ==
                      boardName.trim().toLowerCase(),
                )
                .firstOrNull
            : null);

    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            boardName != null
                ? 'Доска «$boardName» не найдена'
                : 'Связанная доска не найдена или удалена',
          ),
        ),
      );
      return;
    }

    ref.read(graphProvider.notifier).switchBoard(target.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final b = ref.read(graphProvider).activeBoard;
      _fitGraphToScreen(b.activeNodes, frames: b.activeFrames);
    });
  }

  Future<void> _exportCanvasToPng() async {
    final transparent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Экспорт холста в PNG'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(Symbols.grid_on_rounded),
              title: const Text('С фоном программы и точками'),
              subtitle: const Text('Как на экране: цвет текущей темы и сетка'),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            const SizedBox(height: 6),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(Symbols.texture_rounded),
              title: const Text('Без фона (прозрачный PNG)'),
              subtitle: const Text('Только карточки, фреймы и связи'),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
        ],
      ),
    );
    if (transparent == null || !mounted) return;

    final board = ref.read(graphProvider).activeBoard;
    final messenger = ScaffoldMessenger.of(context);
    final currentScale =
        CanvasGeometry.matrixScale(_transformController.value).clamp(0.2, 2.5);
    // Компенсируем отдаление камеры, чтобы текст и ноды рендерились чётко без мыла.
    final desiredRatio = (2.5 / currentScale).clamp(2.0, 8.0);

    if (transparent) {
      setState(() => _pngExportTransparent = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }

    try {
      final boundary = _canvasRepaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final maxDim = math.max(boundary.size.width, boundary.size.height);
      final safeMaxRatio =
          maxDim > 0 ? (12000.0 / maxDim).clamp(2.0, 8.0) : 4.0;
      final pixelRatio = math.min(desiredRatio, safeMaxRatio);

      final ok = await BoardExportService.exportCanvasPng(
        boundary: boundary,
        boardTitle: board.title,
        pixelRatio: pixelRatio,
      );
      if (ok && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              transparent
                  ? 'Холст экспортирован в PNG без фона'
                  : 'Холст экспортирован в PNG с фоном и сеткой',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Ошибка экспорта PNG: $e')),
        );
      }
    } finally {
      if (transparent && mounted) {
        setState(() => _pngExportTransparent = false);
      }
    }
  }

  void _deleteSelectedWithUndoFeedback() {
    final workspace = ref.read(graphProvider);
    final notifier = ref.read(graphProvider.notifier);
    final selectedCount = workspace.selectedNodeIds.length;
    final hasFrame = workspace.selectedFrameId != null;
    if (selectedCount == 0 && !hasFrame && workspace.selectedEdgeId == null) {
      return;
    }
    HapticFeedback.mediumImpact();
    notifier.deleteSelected();
    if (_multiSelectMode) {
      setState(() => _multiSelectMode = false);
    }
    if (selectedCount >= 2 && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text('Удалено нод: $selectedCount'),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: notifier.undo,
          ),
        ),
      );
    }
  }

  void _openCommandPalette() {
    final notifier = ref.read(graphProvider.notifier);
    showCommandPalette(
      context,
      callbacks: CommandPaletteCallbacks(
        onAddNode: () {
          final centerWorld = _screenToWorld(_visibleCanvasCenter());
          notifier.addNode(x: centerWorld.dx - 132, y: centerWorld.dy - 70);
        },
        onImportImageNode: () => unawaited(_importImageNode()),
        onAddPortalNode: () => unawaited(_showAddPortalDialog()),
        onAddFrame: () {
          final centerWorld = _screenToWorld(_visibleCanvasCenter());
          notifier.addFrame(
            x: centerWorld.dx - 290,
            y: centerWorld.dy - 200,
            nodeHeights: _nodeHeights,
          );
        },
        onFitToScreen: () {
          final b = ref.read(graphProvider).activeBoard;
          _fitGraphToScreen(b.activeNodes, frames: b.activeFrames);
        },
        onAutoLayout: () {
          notifier.autoLayout();
          final b = ref.read(graphProvider).activeBoard;
          _fitGraphToScreen(b.activeNodes, frames: b.activeFrames);
        },
        onExportMarkdown: () async {
          final messenger = ScaffoldMessenger.of(context);
          final ok = await BoardExportService.exportMarkdown(
            ref.read(graphProvider).activeBoard,
          );
          if (ok && mounted) {
            messenger.showSnackBar(
              const SnackBar(content: Text('Доска экспортирована в Markdown')),
            );
          }
        },
        onExportPng: () => unawaited(_exportCanvasToPng()),
        onReplayOnboarding: () => _startOnboarding(isReplay: true),
        onJumpToNode: (boardId, nodeId) {
          notifier.requestFocusCamera(boardId, [nodeId]);
        },
      ),
    );
  }

  void _scheduleFirstRunOnboarding() {
    if (_didScheduleFirstRunOnboarding) return;
    _didScheduleFirstRunOnboarding = true;

    // Запускаем после второго кадра, когда все GlobalKey и стартовая камера уже разложены.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isOnboardingActive) return;
      final settings = ref.read(settingsProvider);
      if (settings.onboardingCompletedV1) return;
      if (_scaffoldKey.currentState?.isDrawerOpen ?? false) return;
      if (_scaffoldKey.currentState?.isEndDrawerOpen ?? false) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;

      _startOnboarding(isReplay: false);
    });
  }

  void _replayOnboardingFromDrawer() {
    _closeContextMenu();
    // Выходим из режима редактирования ноды без сдвига камеры.
    FocusManager.instance.primaryFocus?.unfocus();
    _scaffoldKey.currentState?.closeEndDrawer();

    _onboardingReplayTimer?.cancel();
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final delay = disableAnim
        ? Duration.zero
        : const Duration(milliseconds: 280);
    _onboardingReplayTimer = Timer(delay, () {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startOnboarding(isReplay: true);
      });
    });
  }

  void _startOnboarding({required bool isReplay}) {
    if (!mounted) return;
    if (_isOnboardingActive) {
      _onboardingEntry?.remove();
      _onboardingEntry = null;
    }

    _closeContextMenu();
    _onboardingMode = _isDesktopLayoutActive
        ? OnboardingPlatformMode.desktop
        : OnboardingPlatformMode.mobile;

    final overlayState = Overlay.maybeOf(context, rootOverlay: true);
    if (overlayState == null) return;

    final entry = OverlayEntry(
      builder: (overlayContext) => OnboardingOverlay(
        platformMode: _onboardingMode,
        resolveTargetRect: _resolveOnboardingTargetRect,
        onPrepareTarget: _prepareOnboardingTarget,
        onClose: _closeOnboarding,
      ),
    );

    _onboardingEntry = entry;
    setState(() => _isOnboardingActive = true);
    overlayState.insert(entry);
  }

  void _closeOnboarding(OnboardingCloseReason reason) {
    _onboardingReplayTimer?.cancel();
    _onboardingEntry?.remove();
    _onboardingEntry = null;
    if (mounted) {
      setState(() => _isOnboardingActive = false);
    } else {
      _isOnboardingActive = false;
    }

    unawaited(ref.read(settingsProvider.notifier).setOnboardingCompletedV1(true));

    if (!mounted) return;

    _canvasFocusNode.requestFocus();

    if (reason == OnboardingCloseReason.skipped) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 3),
          content: Text(
            'Гайд пропущен — его можно снова открыть в Настройках',
          ),
        ),
      );
    }
  }

  Future<void> _prepareOnboardingTarget(OnboardingTargetId target) async {
    // Прокручиваем ТОЛЬКО скролл левого дока, никогда не трогаем холст.
    final GlobalKey? dockItemKey = switch (target) {
      OnboardingTargetId.desktopAddNode => _desktopAddNodeKey,
      OnboardingTargetId.desktopCameraBlock => _desktopCameraBlockKey,
      _ => null,
    };
    if (dockItemKey == null) return;
    final ctx = dockItemKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    await Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: disableAnim
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
  }

  Rect? _rectFromKey(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    final renderObject = ctx.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final size = renderObject.size;
    if (size.width <= 0 || size.height <= 0) return null;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return null;
    final rect = topLeft & size;
    final screen = MediaQuery.sizeOf(context);
    final screenRect = Offset.zero & screen;
    if (!rect.overlaps(screenRect)) return null;
    return rect;
  }

  Rect? _resolveVisibleCanvasNodeRect() {
    final board = ref.read(graphProvider).activeBoard;
    final activeNodes = board.activeNodes;
    if (activeNodes.isEmpty) return null;
    final collapsedFrameIds = {
      for (final f in board.activeFrames)
        if (f.isCollapsed) f.id,
    };
    final m = _transformController.value;
    final scale = CanvasGeometry.matrixScale(m);
    final tx = m.storage[12];
    final ty = m.storage[13];

    final safeBounds = Rect.fromLTRB(
      _isDesktopLayoutActive ? 88.0 : 16.0,
      76.0,
      math.max(120.0, _viewportSize.width - 24.0),
      math.max(120.0, _viewportSize.height - (_isDesktopLayoutActive ? 24.0 : 96.0)),
    );

    for (final n in activeNodes) {
      if (n.frameId != null && collapsedFrameIds.contains(n.frameId)) continue;
      final worldRect =
          CanvasGeometry.cardRect(n, actualHeight: _nodeHeights[n.id]);
      final screenRect = Rect.fromLTWH(
        worldRect.left * scale + tx,
        worldRect.top * scale + ty,
        worldRect.width * scale,
        worldRect.height * scale,
      );
      if (screenRect.width < 40 || screenRect.height < 30) continue;
      if (safeBounds.contains(screenRect.center)) {
        return screenRect.intersect(safeBounds);
      }
    }
    return null;
  }

  Rect? _resolveVisibleCanvasFrameRect() {
    final board = ref.read(graphProvider).activeBoard;
    final activeFrames = board.activeFrames;
    if (activeFrames.isEmpty) return null;
    final m = _transformController.value;
    final scale = CanvasGeometry.matrixScale(m);
    final tx = m.storage[12];
    final ty = m.storage[13];

    final safeBounds = Rect.fromLTRB(
      _isDesktopLayoutActive ? 88.0 : 16.0,
      76.0,
      math.max(120.0, _viewportSize.width - 24.0),
      math.max(120.0, _viewportSize.height - (_isDesktopLayoutActive ? 24.0 : 96.0)),
    );

    for (final f in activeFrames) {
      final worldRect = f.isCollapsed
          ? CanvasGeometry.collapsedFrameOuterRect(
              f,
              actualHeight: _nodeHeights[CanvasGeometry.superNodeProxyId(f.id)],
            )
          : f.worldRect;
      final screenRect = Rect.fromLTWH(
        worldRect.left * scale + tx,
        worldRect.top * scale + ty,
        worldRect.width * scale,
        worldRect.height * scale,
      );
      if (screenRect.width < 60 || screenRect.height < 40) continue;
      if (screenRect.overlaps(safeBounds)) {
        final clipped = screenRect.intersect(safeBounds);
        if (clipped.width >= 60 && clipped.height >= 40) {
          return clipped;
        }
      }
    }
    return null;
  }

  Rect? _resolveOnboardingTargetRect(OnboardingTargetId target) {
    if (!mounted) return null;
    switch (target) {
      case OnboardingTargetId.none:
        return null;
      case OnboardingTargetId.desktopDock:
        return _rectFromKey(_desktopDockKey);
      case OnboardingTargetId.desktopAddNode:
        final r = _rectFromKey(_desktopAddNodeKey);
        final dock = _rectFromKey(_desktopDockKey);
        if (r != null && (dock == null || dock.overlaps(r))) {
          return dock != null ? r.intersect(dock) : r;
        }
        return dock;
      case OnboardingTargetId.desktopCameraBlock:
        final r = _rectFromKey(_desktopCameraBlockKey);
        final dock = _rectFromKey(_desktopDockKey);
        if (r != null && (dock == null || dock.overlaps(r))) {
          return dock != null ? r.intersect(dock) : r;
        }
        return dock;
      case OnboardingTargetId.desktopSearch:
        return _rectFromKey(_desktopSearchKey);
      case OnboardingTargetId.desktopSettings:
        return _rectFromKey(_desktopSettingsKey);
      case OnboardingTargetId.minimap:
        return _rectFromKey(_minimapKey);
      case OnboardingTargetId.visibleNode:
        return _resolveVisibleCanvasNodeRect();
      case OnboardingTargetId.visibleFrame:
        return _resolveVisibleCanvasFrameRect();
      case OnboardingTargetId.mobileBottomDock:
        return _rectFromKey(_mobileBottomDockKey);
      case OnboardingTargetId.mobileAddNode:
        return _rectFromKey(_mobileAddNodeKey) ??
            _rectFromKey(_mobileBottomDockKey);
      case OnboardingTargetId.mobileSearch:
        return _rectFromKey(_mobileSearchKey);
      case OnboardingTargetId.mobileSettings:
        return _rectFromKey(_mobileSettingsKey);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(graphProvider);
    final syncState = ref.watch(syncProvider);
    final notifier = ref.read(graphProvider.notifier);
    final board = workspace.activeBoard;
    final activeNodes = board.activeNodes;
    final activeEdges = board.activeEdges;
    final activeFrames = board.activeFrames;
    final cs = Theme.of(context).colorScheme;
    final ext = Theme.of(context).extension<MindThemeExtension>();
    final mediaPadding = MediaQuery.paddingOf(context);

    // Регистрация диалога подтверждения спаривания на Windows
    if (Platform.isWindows) {
      final bridge = ref.read(syncProvider.notifier).bridgeService;
      if (bridge != null && bridge.pairingManager.onApprovalRequired == null) {
        bridge.pairingManager.onApprovalRequired = (req) async {
          if (!mounted) return false;
          final ok = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              title: const Text('Запрос на подключение телефона'),
              content: Text(
                req.isSasMode
                    ? 'Устройство: ${req.deviceName}\n\nПроверьте, что 6-символьный код SAS совпадает на обоих экранах:\n\n${req.fingerprintOrSas}'
                    : 'Устройство: ${req.deviceName}\nОтпечаток ключа: ${req.fingerprintOrSas}\n\nРазрешить доступ к доскам MemoNodes?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Отклонить'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(req.isSasMode ? 'Коды совпадают' : 'Разрешить'),
                ),
              ],
            ),
          );
          if (ok == true) {
            ref.read(syncProvider.notifier).refreshPairedDevices();
          }
          return ok ?? false;
        };
      }
    }

    // Обработка запроса фокусировки камеры из MCP (/boards/:id/focus)
    final focusReq = workspace.focusRequest;
    if (focusReq != null && focusReq.nonce != _lastHandledFocusNonce) {
      _lastHandledFocusNonce = focusReq.nonce;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final targets = focusReq.nodeIds.isEmpty
            ? activeNodes
            : activeNodes
                .where((n) => focusReq.nodeIds.contains(n.id))
                .toList();
        if (targets.isNotEmpty) {
          _fitGraphToScreen(targets);
        }
      });
    }

    final collapsedFrameIds = {
      for (final f in activeFrames)
        if (f.isCollapsed) f.id,
    };
    final membersByFrameId = <String, List<MindNode>>{};
    for (final n in activeNodes) {
      if (n.frameId != null) {
        membersByFrameId.putIfAbsent(n.frameId!, () => []).add(n);
      }
    }
    final frameMemberCounts = {
      for (final f in activeFrames)
        f.id: (membersByFrameId[f.id]?.length ?? 0),
    };

    final visibleNodes = _cullVisibleNodes(
      activeNodes,
      collapsedFrameIds: collapsedFrameIds,
    );
    final visibleCollapsedFrames = _cullVisibleCollapsedFrames(activeFrames);
    final routeData = _getOrComputeRoutes(activeNodes, activeEdges, activeFrames);
    final routesByEdgeId = routeData.routes;
    final displayEdges = routeData.displayEdges;

    // Вычисление мягкого приглушения (opacity 0.2) для #тегов, статусов и фокуса ветки
    final boardTags = TagAndFocusUtils.collectBoardTags(activeNodes);
    final dimmedNodeIds = <String>{};
    final dimmedEdgeIds = <String>{};
    final dimmedFrameIds = <String>{};

    if (workspace.hasSoftFilter) {
      Set<String>? branchNodeSet;
      if (workspace.focusedNodeId != null) {
        final branch = TagAndFocusUtils.computeBranchFocus(
          focusNodeId: workspace.focusedNodeId!,
          activeNodes: activeNodes,
          activeEdges: activeEdges,
        );
        branchNodeSet = branch.nodeIds;
      }

      final highlightedNodeIds = <String>{};
      for (final n in activeNodes) {
        var match = true;
        if (branchNodeSet != null && !branchNodeSet.contains(n.id)) {
          match = false;
        }
        if (match && workspace.activeFilterStatuses.isNotEmpty) {
          if (!workspace.activeFilterStatuses.contains(n.status)) {
            match = false;
          }
        }
        if (match && workspace.activeFilterTags.isNotEmpty) {
          final tags = TagAndFocusUtils.extractNodeTags(n);
          if (!tags.any(workspace.activeFilterTags.contains)) {
            match = false;
          }
        }
        if (match) {
          highlightedNodeIds.add(n.id);
        } else {
          dimmedNodeIds.add(n.id);
        }
      }

      final realEdgeById = {for (final e in activeEdges) e.id: e};
      for (final de in displayEdges) {
        final orig = realEdgeById[de.id] ?? de;
        if (!highlightedNodeIds.contains(orig.sourceId) ||
            !highlightedNodeIds.contains(orig.targetId)) {
          dimmedEdgeIds.add(de.id);
        }
      }

      for (final f in activeFrames) {
        final members = membersByFrameId[f.id] ?? const <MindNode>[];
        if (members.isEmpty ||
            !members.any((m) => highlightedNodeIds.contains(m.id))) {
          dimmedFrameIds.add(f.id);
        }
      }
    }

    final disableInteractivePan = _isDraggingNode ||
        _resizingNodeId != null ||
        _draggingFrame != null ||
        _draftStartWorld != null ||
        _reconnectingEdge != null ||
        _marqueeRectScreen != null;

    final hasActiveSelection = workspace.selectedNodeIds.isNotEmpty ||
        workspace.selectedEdgeId != null ||
        workspace.selectedFrameId != null ||
        _multiSelectMode;
    final isSearchOpen =
        _searchController.isAttached && _searchController.isOpen;
    final isDrawerOpen = _scaffoldKey.currentState?.isDrawerOpen ?? false;
    final isEndDrawerOpen =
        _scaffoldKey.currentState?.isEndDrawerOpen ?? false;
    final canPopNow = !_isOnboardingActive &&
        !isSearchOpen &&
        !isDrawerOpen &&
        !isEndDrawerOpen &&
        !hasActiveSelection &&
        !workspace.hasSoftFilter;

    return PopScope(
      canPop: canPopNow,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isOnboardingActive) {
          _closeOnboarding(OnboardingCloseReason.skipped);
          return;
        }
        if (_searchController.isAttached && _searchController.isOpen) {
          _searchController.closeView(null);
          return;
        }
        if (_scaffoldKey.currentState?.isEndDrawerOpen ?? false) {
          _scaffoldKey.currentState?.closeEndDrawer();
          return;
        }
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (hasActiveSelection) {
          setState(() => _multiSelectMode = false);
          notifier.clearSelection();
          return;
        }
        if (workspace.hasSoftFilter) {
          notifier.clearSoftFilters();
        }
      },
      child: Focus(
        focusNode: _canvasFocusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          key: _scaffoldKey,
          drawer: BoardsDrawer(onExportPng: _exportCanvasToPng),
          endDrawer: SettingsEndDrawer(
            onOpenThemeDialog: _openThemeDialogFromDrawer,
            onOpenSyncSettings: _openSyncSettingsFromDrawer,
            onOpenConflicts: _openConflictsFromDrawer,
            onReplayOnboarding: _replayOnboardingFromDrawer,
          ),
          drawerEnableOpenDragGesture: false,
          endDrawerEnableOpenDragGesture: false,
          onDrawerChanged: (_) => setState(() {}),
          onEndDrawerChanged: (_) => setState(() {}),
          backgroundColor: cs.surface,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final currentSize =
                  Size(constraints.maxWidth, constraints.maxHeight);
              _handleViewportResize(currentSize);

              final isCompact = constraints.maxWidth < 600;
              final isShort = constraints.maxHeight < 500;
              final isTouchDevice = Platform.isAndroid;
              final isDesktopLayout = !isTouchDevice && !isCompact;
              final showMinimap =
                  _showMinimapOverride ?? (!isCompact && !isShort);
              final topPad = mediaPadding.top + (isShort ? 6.0 : 12.0);
              final leftPad = math.max(mediaPadding.left, 12.0);
              final rightPad = math.max(mediaPadding.right, 12.0);
              final bottomPad = math.max(mediaPadding.bottom, 12.0);

              final worldCanvas = NotificationListener<ScrollNotification>(
                onNotification: (_) => true,
                child: SizedBox(
                  width: CanvasGeometry.virtualSize,
                  height: CanvasGeometry.virtualSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final frame in visibleCollapsedFrames)
                        Positioned(
                          key: ValueKey('super_${frame.id}'),
                          left: frame.x,
                          top: frame.y,
                          child: FrameSuperNodeCard(
                            frame: frame,
                            memberNodes: membersByFrameId[frame.id] ??
                                const <MindNode>[],
                            isSelected:
                                workspace.selectedFrameId == frame.id,
                            isDimmed: dimmedFrameIds.contains(frame.id),
                            onSelect: () => notifier.selectFrame(frame.id),
                            onExpand: () =>
                                notifier.toggleCollapseFrame(frame.id),
                            onOpenMenu: () => _openFrameEditor(frame),
                            onDragStart: () {
                              notifier.selectFrame(frame.id);
                              _beforeFrameTransformFrames = board.frames;
                              _beforeFrameTransformNodes = board.nodes;
                              _frameStartRectWorld = frame.worldRect;
                              _frameMemberStartPositions = {
                                for (final n in activeNodes)
                                  if (n.frameId == frame.id)
                                    n.id: (x: n.x, y: n.y),
                              };
                              _dragAccumulatedDelta = Offset.zero;
                              setState(() {
                                _draggingFrame = frame;
                                _isResizingFrame = false;
                              });
                            },
                            onDragUpdate: (delta) {
                              if (_frameStartRectWorld == null) return;
                              _dragAccumulatedDelta += delta;
                              final memberNext =
                                  <String, ({double x, double y})>{};
                              for (final entry
                                  in (_frameMemberStartPositions ?? const {})
                                      .entries) {
                                memberNext[entry.key] = (
                                  x: entry.value.x + _dragAccumulatedDelta.dx,
                                  y: entry.value.y + _dragAccumulatedDelta.dy,
                                );
                              }
                              notifier.moveFrameLive(
                                frameId: frame.id,
                                frameX: _frameStartRectWorld!.left +
                                    _dragAccumulatedDelta.dx,
                                frameY: _frameStartRectWorld!.top +
                                    _dragAccumulatedDelta.dy,
                                memberPositions: memberNext,
                              );
                            },
                            onDragEnd: () {
                              if (_beforeFrameTransformFrames != null &&
                                  _beforeFrameTransformNodes != null) {
                                notifier.commitFrameTransform(
                                  frameId: frame.id,
                                  beforeFrames: _beforeFrameTransformFrames!,
                                  beforeNodes: _beforeFrameTransformNodes!,
                                  nodeHeights: _nodeHeights,
                                );
                              }
                              setState(() {
                                _draggingFrame = null;
                                _frameStartRectWorld = null;
                                _beforeFrameTransformFrames = null;
                                _beforeFrameTransformNodes = null;
                                _frameMemberStartPositions = null;
                                _dragAccumulatedDelta = Offset.zero;
                              });
                            },
                            onHeightChanged: (h) {
                              final proxyId = CanvasGeometry.superNodeProxyId(
                                frame.id,
                              );
                              if ((_nodeHeights[proxyId] ?? 0) != h) {
                                _nodeHeights[proxyId] = h;
                                _heightsVersion++;
                                setState(() {});
                              }
                            },
                          ),
                        ),
                      for (final node in visibleNodes)
                        Positioned(
                          key: ValueKey(node.id),
                          left: node.x,
                          top: node.y,
                          child: NodeCard(
                            node: node,
                            assetStorage: ref.read(assetStorageProvider),
                            isSelected: workspace.selectedNodeIds
                                .contains(node.id),
                            isDimmed: dimmedNodeIds.contains(node.id),
                            isFocusAnchor: workspace.focusedNodeId == node.id,
                            activeFilterTags: workspace.activeFilterTags,
                            onTapTag: notifier.toggleFilterTag,
                            editTrigger: _nodeEditTriggers[node.id] ?? 0,
                            onEditingCompleted: () =>
                                _canvasFocusNode.requestFocus(),
                            onSelect: () {
                              final isAlt =
                                  HardwareKeyboard.instance.isAltPressed;
                              if (isAlt) {
                                HapticFeedback.selectionClick();
                                notifier.toggleBranchFocus(node.id);
                                return;
                              }
                              final isShift =
                                  HardwareKeyboard.instance.isShiftPressed;
                              notifier.selectNode(
                                node.id,
                                additive: isShift || _multiSelectMode,
                              );
                            },
                            onLongPress: () => _showNodeContextMenu(node),
                            onDragStart: () {
                              if (!workspace.selectedNodeIds
                                  .contains(node.id)) {
                                notifier.selectNode(node.id);
                              }
                              final selectedIds =
                                  ref.read(graphProvider).selectedNodeIds;
                              _beforeDragNodes = board.nodes;
                              _dragStartPositions = {
                                for (final n in board.nodes)
                                  if (selectedIds.contains(n.id))
                                    n.id: (x: n.x, y: n.y),
                              };
                              _dragAccumulatedDelta = Offset.zero;
                              setState(() {
                                _isDraggingNode = true;
                                _snapGuides = const [];
                              });
                            },
                            onDragUpdate: (delta) {
                              if (_dragStartPositions == null) return;
                              _dragAccumulatedDelta += delta;

                              var snapDx = 0.0;
                              var snapDy = 0.0;
                              final guides = <({Offset start, Offset end})>[];

                              final isAltPressed =
                                  HardwareKeyboard.instance.isAltPressed;
                              if (isAltPressed) {
                                final anchorStart =
                                    _dragStartPositions![node.id];
                                if (anchorStart != null) {
                                  final rawNode = node.copyWith(
                                    x: anchorStart.x +
                                        _dragAccumulatedDelta.dx,
                                    y: anchorStart.y +
                                        _dragAccumulatedDelta.dy,
                                  );
                                  final rawRect = CanvasGeometry.cardRect(
                                    rawNode,
                                    actualHeight: _nodeHeights[node.id],
                                  );
                                  final scale = CanvasGeometry.matrixScale(
                                      _transformController.value);
                                  final threshold =
                                      (12.0 / scale).clamp(8.0, 24.0);

                                  double bestDxAbs = threshold;
                                  double? matchedX;
                                  Rect? matchedXRect;

                                  double bestDyAbs = threshold;
                                  double? matchedY;
                                  Rect? matchedYRect;

                                  for (final other in board.nodes) {
                                    if (_dragStartPositions!
                                        .containsKey(other.id)) {
                                      continue;
                                    }
                                    final oRect = CanvasGeometry.cardRect(
                                      other,
                                      actualHeight: _nodeHeights[other.id],
                                    );

                                    final xPairs = [
                                      (rawRect.left, oRect.left),
                                      (rawRect.right, oRect.right),
                                      (rawRect.center.dx, oRect.center.dx),
                                      (rawRect.left, oRect.right),
                                      (rawRect.right, oRect.left),
                                    ];
                                    for (final (srcX, tgtX) in xPairs) {
                                      final diff = tgtX - srcX;
                                      if (diff.abs() < bestDxAbs) {
                                        bestDxAbs = diff.abs();
                                        snapDx = diff;
                                        matchedX = tgtX;
                                        matchedXRect = oRect;
                                      }
                                    }

                                    final yPairs = [
                                      (rawRect.top, oRect.top),
                                      (rawRect.bottom, oRect.bottom),
                                      (rawRect.center.dy, oRect.center.dy),
                                      (rawRect.top, oRect.bottom),
                                      (rawRect.bottom, oRect.top),
                                    ];
                                    for (final (srcY, tgtY) in yPairs) {
                                      final diff = tgtY - srcY;
                                      if (diff.abs() < bestDyAbs) {
                                        bestDyAbs = diff.abs();
                                        snapDy = diff;
                                        matchedY = tgtY;
                                        matchedYRect = oRect;
                                      }
                                    }
                                  }

                                  final snappedRect = rawRect
                                      .shift(Offset(snapDx, snapDy));

                                  if (matchedX != null &&
                                      matchedXRect != null) {
                                    final minY = snappedRect.top <
                                            matchedXRect.top
                                        ? snappedRect.top
                                        : matchedXRect.top;
                                    final maxY = snappedRect.bottom >
                                            matchedXRect.bottom
                                        ? snappedRect.bottom
                                        : matchedXRect.bottom;
                                    guides.add((
                                      start: Offset(matchedX, minY - 28),
                                      end: Offset(matchedX, maxY + 28),
                                    ));
                                  }

                                  if (matchedY != null &&
                                      matchedYRect != null) {
                                    final minX = snappedRect.left <
                                            matchedYRect.left
                                        ? snappedRect.left
                                        : matchedYRect.left;
                                    final maxX = snappedRect.right >
                                            matchedYRect.right
                                        ? snappedRect.right
                                        : matchedYRect.right;
                                    guides.add((
                                      start: Offset(minX - 28, matchedY),
                                      end: Offset(maxX + 28, matchedY),
                                    ));
                                  }
                                }
                              }

                              final nextPos =
                                  <String, ({double x, double y})>{};
                              for (final entry
                                  in _dragStartPositions!.entries) {
                                nextPos[entry.key] = (
                                  x: entry.value.x +
                                      _dragAccumulatedDelta.dx +
                                      snapDx,
                                  y: entry.value.y +
                                      _dragAccumulatedDelta.dy +
                                      snapDy,
                                );
                              }
                              if (_snapGuides.isNotEmpty || guides.isNotEmpty) {
                                setState(() => _snapGuides = guides);
                              }
                              notifier.moveNodesLive(nextPos);
                            },
                            onDragEnd: () {
                              if (_beforeDragNodes != null) {
                                notifier.commitNodesMove(
                                  _beforeDragNodes!,
                                  nodeHeights: _nodeHeights,
                                );
                              }
                              _beforeDragNodes = null;
                              _dragStartPositions = null;
                              _dragAccumulatedDelta = Offset.zero;
                              setState(() {
                                _isDraggingNode = false;
                                _snapGuides = const [];
                              });
                            },
                            onUpdateNode: notifier.updateNode,
                            onToggleCollapse: () =>
                                notifier.toggleCollapseNode(node.id),
                            onPortDragStart: (side, globalPos) {
                              if (_reconnectingEdge != null) return;
                              final startWorld = CanvasGeometry.portPosition(
                                node,
                                side,
                                actualHeight: _nodeHeights[node.id],
                              );
                              setState(() {
                                _draftSourceId = node.id;
                                _draftSourcePort = side;
                                _draftStartWorld = startWorld;
                                _draftEndWorld = startWorld;
                              });
                            },
                            onPortDragUpdate: (globalPos) {
                              if (_reconnectingEdge != null) return;
                              final box =
                                  context.findRenderObject() as RenderBox?;
                              if (box == null) return;
                              final local = box.globalToLocal(globalPos);
                              _startAutoScrollIfNeeded(local);
                              setState(() {
                                _draftEndWorld = _screenToWorld(local);
                              });
                            },
                            onPortDragEnd: (globalPos) {
                              _stopAutoScroll();
                              if (_reconnectingEdge != null) return;
                              final box =
                                  context.findRenderObject() as RenderBox?;
                              final endWorld = box != null
                                  ? _screenToWorld(
                                      box.globalToLocal(globalPos),
                                    )
                                  : _draftEndWorld;

                              if (_draftSourceId != null &&
                                  _draftSourcePort != null &&
                                  endWorld != null) {
                                MindNode? hitNode;
                                for (final candidate in activeNodes) {
                                  if (candidate.id == _draftSourceId) continue;
                                  if (candidate.frameId != null &&
                                      collapsedFrameIds.contains(
                                        candidate.frameId,
                                      )) {
                                    continue;
                                  }
                                  final rect = CanvasGeometry.outerRect(
                                    candidate,
                                    actualHeight: _nodeHeights[candidate.id],
                                  ).inflate(16.0);
                                  if (rect.contains(endWorld)) {
                                    hitNode = candidate;
                                    break;
                                  }
                                }

                                if (hitNode != null) {
                                  HapticFeedback.mediumImpact();
                                  notifier.addEdge(
                                    sourceId: _draftSourceId!,
                                    sourcePort: _draftSourcePort!,
                                    targetId: hitNode.id,
                                    targetPort:
                                        _closestPort(hitNode, endWorld),
                                  );
                                } else {
                                  HapticFeedback.lightImpact();
                                  notifier.addConnectedNode(
                                    sourceNodeId: _draftSourceId!,
                                    sourcePort: _draftSourcePort!,
                                    x: endWorld.dx - 132,
                                    y: endWorld.dy - 60,
                                  );
                                }
                              }

                              setState(() {
                                _draftSourceId = null;
                                _draftSourcePort = null;
                                _draftStartWorld = null;
                                _draftEndWorld = null;
                              });
                            },
                            onHeightChanged: (h) {
                              if ((_nodeHeights[node.id] ?? 0) != h) {
                                _nodeHeights[node.id] = h;
                                _heightsVersion++;
                                setState(() {});
                              }
                            },
                            onResizeStart: () {
                              setState(() {
                                _resizingNodeId = node.id;
                                _beforeResizeNodes = board.nodes;
                                _resizeStartWidth = node.width;
                                _resizeAccumulatedDx = 0.0;
                              });
                            },
                            onResizeUpdate: (dx) {
                              if (_resizingNodeId != node.id) return;
                              final scale = CanvasGeometry.matrixScale(
                                _transformController.value,
                              );
                              _resizeAccumulatedDx += dx / scale;
                              notifier.resizeNodeLive(
                                node.id,
                                _resizeStartWidth + _resizeAccumulatedDx,
                              );
                            },
                            onResizeEnd: () {
                              if (_resizingNodeId == node.id &&
                                  _beforeResizeNodes != null) {
                                notifier.commitNodeResize(
                                  node.id,
                                  _beforeResizeNodes!,
                                );
                              }
                              setState(() {
                                _resizingNodeId = null;
                                _beforeResizeNodes = null;
                                _resizeAccumulatedDx = 0.0;
                              });
                            },
                            onOpenPortal: node.isPortalNode
                                ? () => _openBoardByIdOrName(
                                      boardId: node.linkedBoardId,
                                      boardName: node.title,
                                    )
                                : null,
                            onOpenBoardLink: (boardName) =>
                                _openBoardByIdOrName(boardName: boardName),
                          ),
                        ),
                    ],
                  ),
                ),
              );

              return Stack(
                children: [
                  // 1-2. Холст (фон + ноды) в RepaintBoundary для чистого экспорта в PNG
                  Positioned.fill(
                    child: RepaintBoundary(
                      key: _canvasRepaintKey,
                      child: ColoredBox(
                        color: _pngExportTransparent
                            ? cs.surface.withValues(alpha: 0.0)
                            : cs.surface,
                        child: Stack(
                          children: [
                            // 1. Экранный CustomPainter под статус-баром и панелью жестов (Edge-to-Edge)
                            Positioned.fill(
                              child: AnimatedBuilder(
                                animation: _transformController,
                                builder: (context, _) {
                                  return CustomPaint(
                                    painter: CanvasBackgroundPainter(
                                      matrix: _transformController.value,
                                      edges: displayEdges,
                                      routesByEdgeId: routesByEdgeId,
                                      selectedEdgeId: workspace.selectedEdgeId,
                                      frames: activeFrames,
                                      frameMemberCounts: frameMemberCounts,
                                      selectedFrameId: workspace.selectedFrameId,
                                      dimmedEdgeIds: dimmedEdgeIds,
                                      dimmedFrameIds: dimmedFrameIds,
                                      colorScheme: cs,
                                      themeExtension: ext,
                                      hiddenEdgeId: _hasDraggedReconnectingEdge
                                          ? _reconnectingEdge?.id
                                          : null,
                                      draftStart: _draftStartWorld,
                                      draftEnd: _draftEndWorld,
                                      draftSourcePort: _draftSourcePort,
                                      marqueeRectScreen: _marqueeRectScreen,
                                      snapGuides: _snapGuides,
                                      showGrid: !_pngExportTransparent,
                                    ),
                                  );
                                },
                              ),
                            ),

                          // 2. Слой жестов, мышиной навигации и холста
                          Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerSignal: (event) {
                        if (isTouchDevice) return;
                        if (event is PointerScrollEvent) {
                          _closeContextMenu();
                          final isCtrl =
                              HardwareKeyboard.instance.isControlPressed ||
                                  HardwareKeyboard.instance.isMetaPressed;
                          final isShift =
                              HardwareKeyboard.instance.isShiftPressed;
                          if (isCtrl) {
                            final factor =
                                math.exp(-event.scrollDelta.dy * 0.0015);
                            _zoomCameraAt(event.localPosition, factor);
                          } else if (isShift) {
                            final rawDelta = event.scrollDelta.dx.abs() > 0.01
                                ? event.scrollDelta.dx
                                : event.scrollDelta.dy;
                            _panCameraByScreenDelta(Offset(-rawDelta, 0));
                          } else {
                            _panCameraByScreenDelta(
                              Offset(
                                -event.scrollDelta.dx,
                                -event.scrollDelta.dy,
                              ),
                            );
                          }
                        } else if (event is PointerScaleEvent) {
                          _closeContextMenu();
                          _zoomCameraAt(event.localPosition, event.scale);
                        }
                      },
                      onPointerPanZoomStart: (event) {
                        if (isTouchDevice) return;
                        _closeContextMenu();
                        _cancelCameraAnimation();
                        _lastTrackpadScale = 1.0;
                      },
                      onPointerPanZoomUpdate: (event) {
                        if (isTouchDevice) return;
                        if (event.panDelta != Offset.zero) {
                          _panCameraByScreenDelta(event.panDelta);
                        }
                        if ((event.scale - _lastTrackpadScale).abs() > 0.001) {
                          _zoomCameraAt(
                            event.localPosition,
                            event.scale / _lastTrackpadScale,
                          );
                          _lastTrackpadScale = event.scale;
                        }
                      },
                      onPointerDown: (event) {
                        if (!isTouchDevice &&
                            event.buttons == kSecondaryMouseButton) {
                          _openContextMenuAt(
                            event.localPosition,
                            activeNodes,
                            activeEdges,
                            activeFrames,
                            collapsedFrameIds,
                          );
                          return;
                        }
                        _closeContextMenu();
                        final isLiveSpacePressed = HardwareKeyboard.instance
                            .isLogicalKeyPressed(LogicalKeyboardKey.space);
                        if (!isTouchDevice &&
                            (event.buttons == kMiddleMouseButton ||
                                (isLiveSpacePressed &&
                                    event.buttons == kPrimaryMouseButton))) {
                          _cancelCameraAnimation();
                          setState(() => _isMiddleOrSpacePanning = true);
                          return;
                        }
                        if (event.buttons == kPrimaryMouseButton &&
                            !_isDraggingNode &&
                            _draggingFrame == null &&
                            _draftStartWorld == null) {
                          final worldPos = _screenToWorld(event.localPosition);

                          final hitCollapsedSuperNode = activeFrames.any((f) {
                            if (!f.isCollapsed) return false;
                            final proxyId =
                                CanvasGeometry.superNodeProxyId(f.id);
                            final rect = CanvasGeometry.collapsedFrameOuterRect(
                              f,
                              actualHeight: _nodeHeights[proxyId],
                            );
                            return rect.contains(worldPos);
                          });
                          if (hitCollapsedSuperNode) return;

                          final hitCardBody = activeNodes.any((n) {
                            if (n.frameId != null &&
                                collapsedFrameIds.contains(n.frameId)) {
                              return false;
                            }
                            final rect = CanvasGeometry.cardRect(
                              n,
                              actualHeight: _nodeHeights[n.id],
                            );
                            return rect.contains(worldPos);
                          });
                          if (hitCardBody) return;

                          final hitEndpoint = _hitTestEdgeEndpoint(
                            event.localPosition,
                            activeNodes,
                            activeEdges,
                            activeFrames,
                          );
                          if (hitEndpoint != null) {
                            final edge = hitEndpoint.edge;
                            final isTarget = hitEndpoint.isTargetEnd;
                            final fixedNodeId =
                                isTarget ? edge.sourceId : edge.targetId;
                            final fixedPort =
                                isTarget ? edge.sourcePort : edge.targetPort;
                            final fixedNode = activeNodes
                                .where((n) => n.id == fixedNodeId)
                                .firstOrNull;
                            if (fixedNode != null) {
                              final fixedPos = CanvasGeometry.portPosition(
                                fixedNode,
                                fixedPort,
                                actualHeight: _nodeHeights[fixedNode.id],
                              );
                              HapticFeedback.selectionClick();
                              notifier.selectEdge(edge.id);
                              setState(() {
                                _reconnectingEdge = edge;
                                _reconnectingTargetEnd = isTarget;
                                _edgePointerDownScreen = event.localPosition;
                                _hasDraggedReconnectingEdge = false;
                                _draftSourcePort = fixedPort;
                                _draftStartWorld = fixedPos;
                                _draftEndWorld = worldPos;
                              });
                              return;
                            }
                          }

                          final hitAnyNode = activeNodes.any((n) {
                            if (n.frameId != null &&
                                collapsedFrameIds.contains(n.frameId)) {
                              return false;
                            }
                            final rect = CanvasGeometry.outerRect(
                              n,
                              actualHeight: _nodeHeights[n.id],
                            );
                            return rect.contains(worldPos);
                          });
                          if (hitAnyNode) return;

                          final hitEdge = _hitTestEdge(
                            event.localPosition,
                            activeNodes,
                            activeEdges,
                            activeFrames,
                          );
                          if (hitEdge != null) {
                            notifier.selectEdge(hitEdge.id);
                            _openEdgeEditor(hitEdge);
                            return;
                          }

                          final hitFrame = _hitTestExpandedFrame(
                            event.localPosition,
                            activeFrames,
                            workspace.selectedFrameId,
                          );
                          if (hitFrame != null) {
                            final targetFrame = hitFrame.frame;
                            notifier.selectFrame(targetFrame.id);
                            if (hitFrame.hitCollapseButton) {
                              HapticFeedback.lightImpact();
                              notifier.toggleCollapseFrame(targetFrame.id);
                              return;
                            }

                            final now = DateTime.now();
                            if (!hitFrame.hitResizeCorner &&
                                _lastFrameHeaderTapId == targetFrame.id &&
                                _lastFrameHeaderTapTime != null &&
                                now.difference(_lastFrameHeaderTapTime!) <
                                    const Duration(milliseconds: 320)) {
                              _lastFrameHeaderTapId = null;
                              _lastFrameHeaderTapTime = null;
                              _openFrameEditor(targetFrame);
                              return;
                            }
                            _lastFrameHeaderTapId = targetFrame.id;
                            _lastFrameHeaderTapTime = now;

                            if (targetFrame.isLocked) {
                              return;
                            }

                            setState(() {
                              _draggingFrame = targetFrame;
                              _isResizingFrame = hitFrame.hitResizeCorner;
                              _framePointerStartScreen = event.localPosition;
                              _frameStartRectWorld = targetFrame.worldRect;
                              _beforeFrameTransformFrames = board.frames;
                              _beforeFrameTransformNodes = board.nodes;
                              _frameMemberStartPositions = {
                                for (final n in activeNodes)
                                  if (n.frameId == targetFrame.id)
                                    n.id: (x: n.x, y: n.y),
                              };
                            });
                            return;
                          }

                          _canvasFocusNode.requestFocus();
                          if (isDesktopLayout &&
                              _isSearchExpanded &&
                              _searchController.text.trim().isEmpty) {
                            setState(() => _isSearchExpanded = false);
                          }
                          if (isTouchDevice) {
                            // Двойной тап по пустому месту -> создать ноду
                            final now = DateTime.now();
                            if (_lastEmptyTapTime != null &&
                                _lastEmptyTapPos != null &&
                                now.difference(_lastEmptyTapTime!) <
                                    const Duration(milliseconds: 300) &&
                                (event.localPosition - _lastEmptyTapPos!)
                                        .distance <
                                    36.0) {
                              _lastEmptyTapTime = null;
                              _lastEmptyTapPos = null;
                              HapticFeedback.lightImpact();
                              notifier.addNode(
                                x: worldPos.dx - 132,
                                y: worldPos.dy - 60,
                              );
                            } else {
                              _lastEmptyTapTime = now;
                              _lastEmptyTapPos = event.localPosition;
                              notifier.clearSelection();
                            }
                          } else {
                            notifier.clearSelection();
                            setState(() {
                              _marqueeStartScreen = event.localPosition;
                              _marqueeRectScreen = Rect.fromPoints(
                                event.localPosition,
                                event.localPosition,
                              );
                            });
                          }
                        }
                      },
                      onPointerMove: (event) {
                        if (_isMiddleOrSpacePanning) {
                          if (event.buttons == 0) {
                            setState(() => _isMiddleOrSpacePanning = false);
                            return;
                          }
                          _panCameraByScreenDelta(event.delta);
                        } else if (_reconnectingEdge != null) {
                          final moved = _edgePointerDownScreen != null &&
                              (event.localPosition - _edgePointerDownScreen!)
                                      .distance >
                                  5.0;
                          _startAutoScrollIfNeeded(event.localPosition);
                          setState(() {
                            if (moved) _hasDraggedReconnectingEdge = true;
                            _draftEndWorld = _screenToWorld(event.localPosition);
                          });
                        } else if (_draggingFrame != null &&
                            _framePointerStartScreen != null &&
                            _frameStartRectWorld != null) {
                          final scale = CanvasGeometry.matrixScale(
                              _transformController.value);
                          final worldDelta = (event.localPosition -
                                  _framePointerStartScreen!) /
                              scale;
                          final startRect = _frameStartRectWorld!;
                          if (_isResizingFrame) {
                            final newW = math.max(
                              MindFrame.minWidth,
                              startRect.width + worldDelta.dx,
                            );
                            final newH = math.max(
                              MindFrame.minHeight,
                              startRect.height + worldDelta.dy,
                            );
                            notifier.resizeFrameLive(
                              frameId: _draggingFrame!.id,
                              newRect: Rect.fromLTWH(
                                startRect.left,
                                startRect.top,
                                newW,
                                newH,
                              ),
                            );
                          } else {
                            final memberNext =
                                <String, ({double x, double y})>{};
                            for (final entry
                                in (_frameMemberStartPositions ?? const {})
                                    .entries) {
                              memberNext[entry.key] = (
                                x: entry.value.x + worldDelta.dx,
                                y: entry.value.y + worldDelta.dy,
                              );
                            }
                            notifier.moveFrameLive(
                              frameId: _draggingFrame!.id,
                              frameX: startRect.left + worldDelta.dx,
                              frameY: startRect.top + worldDelta.dy,
                              memberPositions: memberNext,
                            );
                          }
                        } else if (_marqueeStartScreen != null) {
                          setState(() {
                            _marqueeRectScreen = Rect.fromPoints(
                              _marqueeStartScreen!,
                              event.localPosition,
                            );
                          });
                        }
                      },
                      onPointerUp: (event) {
                        _stopAutoScroll();
                        if (_isMiddleOrSpacePanning) {
                          setState(() => _isMiddleOrSpacePanning = false);
                        }
                        if (_draggingFrame != null) {
                          final frame = _draggingFrame!;
                          final wasResize = _isResizingFrame;
                          if (_beforeFrameTransformFrames != null &&
                              _beforeFrameTransformNodes != null) {
                            notifier.commitFrameTransform(
                              frameId: frame.id,
                              beforeFrames: _beforeFrameTransformFrames!,
                              beforeNodes: _beforeFrameTransformNodes!,
                              nodeHeights: _nodeHeights,
                              rebindContainedNodes: wasResize,
                            );
                          }
                          setState(() {
                            _draggingFrame = null;
                            _isResizingFrame = false;
                            _framePointerStartScreen = null;
                            _frameStartRectWorld = null;
                            _beforeFrameTransformFrames = null;
                            _beforeFrameTransformNodes = null;
                            _frameMemberStartPositions = null;
                          });
                        }
                        if (_reconnectingEdge != null) {
                          final edge = _reconnectingEdge!;
                          final wasDragged = _hasDraggedReconnectingEdge;
                          final endWorld = _screenToWorld(event.localPosition);

                          if (!wasDragged) {
                            _openEdgeEditor(edge);
                          } else {
                            final fixedNodeId = _reconnectingTargetEnd
                                ? edge.sourceId
                                : edge.targetId;
                            MindNode? hitNode;
                            for (final candidate in activeNodes) {
                              if (candidate.id == fixedNodeId) continue;
                              if (candidate.frameId != null &&
                                  collapsedFrameIds
                                      .contains(candidate.frameId)) {
                                continue;
                              }
                              final rect = CanvasGeometry.outerRect(
                                candidate,
                                actualHeight: _nodeHeights[candidate.id],
                              ).inflate(16.0);
                              if (rect.contains(endWorld)) {
                                hitNode = candidate;
                                break;
                              }
                            }
                            if (hitNode != null) {
                              final newPort = _closestPort(hitNode, endWorld);
                              final updated = _reconnectingTargetEnd
                                  ? edge.copyWith(
                                      targetId: hitNode.id,
                                      targetPort: newPort,
                                    )
                                  : edge.copyWith(
                                      sourceId: hitNode.id,
                                      sourcePort: newPort,
                                    );
                              if (updated.sourceId != edge.sourceId ||
                                  updated.sourcePort != edge.sourcePort ||
                                  updated.targetId != edge.targetId ||
                                  updated.targetPort != edge.targetPort) {
                                HapticFeedback.mediumImpact();
                                notifier.updateEdge(updated);
                              }
                            }
                          }

                          setState(() {
                            _reconnectingEdge = null;
                            _edgePointerDownScreen = null;
                            _hasDraggedReconnectingEdge = false;
                            _draftSourcePort = null;
                            _draftStartWorld = null;
                            _draftEndWorld = null;
                          });
                        }
                        if (_marqueeRectScreen != null) {
                          final topLeft =
                              _screenToWorld(_marqueeRectScreen!.topLeft);
                          final bottomRight =
                              _screenToWorld(_marqueeRectScreen!.bottomRight);
                          final worldRect = Rect.fromPoints(topLeft, bottomRight);
                          final selected = <String>{};
                          for (final n in activeNodes) {
                            if (n.frameId != null &&
                                collapsedFrameIds.contains(n.frameId)) {
                              continue;
                            }
                            final nr = CanvasGeometry.cardRect(
                              n,
                              actualHeight: _nodeHeights[n.id],
                            );
                            if (worldRect.overlaps(nr)) {
                              selected.add(n.id);
                            }
                          }
                          notifier.setSelection(selected);
                          setState(() {
                            _marqueeStartScreen = null;
                            _marqueeRectScreen = null;
                          });
                        }
                      },
                      onPointerCancel: (_) {
                        _stopAutoScroll();
                        setState(() {
                          _isMiddleOrSpacePanning = false;
                          _isSpacePressed = false;
                          _draggingFrame = null;
                          _isResizingFrame = false;
                          _framePointerStartScreen = null;
                          _frameStartRectWorld = null;
                          _beforeFrameTransformFrames = null;
                          _beforeFrameTransformNodes = null;
                          _frameMemberStartPositions = null;
                          _reconnectingEdge = null;
                          _edgePointerDownScreen = null;
                          _hasDraggedReconnectingEdge = false;
                          _draftSourcePort = null;
                          _draftStartWorld = null;
                          _draftEndWorld = null;
                          _marqueeStartScreen = null;
                          _marqueeRectScreen = null;
                        });
                      },
                      child: isTouchDevice
                          ? InteractiveViewer(
                              transformationController: _transformController,
                              constrained: false,
                              boundaryMargin: const EdgeInsets.all(2000),
                              minScale: 0.2,
                              maxScale: 2.5,
                              panEnabled: !disableInteractivePan,
                              scaleEnabled: !disableInteractivePan,
                              child: worldCanvas,
                            )
                          : ClipRect(
                              child: OverflowBox(
                                alignment: Alignment.topLeft,
                                minWidth: 0,
                                maxWidth: double.infinity,
                                minHeight: 0,
                                maxHeight: double.infinity,
                                child: AnimatedBuilder(
                                  animation: _transformController,
                                  builder: (context, child) => Transform(
                                    transform: _transformController.value,
                                    alignment: Alignment.topLeft,
                                    child: child,
                                  ),
                                  child: worldCanvas,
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

                  // 3. Верхний адаптивный HUD
                  if (isDesktopLayout) ...[
                    Positioned(
                      top: topPad,
                      right: rightPad,
                      child: Material(
                        key: _desktopSettingsKey,
                        color: cs.surfaceContainerHigh,
                        elevation: 3,
                        shape: CircleBorder(
                          side: BorderSide(color: cs.outlineVariant),
                        ),
                        child: _buildSettingsDrawerButton(syncState, cs),
                      ),
                    ),
                    Positioned(
                      top: topPad,
                      left: leftPad,
                      child: DesktopCollapsibleSearch(
                        key: _desktopSearchKey,
                        isExpanded: _isSearchExpanded,
                        maxWidth: constraints.maxWidth - leftPad - rightPad - 56,
                        maxHeight: math.max(
                          180.0,
                          constraints.maxHeight - topPad - bottomPad - 60,
                        ),
                        searchController: _searchController,
                        searchFocusNode: _searchFocusNode,
                        nodes: activeNodes,
                        workspace: workspace,
                        boardTags: boardTags,
                        ext: ext,
                        onExpand: () => _expandSearch(),
                        onCollapse: () => _collapseSearch(),
                        onClearAll: () {
                          _searchController.clear();
                          notifier.clearSoftFilters();
                          setState(() {});
                        },
                        onQueryChanged: () => setState(() {}),
                        onToggleTag: (tag) {
                          HapticFeedback.selectionClick();
                          notifier.toggleFilterTag(tag);
                        },
                        onToggleStatus: (status) {
                          HapticFeedback.selectionClick();
                          notifier.toggleFilterStatus(status);
                        },
                        onClearBranchFocus: notifier.clearBranchFocus,
                        onSelectNode: (n) {
                          notifier.selectNode(n.id);
                          _centerCameraOn(
                            Offset(
                              n.x + n.width / 2,
                              n.y +
                                  (_nodeHeights[n.id] ?? n.estimatedHeight) /
                                      2,
                            ),
                            animate: true,
                          );
                        },
                      ),
                    ),
                  ] else
                    Positioned(
                      top: topPad,
                      left: leftPad,
                      right: rightPad,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          isCompact
                              ? _buildCompactSearchBar(
                                  activeNodes,
                                  workspace,
                                  notifier,
                                  syncState,
                                  cs,
                                )
                              : _buildExpandedTopBar(
                                  activeNodes,
                                  workspace,
                                  notifier,
                                  syncState,
                                  cs,
                                ),
                          if (_showFilterBar ||
                              workspace.hasSoftFilter ||
                              boardTags.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: _buildSoftFilterStrip(
                                workspace: workspace,
                                notifier: notifier,
                                activeNodes: activeNodes,
                                boardTags: boardTags,
                                cs: cs,
                                ext: ext,
                              ),
                            ),
                          if (Platform.isAndroid &&
                              syncState.config.isPairedWithPc)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: _buildAndroidSyncChip(syncState, cs),
                            ),
                        ],
                      ),
                    ),

                  // 4. Миникарта
                  if (showMinimap)
                    Positioned(
                      right: math.max(mediaPadding.right, 16.0),
                      bottom: isDesktopLayout
                          ? math.max(mediaPadding.bottom, 16.0)
                          : mediaPadding.bottom + (isShort ? 68 : 84),
                      child: AnimatedBuilder(
                        animation: _transformController,
                        builder: (context, _) {
                          return MinimapWidget(
                            key: _minimapKey,
                            nodes: activeNodes,
                            frames: activeFrames,
                            selectedNodeIds: workspace.selectedNodeIds,
                            selectedFrameId: workspace.selectedFrameId,
                            matrix: _transformController.value,
                            viewportSize: _viewportSize,
                            onNavigate: (worldPos) =>
                                _centerCameraOn(worldPos, animate: false),
                          );
                        },
                      ),
                    ),

                  // 5. Левый вертикальный док (Desktop) или нижний плавающий тулбар (Android / узкое окно)
                  if (isDesktopLayout)
                    Positioned(
                      left: leftPad,
                      top: topPad + 56.0,
                      bottom: bottomPad,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedBuilder(
                          animation: _transformController,
                          builder: (context, _) {
                            final zoomPct = (CanvasGeometry.matrixScale(
                                        _transformController.value) *
                                    100)
                                .round();
                            return DesktopLeftDock(
                              key: _desktopDockKey,
                              addNodeKey: _desktopAddNodeKey,
                              cameraBlockKey: _desktopCameraBlockKey,
                              onOpenBoards: () =>
                                  _scaffoldKey.currentState?.openDrawer(),
                              onAddNode: () {
                                final centerWorld =
                                    _screenToWorld(_visibleCanvasCenter());
                                notifier.addNode(
                                  x: centerWorld.dx - 132,
                                  y: centerWorld.dy - 70,
                                );
                              },
                              onImportImageNode: () =>
                                  unawaited(_importImageNode()),
                              onAddFrame: () {
                                final centerWorld =
                                    _screenToWorld(_visibleCanvasCenter());
                                notifier.addFrame(
                                  x: centerWorld.dx - 290,
                                  y: centerWorld.dy - 200,
                                  nodeHeights: _nodeHeights,
                                );
                              },
                              selectedNodesCount:
                                  workspace.selectedNodeIds.length,
                              hasSingleSelectedNode:
                                  workspace.selectedNodeIds.length == 1,
                              isBranchFocused:
                                  workspace.selectedNodeIds.length == 1 &&
                                      workspace.focusedNodeId ==
                                          workspace.selectedNodeIds.first,
                              onToggleBranchFocus: () {
                                if (workspace.selectedNodeIds.length == 1) {
                                  notifier.toggleBranchFocus(
                                    workspace.selectedNodeIds.first,
                                  );
                                }
                              },
                              hasSelectedFrame:
                                  workspace.selectedFrameId != null,
                              onToggleCollapseFrame: () {
                                if (workspace.selectedFrameId != null) {
                                  notifier.toggleCollapseFrame(
                                    workspace.selectedFrameId!,
                                  );
                                }
                              },
                              onOpenFrameEditor: () {
                                final frame = workspace
                                    .activeBoard.activeFrames
                                    .where(
                                      (f) => f.id == workspace.selectedFrameId,
                                    )
                                    .firstOrNull;
                                if (frame != null) _openFrameEditor(frame);
                              },
                              onDeleteSelected: _deleteSelectedWithUndoFeedback,
                              onOpenCommandPalette: _openCommandPalette,
                              canUndo: workspace.history.canUndo,
                              canRedo: workspace.history.canRedo,
                              onUndo: notifier.undo,
                              onRedo: notifier.redo,
                              zoomPercent: zoomPct,
                              onZoomIn: () => _zoomByFactorFromCenter(1.2),
                              onZoomReset: _resetZoom100,
                              onZoomOut: () => _zoomByFactorFromCenter(1 / 1.2),
                              onFitToScreen: () => _fitGraphToScreen(
                                activeNodes,
                                frames: activeFrames,
                              ),
                              onAutoLayout: () {
                                notifier.autoLayout();
                                final b =
                                    ref.read(graphProvider).activeBoard;
                                _fitGraphToScreen(
                                  b.activeNodes,
                                  frames: b.activeFrames,
                                );
                              },
                              showMinimap: showMinimap,
                              onToggleMinimap: () => setState(
                                () => _showMinimapOverride = !showMinimap,
                              ),
                              onLoadDemoGraph: () {
                                notifier.loadDemoGraph();
                                final b =
                                    ref.read(graphProvider).activeBoard;
                                _fitGraphToScreen(
                                  b.activeNodes,
                                  frames: b.activeFrames,
                                );
                              },
                            );
                          },
                        ),
                      ),
                    )
                  else
                    Positioned(
                      left: leftPad,
                      right: rightPad,
                      bottom: mediaPadding.bottom + (isShort ? 8 : 16),
                      child: Center(
                        child: Material(
                          key: _mobileBottomDockKey,
                          color: cs.surfaceContainerHigh,
                          elevation: 3,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                            side: BorderSide(color: cs.outlineVariant),
                          ),
                          child: isCompact
                              ? _buildCompactToolbar(
                                  context: context,
                                  workspace: workspace,
                                  notifier: notifier,
                                  showMinimap: showMinimap,
                                  maxWidth: constraints.maxWidth - 24,
                                )
                              : _buildExpandedToolbar(
                                  workspace: workspace,
                                  notifier: notifier,
                                  showMinimap: showMinimap,
                                ),
                        ),
                      ),
                    ),

                  // 6. Контекстное меню по ПКМ (Desktop)
                  if (_contextMenuAnchorLocal != null &&
                      _contextMenuItems.isNotEmpty)
                    CanvasContextMenuPopup(
                      anchorLocal: _contextMenuAnchorLocal!,
                      viewportSize: currentSize,
                      items: _contextMenuItems,
                      onDismiss: _closeContextMenu,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAndroidSyncChip(SyncUiState syncState, ColorScheme cs) {
    final syncNotifier = ref.read(syncProvider.notifier);
    if (syncState.conflicts.isNotEmpty) {
      return ActionChip(
        avatar: Icon(Symbols.warning_rounded, size: 16, color: cs.error),
        label: Text('Конфликты: ${syncState.conflicts.length}'),
        onPressed: () {
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => const ConflictResolutionSheet(),
          );
        },
      );
    }
    final label = syncState.isSyncing
        ? syncState.syncStage
        : syncState.pcOnline
            ? 'ПК в сети · ${syncState.pendingOutboxCount} правок · Синхронизировать'
            : 'Офлайн · ${syncState.pendingOutboxCount} правок в очереди';
    return ActionChip(
      avatar: Icon(
        syncState.pcOnline
            ? Symbols.sync_rounded
            : Symbols.cloud_off_rounded,
        size: 16,
      ),
      label: Text(label, overflow: TextOverflow.ellipsis),
      onPressed: syncState.isSyncing
          ? null
          : (syncState.pcOnline
              ? syncNotifier.syncNow
              : () => syncNotifier.checkPcPresence()),
    );
  }

  Widget _buildSettingsDrawerButton(
    SyncUiState syncState,
    ColorScheme cs, {
    Key? key,
  }) {
    final hasConflict = syncState.conflicts.isNotEmpty;
    final hasPendingOutbox = syncState.pendingOutboxCount > 0;
    final isPcAvailable =
        Platform.isAndroid && syncState.config.isPairedWithPc && syncState.pcOnline;
    final showBadge = hasConflict || hasPendingOutbox || isPcAvailable;

    final tooltip = hasConflict
        ? 'Настройки · конфликтов: ${syncState.conflicts.length}'
        : hasPendingOutbox
            ? 'Настройки · правок в очереди: ${syncState.pendingOutboxCount}'
            : isPcAvailable
                ? 'Настройки · ПК доступен для синхронизации'
                : 'Настройки, тема и синхронизация';

    Widget icon = const Icon(Symbols.tune_rounded);
    if (showBadge) {
      if (hasConflict) {
        icon = Badge(
          backgroundColor: cs.error,
          smallSize: 9,
          child: icon,
        );
      } else if (hasPendingOutbox) {
        icon = Badge(
          backgroundColor: cs.primary,
          textColor: cs.onPrimary,
          label: Text(
            syncState.pendingOutboxCount > 99
                ? '99+'
                : '${syncState.pendingOutboxCount}',
          ),
          child: icon,
        );
      } else {
        icon = Badge(
          backgroundColor: cs.tertiary,
          smallSize: 8,
          child: icon,
        );
      }
    }

    return IconButton(
      key: key,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      tooltip: tooltip,
      onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
      icon: icon,
    );
  }

  Widget _buildFilterToggleButton(
    GraphWorkspaceState workspace,
    ColorScheme cs,
  ) {
    final activeCount = workspace.activeFilterTags.length +
        workspace.activeFilterStatuses.length +
        (workspace.focusedNodeId != null ? 1 : 0);
    final isOpen = _showFilterBar || activeCount > 0;
    Widget icon = Icon(
      Symbols.filter_alt_rounded,
      fill: isOpen ? 1 : 0,
      color: activeCount > 0 ? cs.primary : null,
    );
    if (activeCount > 0) {
      icon = Badge(
        backgroundColor: cs.primary,
        textColor: cs.onPrimary,
        label: Text('$activeCount'),
        child: icon,
      );
    }
    return IconButton(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      tooltip: 'Фильтры по #тегам, статусам и фокусу ветки',
      onPressed: () {
        HapticFeedback.selectionClick();
        setState(() => _showFilterBar = !_showFilterBar);
      },
      icon: icon,
    );
  }

  Widget _buildSoftFilterStrip({
    required GraphWorkspaceState workspace,
    required GraphNotifier notifier,
    required List<MindNode> activeNodes,
    required List<({String tag, int count})> boardTags,
    required ColorScheme cs,
    required MindThemeExtension? ext,
  }) {
    final focusedNode = workspace.focusedNodeId != null
        ? activeNodes
            .where((n) => n.id == workspace.focusedNodeId)
            .firstOrNull
        : null;
    final showStatusChips =
        _showFilterBar || workspace.activeFilterStatuses.isNotEmpty;

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final chips = <Widget>[
      if (workspace.hasSoftFilter)
        ActionChip(
          visualDensity: VisualDensity.compact,
          avatar: Icon(
            Symbols.filter_alt_off_rounded,
            size: 16,
            color: cs.primary,
          ),
          label: const Text('Сбросить'),
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.clearSoftFilters();
          },
        ),
      if (focusedNode != null)
        InputChip(
          visualDensity: VisualDensity.compact,
          selected: true,
          showCheckmark: false,
          avatar: Icon(
            Symbols.center_focus_strong_rounded,
            size: 16,
            color: cs.tertiary,
          ),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              'Ветка: ${focusedNode.title}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          onPressed: () {
            _centerCameraOn(
              Offset(
                focusedNode.x + focusedNode.width / 2,
                focusedNode.y +
                    (_nodeHeights[focusedNode.id] ??
                            focusedNode.estimatedHeight) /
                        2,
              ),
              animate: true,
            );
          },
          onDeleted: notifier.clearBranchFocus,
        ),
      for (final item in boardTags)
        FilterChip(
          visualDensity: VisualDensity.compact,
          selected: workspace.activeFilterTags.contains(item.tag),
          label: Text(
            '#${item.tag} · ${item.count}',
            style: ext?.applyTagTypography(
              const TextStyle(fontSize: 12),
            ),
          ),
          onSelected: (_) {
            HapticFeedback.selectionClick();
            notifier.toggleFilterTag(item.tag);
          },
        ),
      if (showStatusChips) ...[
        if (boardTags.isNotEmpty)
          SizedBox(
            height: 20,
            child: VerticalDivider(
              width: 8,
              color: cs.outlineVariant,
            ),
          ),
        for (final status in NodeStatus.values)
          FilterChip(
            visualDensity: VisualDensity.compact,
            selected: workspace.activeFilterStatuses.contains(status),
            label: Text(status.label),
            onSelected: (_) {
              HapticFeedback.selectionClick();
              notifier.toggleFilterStatus(status);
            },
          ),
      ],
    ];

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isCompact ? 760 : 960),
        child: Material(
          color: cs.surfaceContainerHigh.withValues(alpha: 0.94),
          elevation: 2,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: cs.outlineVariant),
          ),
          child: isCompact
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < chips.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        chips[i],
                      ],
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: chips,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildCompactSearchBar(
    List<MindNode> nodes,
    GraphWorkspaceState workspace,
    GraphNotifier notifier,
    SyncUiState syncState,
    ColorScheme cs,
  ) {
    return KeyedSubtree(
      key: _mobileSearchKey,
      child: SearchAnchor.bar(
        searchController: _searchController,
        barHintText: 'Поиск и #теги (${nodes.length})...',
        barLeading: IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          tooltip: 'Доски и экспорт',
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          icon: const Icon(Symbols.menu_rounded),
        ),
        barTrailing: [
          _buildFilterToggleButton(workspace, cs),
          _buildSettingsDrawerButton(syncState, cs, key: _mobileSettingsKey),
        ],
        barElevation: const WidgetStatePropertyAll(2),
        suggestionsBuilder: (context, controller) =>
            _buildSearchSuggestions(nodes, controller, notifier),
      ),
    );
  }

  Widget _buildExpandedTopBar(
    List<MindNode> nodes,
    GraphWorkspaceState workspace,
    GraphNotifier notifier,
    SyncUiState syncState,
    ColorScheme cs,
  ) {
    return Row(
      children: [
        Material(
          color: cs.surfaceContainerHigh,
          elevation: 2,
          shape: const CircleBorder(),
          child: IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Доски и экспорт',
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            icon: const Icon(Symbols.menu_rounded),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: KeyedSubtree(
                key: _mobileSearchKey,
                child: SearchAnchor.bar(
                  searchController: _searchController,
                  barHintText: 'Поиск по заметкам и #тегам (${nodes.length})...',
                  barLeading: const Icon(Symbols.search_rounded),
                  barTrailing: [
                    _buildFilterToggleButton(workspace, cs),
                  ],
                  barElevation: const WidgetStatePropertyAll(2),
                  suggestionsBuilder: (context, controller) =>
                      _buildSearchSuggestions(nodes, controller, notifier),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Material(
          key: _mobileSettingsKey,
          color: cs.surfaceContainerHigh,
          elevation: 2,
          shape: const CircleBorder(),
          child: _buildSettingsDrawerButton(syncState, cs),
        ),
      ],
    );
  }

  List<Widget> _buildSearchSuggestions(
    List<MindNode> nodes,
    SearchController controller,
    GraphNotifier notifier,
  ) {
    final q = controller.text.trim().toLowerCase();
    final matches = q.isEmpty
        ? nodes.take(12).toList()
        : nodes.where((n) {
            return n.title.toLowerCase().contains(q) ||
                n.content.toLowerCase().contains(q) ||
                n.status.label.toLowerCase().contains(q);
          }).toList();

    if (matches.isEmpty) {
      return const [
        ListTile(title: Text('Ничего не найдено')),
      ];
    }

    return [
      for (final n in matches.take(20))
        ListTile(
          leading: const Icon(Symbols.sticky_note_2_rounded),
          title: Text(n.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(n.status.label, maxLines: 1),
          onTap: () {
            controller.closeView(n.title);
            notifier.selectNode(n.id);
            _centerCameraOn(
              Offset(
                n.x + n.width / 2,
                n.y + (_nodeHeights[n.id] ?? n.estimatedHeight) / 2,
              ),
              animate: true,
            );
          },
        ),
    ];
  }

  Widget _buildCompactToolbar({
    required BuildContext context,
    required GraphWorkspaceState workspace,
    required GraphNotifier notifier,
    required bool showMinimap,
    required double maxWidth,
  }) {
    final cs = Theme.of(context).colorScheme;
    final ultraNarrow = maxWidth < 360;
    final selectedCount = workspace.selectedNodeIds.length;
    final canDeleteSelection =
        selectedCount > 0 || workspace.selectedFrameId != null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ultraNarrow)
            IconButton.filled(
              key: _mobileAddNodeKey,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: 'Добавить ноду',
              onPressed: () {
                HapticFeedback.lightImpact();
                final centerWorld = _screenToWorld(
                  Offset(_viewportSize.width / 2, _viewportSize.height / 2),
                );
                notifier.addNode(
                  x: centerWorld.dx - 132,
                  y: centerWorld.dy - 70,
                );
              },
              icon: const Icon(Symbols.add_rounded),
            )
          else
            FilledButton.icon(
              key: _mobileAddNodeKey,
              onPressed: () {
                HapticFeedback.lightImpact();
                final centerWorld = _screenToWorld(
                  Offset(_viewportSize.width / 2, _viewportSize.height / 2),
                );
                notifier.addNode(
                  x: centerWorld.dx - 132,
                  y: centerWorld.dy - 70,
                );
              },
              icon: const Icon(Symbols.add_rounded, size: 18),
              label: const Text('Нода'),
            ),
          const SizedBox(width: 4),
          if (canDeleteSelection)
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: selectedCount > 1
                  ? 'Удалить выбранные ноды ($selectedCount)'
                  : 'Удалить выбранное',
              onPressed: _deleteSelectedWithUndoFeedback,
              icon: selectedCount > 1
                  ? Badge(
                      backgroundColor: cs.error,
                      textColor: cs.onError,
                      label: Text('$selectedCount'),
                      child: Icon(Symbols.delete_rounded, color: cs.error),
                    )
                  : Icon(Symbols.delete_rounded, color: cs.error),
            ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: _multiSelectMode
                ? 'Выключить мультивыделение'
                : 'Выделить несколько нод',
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _multiSelectMode = !_multiSelectMode);
            },
            icon: Icon(
              Symbols.checklist_rounded,
              fill: _multiSelectMode ? 1 : 0,
              color: _multiSelectMode ? cs.primary : null,
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: workspace.selectedNodeIds.isNotEmpty
                ? 'Обернуть выделение во фрейм'
                : 'Добавить фрейм',
            onPressed: () {
              HapticFeedback.lightImpact();
              final centerWorld = _screenToWorld(
                Offset(_viewportSize.width / 2, _viewportSize.height / 2),
              );
              notifier.addFrame(
                x: centerWorld.dx - 260,
                y: centerWorld.dy - 180,
                nodeHeights: _nodeHeights,
              );
            },
            icon: const Icon(Symbols.workspaces_rounded),
          ),
          if (workspace.selectedFrameId != null) ...[
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: 'Свернуть / развернуть фрейм',
              onPressed: () {
                HapticFeedback.lightImpact();
                notifier.toggleCollapseFrame(workspace.selectedFrameId!);
              },
              icon: const Icon(Symbols.close_fullscreen_rounded),
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: 'Настройки фрейма',
              onPressed: () {
                final frame = workspace.activeBoard.activeFrames
                    .where((f) => f.id == workspace.selectedFrameId)
                    .firstOrNull;
                if (frame != null) _openFrameEditor(frame);
              },
              icon: const Icon(Symbols.edit_note_rounded),
            ),
          ],
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Отменить',
            onPressed: workspace.history.canUndo
                ? () {
                    HapticFeedback.selectionClick();
                    notifier.undo();
                  }
                : null,
            icon: const Icon(Symbols.undo_rounded),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Повторить',
            onPressed: workspace.history.canRedo
                ? () {
                    HapticFeedback.selectionClick();
                    notifier.redo();
                  }
                : null,
            icon: const Icon(Symbols.redo_rounded),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Вписать граф в экран',
            onPressed: () => _fitGraphToScreen(
              workspace.activeBoard.activeNodes,
              frames: workspace.activeBoard.activeFrames,
            ),
            icon: const Icon(Symbols.fit_screen_rounded),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: 'Ещё',
            onPressed: () => _showCompactMoreMenu(showMinimap),
            icon: const Icon(Symbols.more_horiz_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedToolbar({
    required GraphWorkspaceState workspace,
    required GraphNotifier notifier,
    required bool showMinimap,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            key: _mobileAddNodeKey,
            onPressed: () {
              final centerWorld = _screenToWorld(
                Offset(_viewportSize.width / 2, _viewportSize.height / 2),
              );
              notifier.addNode(
                x: centerWorld.dx - 132,
                y: centerWorld.dy - 70,
              );
            },
            icon: const Icon(Symbols.add_rounded),
            label: const Text('Добавить ноду'),
          ),
          const SizedBox(width: 6),
          FilledButton.tonalIcon(
            onPressed: () {
              final centerWorld = _screenToWorld(
                Offset(_viewportSize.width / 2, _viewportSize.height / 2),
              );
              notifier.addFrame(
                x: centerWorld.dx - 290,
                y: centerWorld.dy - 200,
                nodeHeights: _nodeHeights,
              );
            },
            icon: const Icon(Symbols.workspaces_rounded, size: 18),
            label: Text(
              workspace.selectedNodeIds.isNotEmpty
                  ? 'Во фрейм (${workspace.selectedNodeIds.length})'
                  : 'Фрейм',
            ),
          ),
          if (workspace.selectedNodeIds.length == 1) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Подсветить ветку выбранной ноды (Alt+Click)',
              onPressed: () => notifier.toggleBranchFocus(
                workspace.selectedNodeIds.first,
              ),
              icon: Icon(
                Symbols.center_focus_strong_rounded,
                fill: workspace.focusedNodeId ==
                        workspace.selectedNodeIds.first
                    ? 1
                    : 0,
              ),
            ),
          ],
          if (workspace.selectedFrameId != null) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Свернуть / развернуть выбранный фрейм',
              onPressed: () =>
                  notifier.toggleCollapseFrame(workspace.selectedFrameId!),
              icon: const Icon(Symbols.close_fullscreen_rounded),
            ),
            IconButton(
              tooltip: 'Настройки выбранного фрейма',
              onPressed: () {
                final frame = workspace.activeBoard.activeFrames
                    .where((f) => f.id == workspace.selectedFrameId)
                    .firstOrNull;
                if (frame != null) _openFrameEditor(frame);
              },
              icon: const Icon(Symbols.edit_note_rounded),
            ),
          ],
          if (workspace.selectedNodeIds.isNotEmpty ||
              workspace.selectedFrameId != null) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: workspace.selectedNodeIds.length > 1
                  ? 'Удалить выбранные ноды (${workspace.selectedNodeIds.length})'
                  : 'Удалить выбранное',
              onPressed: _deleteSelectedWithUndoFeedback,
              icon: workspace.selectedNodeIds.length > 1
                  ? Badge(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      textColor: Theme.of(context).colorScheme.onError,
                      label: Text('${workspace.selectedNodeIds.length}'),
                      child: Icon(
                        Symbols.delete_rounded,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    )
                  : Icon(
                      Symbols.delete_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
            ),
          ],
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Отменить (Ctrl+Z)',
            onPressed: workspace.history.canUndo ? notifier.undo : null,
            icon: const Icon(Symbols.undo_rounded),
          ),
          IconButton(
            tooltip: 'Повторить (Ctrl+Shift+Z)',
            onPressed: workspace.history.canRedo ? notifier.redo : null,
            icon: const Icon(Symbols.redo_rounded),
          ),
          const VerticalDivider(width: 12),
          IconButton(
            tooltip: 'Вписать граф в экран',
            onPressed: () => _fitGraphToScreen(
              workspace.activeBoard.activeNodes,
              frames: workspace.activeBoard.activeFrames,
            ),
            icon: const Icon(Symbols.fit_screen_rounded),
          ),
          IconButton(
            tooltip: 'Авто-раскладка графа',
            onPressed: () {
              notifier.autoLayout();
              final b = ref.read(graphProvider).activeBoard;
              _fitGraphToScreen(b.activeNodes, frames: b.activeFrames);
            },
            icon: const Icon(Symbols.account_tree_rounded),
          ),
          IconButton(
            tooltip: showMinimap ? 'Скрыть миникарту' : 'Показать миникарту',
            onPressed: () => setState(() => _showMinimapOverride = !showMinimap),
            icon: Icon(Symbols.map_rounded, fill: showMinimap ? 1 : 0),
          ),
          IconButton(
            tooltip: 'Загрузить демо-граф (67 нод + фреймы)',
            onPressed: () {
              notifier.loadDemoGraph();
              final b = ref.read(graphProvider).activeBoard;
              _fitGraphToScreen(b.activeNodes, frames: b.activeFrames);
            },
            icon: const Icon(Symbols.auto_awesome_rounded),
          ),
        ],
      ),
    );
  }

  PortSide _closestPort(MindNode node, Offset worldPoint) {
    final actualHeight = _nodeHeights[node.id];
    final distances = {
      for (final side in PortSide.values)
        side: (CanvasGeometry.portPosition(
                  node,
                  side,
                  actualHeight: actualHeight,
                ) -
                worldPoint)
            .distance,
    };
    return distances.entries
        .reduce((a, b) => a.value <= b.value ? a : b)
        .key;
  }
}
