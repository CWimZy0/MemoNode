import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../models/attachment.dart';
import '../models/board.dart';
import '../models/edge.dart';
import '../models/history_state.dart';
import '../models/node.dart';
import '../models/sync_models.dart';
import '../services/demo_graph_generator.dart';
import 'storage_provider.dart';

@immutable
class FocusCameraRequest {
  const FocusCameraRequest({
    required this.boardId,
    required this.nodeIds,
    required this.nonce,
  });

  final String boardId;
  final List<String> nodeIds;
  final int nonce;
}

@immutable
class GraphWorkspaceState {
  const GraphWorkspaceState({
    required this.boards,
    required this.activeBoardId,
    this.selectedNodeIds = const {},
    this.selectedEdgeId,
    this.history = const HistoryState(),
    this.serverRev = 0,
    this.focusRequest,
  });

  /// Все доски (включая soft-deleted для синхронизации).
  final List<MindBoard> boards;
  final String activeBoardId;
  final Set<String> selectedNodeIds;
  final String? selectedEdgeId;
  final HistoryState history;
  final int serverRev;
  final FocusCameraRequest? focusRequest;

  List<MindBoard> get visibleBoards =>
      boards.where((b) => !b.isDeleted).toList(growable: false);

  MindBoard get activeBoard {
    final visible = visibleBoards;
    if (visible.isEmpty) return boards.first;
    return visible.firstWhere(
      (b) => b.id == activeBoardId,
      orElse: () => visible.first,
    );
  }

  GraphWorkspaceState copyWith({
    List<MindBoard>? boards,
    String? activeBoardId,
    Set<String>? selectedNodeIds,
    String? selectedEdgeId,
    bool clearSelectedEdge = false,
    HistoryState? history,
    int? serverRev,
    FocusCameraRequest? focusRequest,
  }) {
    return GraphWorkspaceState(
      boards: boards ?? this.boards,
      activeBoardId: activeBoardId ?? this.activeBoardId,
      selectedNodeIds: selectedNodeIds ?? this.selectedNodeIds,
      selectedEdgeId:
          clearSelectedEdge ? null : (selectedEdgeId ?? this.selectedEdgeId),
      history: history ?? this.history,
      serverRev: serverRev ?? this.serverRev,
      focusRequest: focusRequest ?? this.focusRequest,
    );
  }
}

class GraphNotifier extends Notifier<GraphWorkspaceState> {
  static const _uuid = Uuid();
  static const int _maxHistory = 60;
  Timer? _saveTimer;
  int _focusNonce = 0;

  /// Публичное чтение текущего состояния для сервисов (BridgeService / SyncNotifier).
  GraphWorkspaceState get currentState => state;

  /// Callback на Android для постановки локальных изменений в персистентный `outbox`.
  Future<void> Function(OutboxOp op)? onEnqueueOutboxOp;

  /// Callback на Windows для рассылки событий в WebSocket.
  void Function(String eventType, Map<String, dynamic> data)? onBroadcastEvent;

  @override
  GraphWorkspaceState build() {
    ref.onDispose(() {
      _saveTimer?.cancel();
    });

    final storage = ref.read(hiveStorageProvider);
    var boards = storage.loadBoards(includeDeleted: true);
    var serverRev = storage.loadServerRev();

    // Гарантируем, что у старых досок/нод/связей (до введения rev) rev >= 1
    var migratedZeroRev = false;
    final baselineRev = math.max(1, serverRev);
    boards = [
      for (final b in boards)
        (() {
          final needsBoard = b.rev == 0;
          final needsNodes = b.nodes.any((n) => n.rev == 0);
          final needsEdges = b.edges.any((e) => e.rev == 0);
          if (!needsBoard && !needsNodes && !needsEdges) return b;
          migratedZeroRev = true;
          return b.copyWith(
            rev: b.rev == 0 ? baselineRev : b.rev,
            nodes: [
              for (final n in b.nodes)
                n.rev == 0 ? n.copyWith(rev: baselineRev) : n,
            ],
            edges: [
              for (final e in b.edges)
                e.rev == 0 ? e.copyWith(rev: baselineRev) : e,
            ],
          );
        })(),
    ];
    if (migratedZeroRev) {
      if (serverRev < baselineRev) serverRev = baselineRev;
      unawaited(storage.saveServerRev(serverRev));
      for (final b in boards) {
        unawaited(storage.saveBoard(b));
      }
    }

    if (boards.where((b) => !b.isDeleted).isEmpty) {
      final now = DateTime.now().toUtc();
      serverRev++;
      final initial = MindBoard(
        id: _uuid.v4(),
        title: 'Основная доска',
        rev: serverRev,
        nodes: [
          MindNode(
            id: _uuid.v4(),
            title: 'Стартовая мысль',
            content:
                'Нажмите на карточку для редактирования или потяните за порт, чтобы создать связанную ноду.',
            x: 12360.0,
            y: 12420.0,
            status: NodeStatus.thought,
            rev: serverRev,
            createdAt: now,
            updatedAt: now,
          ),
        ],
        edges: const [],
        updatedAt: now,
      );
      boards = [initial, ...boards];
      unawaited(storage.saveBoard(initial));
      unawaited(storage.saveActiveBoardId(initial.id));
      unawaited(storage.saveServerRev(serverRev));
    }

    final savedActiveId = storage.loadActiveBoardId();
    final visible = boards.where((b) => !b.isDeleted).toList();
    final activeId = visible.any((b) => b.id == savedActiveId)
        ? savedActiveId!
        : visible.first.id;

    return GraphWorkspaceState(
      boards: boards,
      activeBoardId: activeId,
      serverRev: serverRev,
    );
  }

  int _nextRev() {
    final next = state.serverRev + 1;
    unawaited(ref.read(hiveStorageProvider).saveServerRev(next));
    return next;
  }

  void _scheduleSave(MindBoard board) {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(ref.read(hiveStorageProvider).saveBoard(board));
    });
  }

  Future<void> flushPendingSave() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer?.cancel();
      await ref.read(hiveStorageProvider).saveBoard(state.activeBoard);
    }
  }

  void _recordOutboxIfAndroid({
    required String boardId,
    required String entityType,
    required String entityId,
    required String opType,
    required int baseRev,
    required Map<String, dynamic> payload,
    List<String> requiredAssetHashes = const [],
  }) {
    if (!Platform.isAndroid && onEnqueueOutboxOp == null) return;
    final op = OutboxOp(
      opId: _uuid.v4(),
      boardId: boardId,
      entityType: entityType,
      entityId: entityId,
      opType: opType,
      baseRev: baseRev,
      payload: payload,
      requiredAssetHashes: requiredAssetHashes,
      clientUpdatedAtUtc: DateTime.now().toUtc(),
    );
    if (onEnqueueOutboxOp != null) {
      unawaited(onEnqueueOutboxOp!(op));
    } else {
      final storage = ref.read(hiveStorageProvider);
      final current = storage.loadOutbox();
      unawaited(storage.saveOutbox([...current, op]));
    }
  }

  void _commitGraphMutation(
    List<MindNode> newNodes,
    List<MindEdge> newEdges, {
    String? targetBoardId,
    bool recordHistory = true,
    Set<String>? selectedNodeIds,
    bool clearSelectedEdge = true,
    bool bumpRev = true,
    String? wsEvent,
  }) {
    final boardId = targetBoardId ?? state.activeBoardId;
    final current = state.boards.firstWhere(
      (b) => b.id == boardId,
      orElse: () => state.activeBoard,
    );
    var nextHistory = state.history;

    if (recordHistory && current.id == state.activeBoardId) {
      final snapshot = GraphSnapshot(
        nodes: current.nodes,
        edges: current.edges,
      );
      final nextPast = [...state.history.past, snapshot];
      if (nextPast.length > _maxHistory) {
        nextPast.removeAt(0);
      }
      nextHistory = HistoryState(past: nextPast, future: const []);
    }

    final nextRev = bumpRev ? _nextRev() : state.serverRev;
    final updatedBoard = current.copyWith(
      nodes: newNodes,
      edges: newEdges,
      rev: bumpRev ? nextRev : current.rev,
      updatedAt: DateTime.now().toUtc(),
    );

    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == updatedBoard.id) updatedBoard else b,
    ];

    state = state.copyWith(
      boards: updatedBoards,
      history: nextHistory,
      selectedNodeIds: selectedNodeIds,
      clearSelectedEdge: clearSelectedEdge,
      serverRev: nextRev,
    );
    _scheduleSave(updatedBoard);
    onBroadcastEvent?.call(wsEvent ?? 'board_updated', {
      'boardId': updatedBoard.id,
      'rev': nextRev,
    });
  }

  // --- Доски ---

  Future<void> switchBoard(String boardId) async {
    if (boardId == state.activeBoardId) return;
    if (!state.visibleBoards.any((b) => b.id == boardId)) return;
    state = state.copyWith(
      activeBoardId: boardId,
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      history: const HistoryState(),
    );
    await ref.read(hiveStorageProvider).saveActiveBoardId(boardId);
  }

  Future<MindBoard> createBoard(String title) async {
    final now = DateTime.now().toUtc();
    final rev = _nextRev();
    final board = MindBoard(
      id: _uuid.v4(),
      title: title.trim().isEmpty ? 'Новая доска' : title.trim(),
      rev: rev,
      nodes: [
        MindNode(
          id: _uuid.v4(),
          title: 'Главная идея',
          content: '',
          x: 12360.0,
          y: 12420.0,
          status: NodeStatus.thought,
          rev: rev,
          createdAt: now,
          updatedAt: now,
        ),
      ],
      edges: const [],
      updatedAt: now,
    );
    final updatedBoards = [board, ...state.boards];
    state = state.copyWith(
      boards: updatedBoards,
      activeBoardId: board.id,
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      history: const HistoryState(),
      serverRev: rev,
    );
    final storage = ref.read(hiveStorageProvider);
    await storage.saveBoard(board);
    await storage.saveActiveBoardId(board.id);

    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'board',
      entityId: board.id,
      opType: 'upsert',
      baseRev: 0,
      payload: board.toJson(includeTombstones: false),
    );
    onBroadcastEvent?.call('board_list_changed', {'rev': rev});
    return board;
  }

  Future<void> renameBoard(String boardId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final rev = _nextRev();
    MindBoard? target;
    int oldRev = 0;
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == boardId)
          (() {
            oldRev = b.rev;
            target = b.copyWith(
              title: trimmed,
              rev: rev,
              updatedAt: DateTime.now().toUtc(),
            );
            return target!;
          })()
        else
          b,
    ];
    state = state.copyWith(boards: updatedBoards, serverRev: rev);
    if (target != null) {
      await ref.read(hiveStorageProvider).saveBoard(target!);
      _recordOutboxIfAndroid(
        boardId: target!.id,
        entityType: 'board',
        entityId: target!.id,
        opType: 'upsert',
        baseRev: oldRev,
        payload: {'id': target!.id, 'title': target!.title},
      );
      onBroadcastEvent?.call('board_list_changed', {'rev': rev});
    }
  }

  Future<void> deleteBoard(String boardId) async {
    if (state.visibleBoards.length <= 1) return;
    final now = DateTime.now().toUtc();
    final rev = _nextRev();
    int oldRev = 0;
    MindBoard? deletedBoard;
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == boardId)
          (() {
            oldRev = b.rev;
            deletedBoard = b.copyWith(
              deletedAt: now,
              rev: rev,
              updatedAt: now,
            );
            return deletedBoard!;
          })()
        else
          b,
    ];
    final nextVisible = updatedBoards.where((b) => !b.isDeleted).toList();
    final nextActiveId = state.activeBoardId == boardId
        ? nextVisible.first.id
        : state.activeBoardId;

    state = state.copyWith(
      boards: updatedBoards,
      activeBoardId: nextActiveId,
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      history: const HistoryState(),
      serverRev: rev,
    );
    final storage = ref.read(hiveStorageProvider);
    if (deletedBoard != null) {
      await storage.saveBoard(deletedBoard!);
      _recordOutboxIfAndroid(
        boardId: boardId,
        entityType: 'board',
        entityId: boardId,
        opType: 'delete',
        baseRev: oldRev,
        payload: {'id': boardId, 'deletedAt': now.toIso8601String()},
      );
    }
    await storage.saveActiveBoardId(nextActiveId);
    onBroadcastEvent?.call('board_list_changed', {'rev': rev});
  }

  Future<void> importBoard(MindBoard board) async {
    final existingIdx = state.boards.indexWhere((b) => b.id == board.id);
    if (existingIdx != -1) {
      // Автоматический бэкап перед заменой существующей доски
      try {
        await ref.read(backupServiceProvider).createSnapshot(
              boards: state.boards,
              serverRev: state.serverRev,
              reason: 'before_mnode_replace',
            );
      } catch (_) {}
    }

    final rev = _nextRev();
    final stamped = board.copyWith(
      rev: rev,
      clearDeletedAt: true,
      updatedAt: DateTime.now().toUtc(),
      nodes: [for (final n in board.nodes) n.copyWith(rev: rev)],
      edges: [for (final e in board.edges) e.copyWith(rev: rev)],
    );

    final updatedBoards = existingIdx != -1
        ? [
            for (var i = 0; i < state.boards.length; i++)
              if (i == existingIdx) stamped else state.boards[i],
          ]
        : [stamped, ...state.boards];

    state = state.copyWith(
      boards: updatedBoards,
      activeBoardId: stamped.id,
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      history: const HistoryState(),
      serverRev: rev,
    );
    final storage = ref.read(hiveStorageProvider);
    await storage.saveBoard(stamped);
    await storage.saveActiveBoardId(stamped.id);
    onBroadcastEvent?.call('board_list_changed', {'rev': rev});
  }

  // --- Выделение ---

  void selectNode(String nodeId, {bool additive = false}) {
    final next = additive ? {...state.selectedNodeIds, nodeId} : {nodeId};
    state = state.copyWith(
      selectedNodeIds: next,
      clearSelectedEdge: true,
    );
  }

  void setSelection(Set<String> nodeIds) {
    state = state.copyWith(
      selectedNodeIds: nodeIds,
      clearSelectedEdge: true,
    );
  }

  void selectEdge(String edgeId) {
    state = state.copyWith(
      selectedNodeIds: const {},
      selectedEdgeId: edgeId,
    );
  }

  void clearSelection() {
    if (state.selectedNodeIds.isEmpty && state.selectedEdgeId == null) return;
    state = state.copyWith(
      selectedNodeIds: const {},
      clearSelectedEdge: true,
    );
  }

  void requestFocusCamera(String boardId, List<String> nodeIds) {
    if (boardId != state.activeBoardId &&
        state.visibleBoards.any((b) => b.id == boardId)) {
      unawaited(switchBoard(boardId));
    }
    _focusNonce++;
    state = state.copyWith(
      focusRequest: FocusCameraRequest(
        boardId: boardId,
        nodeIds: nodeIds,
        nonce: _focusNonce,
      ),
      selectedNodeIds: nodeIds.toSet(),
    );
  }

  // --- Ноды ---

  ({double x, double y}) findNonOverlappingPosition(
    MindBoard board, {
    double? nearX,
    double? nearY,
  }) {
    var x = nearX ?? 12360.0;
    var y = nearY ?? 12420.0;
    final active = board.activeNodes;
    if (nearX == null && nearY == null && active.isNotEmpty) {
      var maxX = active.first.x;
      var refY = active.first.y;
      for (final n in active) {
        if (n.x > maxX) {
          maxX = n.x;
          refY = n.y;
        }
      }
      x = maxX + 340.0;
      y = refY;
    }

    for (var attempt = 0; attempt < 40; attempt++) {
      final overlaps = active.any(
        (n) => (n.x - x).abs() < 280.0 && (n.y - y).abs() < 150.0,
      );
      if (!overlaps) break;
      y += 190.0;
    }
    return (x: x, y: y);
  }

  MindNode addNode({
    double? x,
    double? y,
    String? boardId,
    String title = 'Новая мысль',
    String content = '',
    NodeStatus status = NodeStatus.thought,
    List<NodeAttachment> attachments = const [],
  }) {
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final pos = (x != null && y != null)
        ? (x: x, y: y)
        : findNonOverlappingPosition(board);

    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final node = MindNode(
      id: _uuid.v4(),
      title: title,
      content: content,
      x: pos.x,
      y: pos.y,
      status: status,
      attachments: attachments,
      rev: nextRev,
      createdAt: now,
      updatedAt: now,
    );
    _commitGraphMutation(
      [...board.nodes, node],
      board.edges,
      targetBoardId: board.id,
      selectedNodeIds: board.id == state.activeBoardId ? {node.id} : null,
      wsEvent: 'node_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'node',
      entityId: node.id,
      opType: 'upsert',
      baseRev: 0,
      payload: node.toJson(),
    );
    return node;
  }

  MindNode addConnectedNode({
    required String sourceNodeId,
    required PortSide sourcePort,
    required double x,
    required double y,
    PortSide? targetPort,
  }) {
    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final newNode = MindNode(
      id: _uuid.v4(),
      title: 'Новая мысль',
      content: '',
      x: x,
      y: y,
      status: NodeStatus.thought,
      rev: nextRev,
      createdAt: now,
      updatedAt: now,
    );

    final resolvedTargetPort = targetPort ?? _oppositePort(sourcePort);
    final newEdge = MindEdge(
      id: _uuid.v4(),
      sourceId: sourceNodeId,
      sourcePort: sourcePort,
      targetId: newNode.id,
      targetPort: resolvedTargetPort,
      label: '',
      meaning: EdgeMeaning.custom,
      rev: nextRev,
      updatedAt: now,
    );

    final board = state.activeBoard;
    _commitGraphMutation(
      [...board.nodes, newNode],
      [...board.edges, newEdge],
      selectedNodeIds: {newNode.id},
      wsEvent: 'node_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'node',
      entityId: newNode.id,
      opType: 'upsert',
      baseRev: 0,
      payload: newNode.toJson(),
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'edge',
      entityId: newEdge.id,
      opType: 'upsert',
      baseRev: 0,
      payload: newEdge.toJson(),
    );
    return newNode;
  }

  MindNode? createChildFromSelected() {
    if (state.selectedNodeIds.isEmpty) return null;
    final parentId = state.selectedNodeIds.first;
    final parent = state.activeBoard.activeNodes
        .where((n) => n.id == parentId)
        .firstOrNull;
    if (parent == null) return null;
    return addConnectedNode(
      sourceNodeId: parent.id,
      sourcePort: PortSide.right,
      x: parent.x + parent.width + 110.0,
      y: parent.y,
      targetPort: PortSide.left,
    );
  }

  void updateNode(
    MindNode updated, {
    String? boardId,
    bool recordHistory = true,
  }) {
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final existing = board.nodes.where((n) => n.id == updated.id).firstOrNull;
    final oldRev = existing?.rev ?? 0;
    final nextRev = state.serverRev + 1;
    final stamped = updated.copyWith(
      rev: nextRev,
      updatedAt: DateTime.now().toUtc(),
    );
    final nextNodes = [
      for (final n in board.nodes)
        if (n.id == updated.id) stamped else n,
    ];
    _commitGraphMutation(
      nextNodes,
      board.edges,
      targetBoardId: board.id,
      recordHistory: recordHistory,
      wsEvent: 'node_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'node',
      entityId: stamped.id,
      opType: 'upsert',
      baseRev: oldRev,
      payload: stamped.toJson(),
    );
  }

  void moveNodesLive(Map<String, ({double x, double y})> positions) {
    final board = state.activeBoard;
    final nextNodes = [
      for (final n in board.nodes)
        if (positions.containsKey(n.id))
          n.copyWith(x: positions[n.id]!.x, y: positions[n.id]!.y)
        else
          n,
    ];
    final updatedBoard =
        board.copyWith(nodes: nextNodes, updatedAt: DateTime.now().toUtc());
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == updatedBoard.id) updatedBoard else b,
    ];
    state = state.copyWith(boards: updatedBoards);
  }

  void commitNodesMove(List<MindNode> beforeDragNodes) {
    final board = state.activeBoard;
    final nextRev = _nextRev();
    final beforeById = {for (final n in beforeDragNodes) n.id: n};
    final now = DateTime.now().toUtc();

    final movedIds = <String>{};
    final nextNodes = [
      for (final n in board.nodes)
        if (beforeById[n.id] != null &&
            (beforeById[n.id]!.x != n.x || beforeById[n.id]!.y != n.y))
          (() {
            movedIds.add(n.id);
            return n.copyWith(rev: nextRev, updatedAt: now);
          })()
        else
          n,
    ];

    final snapshot = GraphSnapshot(
      nodes: beforeDragNodes,
      edges: board.edges,
    );
    final nextPast = [...state.history.past, snapshot];
    if (nextPast.length > _maxHistory) {
      nextPast.removeAt(0);
    }

    final updatedBoard = board.copyWith(
      nodes: nextNodes,
      rev: nextRev,
      updatedAt: now,
    );
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == updatedBoard.id) updatedBoard else b,
    ];

    state = state.copyWith(
      boards: updatedBoards,
      history: HistoryState(past: nextPast, future: const []),
      serverRev: nextRev,
    );
    _scheduleSave(updatedBoard);

    for (final id in movedIds) {
      final oldRev = beforeById[id]?.rev ?? 0;
      final node = nextNodes.firstWhere((n) => n.id == id);
      _recordOutboxIfAndroid(
        boardId: board.id,
        entityType: 'node',
        entityId: id,
        opType: 'upsert',
        baseRev: oldRev,
        payload: node.toJson(),
      );
    }
    onBroadcastEvent?.call('node_changed', {
      'boardId': board.id,
      'rev': nextRev,
    });
  }

  void toggleCollapseNode(String nodeId) {
    final board = state.activeBoard;
    final existing = board.nodes.where((n) => n.id == nodeId).firstOrNull;
    if (existing == null) return;
    updateNode(existing.copyWith(isCollapsed: !existing.isCollapsed));
  }

  void deleteNodeById(String nodeId, {String? boardId}) {
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final existing = board.nodes.where((n) => n.id == nodeId).firstOrNull;
    if (existing == null || existing.isDeleted) return;

    final nextNodes = [
      for (final n in board.nodes)
        if (n.id == nodeId)
          n.copyWith(deletedAt: now, rev: nextRev, updatedAt: now)
        else
          n,
    ];
    final affectedEdges = <MindEdge>[];
    final nextEdges = [
      for (final e in board.edges)
        if (!e.isDeleted && (e.sourceId == nodeId || e.targetId == nodeId))
          (() {
            final del = e.copyWith(deletedAt: now, rev: nextRev, updatedAt: now);
            affectedEdges.add(e);
            return del;
          })()
        else
          e,
    ];

    _commitGraphMutation(
      nextNodes,
      nextEdges,
      targetBoardId: board.id,
      selectedNodeIds: board.id == state.activeBoardId
          ? state.selectedNodeIds.where((id) => id != nodeId).toSet()
          : null,
      wsEvent: 'node_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'node',
      entityId: nodeId,
      opType: 'delete',
      baseRev: existing.rev,
      payload: {'id': nodeId, 'deletedAt': now.toIso8601String()},
    );
    for (final e in affectedEdges) {
      _recordOutboxIfAndroid(
        boardId: board.id,
        entityType: 'edge',
        entityId: e.id,
        opType: 'delete',
        baseRev: e.rev,
        payload: {'id': e.id, 'deletedAt': now.toIso8601String()},
      );
    }
  }

  void deleteSelected() {
    if (state.selectedEdgeId != null) {
      deleteEdge(state.selectedEdgeId!);
      return;
    }
    if (state.selectedNodeIds.isEmpty) return;

    final toRemove = state.selectedNodeIds;
    final board = state.activeBoard;
    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;

    final removedNodes = <MindNode>[];
    final nextNodes = [
      for (final n in board.nodes)
        if (toRemove.contains(n.id) && !n.isDeleted)
          (() {
            removedNodes.add(n);
            return n.copyWith(deletedAt: now, rev: nextRev, updatedAt: now);
          })()
        else
          n,
    ];
    final removedEdges = <MindEdge>[];
    final nextEdges = [
      for (final e in board.edges)
        if (!e.isDeleted &&
            (toRemove.contains(e.sourceId) || toRemove.contains(e.targetId)))
          (() {
            removedEdges.add(e);
            return e.copyWith(deletedAt: now, rev: nextRev, updatedAt: now);
          })()
        else
          e,
    ];

    _commitGraphMutation(
      nextNodes,
      nextEdges,
      selectedNodeIds: const {},
      wsEvent: 'node_changed',
    );
    for (final n in removedNodes) {
      _recordOutboxIfAndroid(
        boardId: board.id,
        entityType: 'node',
        entityId: n.id,
        opType: 'delete',
        baseRev: n.rev,
        payload: {'id': n.id, 'deletedAt': now.toIso8601String()},
      );
    }
    for (final e in removedEdges) {
      _recordOutboxIfAndroid(
        boardId: board.id,
        entityType: 'edge',
        entityId: e.id,
        opType: 'delete',
        baseRev: e.rev,
        payload: {'id': e.id, 'deletedAt': now.toIso8601String()},
      );
    }
  }

  // --- Связи ---

  MindEdge? addEdge({
    required String sourceId,
    required PortSide sourcePort,
    required String targetId,
    required PortSide targetPort,
    String? boardId,
    String label = '',
    EdgeMeaning meaning = EdgeMeaning.custom,
  }) {
    if (sourceId == targetId) return null;
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final exists = board.activeEdges.any(
      (e) =>
          (e.sourceId == sourceId && e.targetId == targetId) ||
          (e.sourceId == targetId && e.targetId == sourceId),
    );
    if (exists) return null;

    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final edge = MindEdge(
      id: _uuid.v4(),
      sourceId: sourceId,
      sourcePort: sourcePort,
      targetId: targetId,
      targetPort: targetPort,
      label: label,
      meaning: meaning,
      rev: nextRev,
      updatedAt: now,
    );
    _commitGraphMutation(
      board.nodes,
      [...board.edges, edge],
      targetBoardId: board.id,
      wsEvent: 'edge_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'edge',
      entityId: edge.id,
      opType: 'upsert',
      baseRev: 0,
      payload: edge.toJson(),
    );
    return edge;
  }

  void updateEdge(MindEdge updated, {String? boardId}) {
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final existing = board.edges.where((e) => e.id == updated.id).firstOrNull;
    final oldRev = existing?.rev ?? 0;
    final nextRev = state.serverRev + 1;
    final stamped = updated.copyWith(
      rev: nextRev,
      updatedAt: DateTime.now().toUtc(),
    );
    final nextEdges = [
      for (final e in board.edges)
        if (e.id == updated.id) stamped else e,
    ];
    _commitGraphMutation(
      board.nodes,
      nextEdges,
      targetBoardId: board.id,
      clearSelectedEdge: false,
      wsEvent: 'edge_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'edge',
      entityId: stamped.id,
      opType: 'upsert',
      baseRev: oldRev,
      payload: stamped.toJson(),
    );
  }

  void deleteEdge(String edgeId, {String? boardId}) {
    final board = boardId != null
        ? state.boards.firstWhere(
            (b) => b.id == boardId,
            orElse: () => state.activeBoard,
          )
        : state.activeBoard;
    final existing = board.edges.where((e) => e.id == edgeId).firstOrNull;
    if (existing == null || existing.isDeleted) return;
    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final nextEdges = [
      for (final e in board.edges)
        if (e.id == edgeId)
          e.copyWith(deletedAt: now, rev: nextRev, updatedAt: now)
        else
          e,
    ];
    _commitGraphMutation(
      board.nodes,
      nextEdges,
      targetBoardId: board.id,
      clearSelectedEdge: true,
      wsEvent: 'edge_changed',
    );
    _recordOutboxIfAndroid(
      boardId: board.id,
      entityType: 'edge',
      entityId: edgeId,
      opType: 'delete',
      baseRev: existing.rev,
      payload: {'id': edgeId, 'deletedAt': now.toIso8601String()},
    );
  }

  // --- Атомарный batch (MCP create_branch) одним шагом Undo/Redo ---

  ({Map<String, String> idMap, List<MindNode> createdNodes, List<MindEdge> createdEdges})
      applyBatch({
    required String boardId,
    required List<Map<String, dynamic>> nodesPayload,
    required List<Map<String, dynamic>> edgesPayload,
  }) {
    final board = state.boards.firstWhere(
      (b) => b.id == boardId,
      orElse: () => state.activeBoard,
    );
    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;

    final idMap = <String, String>{};
    final createdNodes = <MindNode>[];
    final createdEdges = <MindEdge>[];

    final currentNodes = [...board.nodes];
    final currentEdges = [...board.edges];

    // Рассчитываем стартовую точку ветки без наложений
    final basePos = findNonOverlappingPosition(board);

    for (var i = 0; i < nodesPayload.length; i++) {
      final raw = nodesPayload[i];
      final tempId = raw['tempId']?.toString();
      final existingId = raw['id']?.toString();
      final realId = (existingId != null && existingId.isNotEmpty)
          ? existingId
          : _uuid.v4();
      if (tempId != null && tempId.isNotEmpty) {
        idMap[tempId] = realId;
      }

      final x = (raw['x'] as num?)?.toDouble() ??
          (basePos.x + (i % 3) * 340.0);
      final y = (raw['y'] as num?)?.toDouble() ??
          (basePos.y + (i ~/ 3) * 210.0);

      final existingIdx = currentNodes.indexWhere((n) => n.id == realId);
      if (existingIdx != -1) {
        final prev = currentNodes[existingIdx];
        final updated = prev.copyWith(
          title: raw['title']?.toString() ?? prev.title,
          content: raw['content']?.toString() ?? prev.content,
          status: raw['status'] != null
              ? NodeStatus.fromName(raw['status']?.toString())
              : prev.status,
          x: (raw['x'] as num?)?.toDouble() ?? prev.x,
          y: (raw['y'] as num?)?.toDouble() ?? prev.y,
          rev: nextRev,
          clearDeletedAt: true,
          updatedAt: now,
        );
        currentNodes[existingIdx] = updated;
        createdNodes.add(updated);
      } else {
        final node = MindNode(
          id: realId,
          title: raw['title']?.toString() ?? 'Новая мысль',
          content: raw['content']?.toString() ?? '',
          x: x,
          y: y,
          status: NodeStatus.fromName(raw['status']?.toString()),
          rev: nextRev,
          createdAt: now,
          updatedAt: now,
        );
        currentNodes.add(node);
        createdNodes.add(node);
      }
    }

    for (final raw in edgesPayload) {
      final rawSrc = raw['sourceId']?.toString() ?? '';
      final rawTgt = raw['targetId']?.toString() ?? '';
      final srcId = idMap[rawSrc] ?? rawSrc;
      final tgtId = idMap[rawTgt] ?? rawTgt;
      if (srcId.isEmpty || tgtId.isEmpty || srcId == tgtId) continue;

      final edge = MindEdge(
        id: raw['id']?.toString() ?? _uuid.v4(),
        sourceId: srcId,
        sourcePort: PortSide.fromName(raw['sourcePort']?.toString() ?? 'right'),
        targetId: tgtId,
        targetPort: PortSide.fromName(raw['targetPort']?.toString() ?? 'left'),
        label: raw['label']?.toString() ?? '',
        meaning: EdgeMeaning.fromName(raw['meaning']?.toString()),
        rev: nextRev,
        updatedAt: now,
      );
      currentEdges.add(edge);
      createdEdges.add(edge);
    }

    _commitGraphMutation(
      currentNodes,
      currentEdges,
      targetBoardId: board.id,
      recordHistory: true,
      wsEvent: 'board_updated',
    );

    return (
      idMap: idMap,
      createdNodes: createdNodes,
      createdEdges: createdEdges,
    );
  }

  // --- Серверная обработка POST /sync/push (идемпотентность + конфликты по baseRev) ---

  Future<Map<String, dynamic>> applySyncPush({
    required List<OutboxOp> ops,
    required Set<String> availableServerAssetHashes,
    bool forceOverwrite = false,
  }) async {
    final storage = ref.read(hiveStorageProvider);
    final appliedSet = storage.loadAppliedOpIds().toSet();

    final ackedOpIds = <String>[];
    final conflicts = <SyncConflict>[];
    final missingAssets = <String>{};
    final appliedEntityRevs = <String, int>{};

    var workingBoards = [...state.boards];
    var currentRev = state.serverRev;
    final touchedBoardIds = <String>{};

    for (final op in ops) {
      // 1. Идемпотентность
      if (appliedSet.contains(op.opId)) {
        ackedOpIds.add(op.opId);
        continue;
      }

      // 2. Проверка наличия всех требуемых ассетов на сервере
      final opMissing = op.requiredAssetHashes
          .where((h) => !availableServerAssetHashes.contains(h.toLowerCase()))
          .toList();
      if (opMissing.isNotEmpty) {
        missingAssets.addAll(opMissing);
        continue;
      }

      final now = DateTime.now().toUtc();

      if (op.entityType == 'board') {
        final idx = workingBoards.indexWhere((b) => b.id == op.boardId);
        if (op.opType == 'delete') {
          if (idx != -1) {
            final existing = workingBoards[idx];
            if (!forceOverwrite && existing.rev > op.baseRev && !existing.isDeleted) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'board',
                  entityId: op.entityId,
                  clientPayload: op.payload,
                  serverPayload: existing.toJson(includeTombstones: false),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: 'delete_vs_edit',
                ),
              );
              continue;
            }
            currentRev++;
            workingBoards[idx] = existing.copyWith(
              deletedAt: now,
              rev: currentRev,
              updatedAt: now,
            );
            touchedBoardIds.add(existing.id);
            appliedEntityRevs[op.entityId] = currentRev;
          }
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        } else {
          currentRev++;
          if (idx != -1) {
            final existing = workingBoards[idx];
            if (!forceOverwrite &&
                existing.rev > op.baseRev &&
                existing.title != (op.payload['title']?.toString() ?? existing.title)) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'board',
                  entityId: op.entityId,
                  clientPayload: op.payload,
                  serverPayload: existing.toJson(includeTombstones: false),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: existing.isDeleted ? 'edit_vs_delete' : 'edit_vs_edit',
                ),
              );
              currentRev--;
              continue;
            }
            workingBoards[idx] = existing.copyWith(
              title: op.payload['title']?.toString() ?? existing.title,
              rev: currentRev,
              clearDeletedAt: true,
              updatedAt: now,
            );
          } else {
            final incoming = MindBoard.fromJson(op.payload).copyWith(
              rev: currentRev,
              updatedAt: now,
            );
            workingBoards.add(incoming);
          }
          touchedBoardIds.add(op.boardId);
          appliedEntityRevs[op.entityId] = currentRev;
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        }
        continue;
      }

      // Находим доску для node / edge
      var bIdx = workingBoards.indexWhere((b) => b.id == op.boardId);
      if (bIdx == -1) {
        if (op.opType == 'delete') {
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
          continue;
        }
        currentRev++;
        workingBoards.add(
          MindBoard(
            id: op.boardId,
            title: 'Синхронизированная доска',
            nodes: const [],
            edges: const [],
            rev: currentRev,
            updatedAt: now,
          ),
        );
        bIdx = workingBoards.length - 1;
      }
      final board = workingBoards[bIdx];

      if (op.entityType == 'node') {
        final nIdx = board.nodes.indexWhere((n) => n.id == op.entityId);
        if (op.opType == 'delete') {
          if (nIdx != -1) {
            final existing = board.nodes[nIdx];
            if (!forceOverwrite && existing.rev > op.baseRev && !existing.isDeleted) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'node',
                  entityId: op.entityId,
                  clientPayload: op.payload,
                  serverPayload: existing.toJson(),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: 'delete_vs_edit',
                ),
              );
              continue;
            }
            currentRev++;
            final updatedNodes = [...board.nodes];
            updatedNodes[nIdx] = existing.copyWith(
              deletedAt: now,
              rev: currentRev,
              updatedAt: now,
            );
            workingBoards[bIdx] = board.copyWith(
              nodes: updatedNodes,
              rev: currentRev,
              updatedAt: now,
            );
            touchedBoardIds.add(board.id);
            appliedEntityRevs[op.entityId] = currentRev;
          }
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        } else {
          final incoming = MindNode.fromJson(op.payload);
          if (nIdx != -1) {
            final existing = board.nodes[nIdx];
            final hasConflict = !forceOverwrite &&
                existing.rev > op.baseRev &&
                !existing.hasSameContentAs(incoming);
            if (hasConflict) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'node',
                  entityId: op.entityId,
                  clientPayload: incoming.toJson(),
                  serverPayload: existing.toJson(),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: existing.isDeleted ? 'edit_vs_delete' : 'edit_vs_edit',
                ),
              );
              continue;
            }
            currentRev++;
            final updatedNodes = [...board.nodes];
            updatedNodes[nIdx] = incoming.copyWith(
              rev: currentRev,
              clearDeletedAt: true,
              updatedAt: now,
            );
            workingBoards[bIdx] = board.copyWith(
              nodes: updatedNodes,
              rev: currentRev,
              updatedAt: now,
            );
          } else {
            currentRev++;
            workingBoards[bIdx] = board.copyWith(
              nodes: [
                ...board.nodes,
                incoming.copyWith(rev: currentRev, updatedAt: now),
              ],
              rev: currentRev,
              updatedAt: now,
            );
          }
          touchedBoardIds.add(board.id);
          appliedEntityRevs[op.entityId] = currentRev;
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        }
      } else if (op.entityType == 'edge') {
        final eIdx = board.edges.indexWhere((e) => e.id == op.entityId);
        if (op.opType == 'delete') {
          if (eIdx != -1) {
            final existing = board.edges[eIdx];
            if (!forceOverwrite && existing.rev > op.baseRev && !existing.isDeleted) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'edge',
                  entityId: op.entityId,
                  clientPayload: op.payload,
                  serverPayload: existing.toJson(),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: 'delete_vs_edit',
                ),
              );
              continue;
            }
            currentRev++;
            final updatedEdges = [...board.edges];
            updatedEdges[eIdx] = existing.copyWith(
              deletedAt: now,
              rev: currentRev,
              updatedAt: now,
            );
            workingBoards[bIdx] = board.copyWith(
              edges: updatedEdges,
              rev: currentRev,
              updatedAt: now,
            );
            touchedBoardIds.add(board.id);
            appliedEntityRevs[op.entityId] = currentRev;
          }
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        } else {
          final incoming = MindEdge.fromJson(op.payload);
          if (eIdx != -1) {
            final existing = board.edges[eIdx];
            if (!forceOverwrite &&
                existing.rev > op.baseRev &&
                (existing.label != incoming.label ||
                    existing.sourcePort != incoming.sourcePort ||
                    existing.targetPort != incoming.targetPort ||
                    existing.isDeleted)) {
              conflicts.add(
                SyncConflict(
                  opId: op.opId,
                  boardId: op.boardId,
                  entityType: 'edge',
                  entityId: op.entityId,
                  clientPayload: incoming.toJson(),
                  serverPayload: existing.toJson(),
                  serverRev: existing.rev,
                  clientUpdatedAtUtc: op.clientUpdatedAtUtc,
                  reason: existing.isDeleted ? 'edit_vs_delete' : 'edit_vs_edit',
                ),
              );
              continue;
            }
            currentRev++;
            final updatedEdges = [...board.edges];
            updatedEdges[eIdx] = incoming.copyWith(
              rev: currentRev,
              clearDeletedAt: true,
              updatedAt: now,
            );
            workingBoards[bIdx] = board.copyWith(
              edges: updatedEdges,
              rev: currentRev,
              updatedAt: now,
            );
          } else {
            currentRev++;
            workingBoards[bIdx] = board.copyWith(
              edges: [
                ...board.edges,
                incoming.copyWith(rev: currentRev, updatedAt: now),
              ],
              rev: currentRev,
              updatedAt: now,
            );
          }
          touchedBoardIds.add(board.id);
          appliedEntityRevs[op.entityId] = currentRev;
          ackedOpIds.add(op.opId);
          appliedSet.add(op.opId);
          await storage.recordAppliedOpId(op.opId);
        }
      }
    }

    if (touchedBoardIds.isNotEmpty) {
      state = state.copyWith(
        boards: workingBoards,
        serverRev: currentRev,
      );
      await storage.saveServerRev(currentRev);
      for (final id in touchedBoardIds) {
        final b = workingBoards.firstWhere((e) => e.id == id);
        await storage.saveBoard(b);
      }
      onBroadcastEvent?.call('rev_advanced', {'serverRev': currentRev});
    }

    return {
      'ackedOpIds': ackedOpIds,
      'conflicts': conflicts.map((c) => c.toJson()).toList(),
      'missingAssets': missingAssets.toList(),
      'appliedEntityRevs': appliedEntityRevs,
      'serverRev': currentRev,
    };
  }

  /// Применяет дельту с ПК (`GET /sync/pull`) на клиенте, НЕ затирая сущности,
  /// по которым в локальном outbox есть неподтверждённые правки или конфликты.
  Future<void> applySyncPull({
    required List<MindBoard> pulledBoards,
    required int newServerRev,
    required Set<String> protectedEntityIds,
  }) async {
    final working = [...state.boards];
    for (final remote in pulledBoards) {
      final idx = working.indexWhere((b) => b.id == remote.id);
      if (idx == -1) {
        working.add(remote);
        continue;
      }
      final local = working[idx];
      if (protectedEntityIds.contains(remote.id)) continue;

      final mergedNodes = <String, MindNode>{
        for (final n in local.nodes) n.id: n,
      };
      for (final rn in remote.nodes) {
        if (protectedEntityIds.contains(rn.id)) continue;
        mergedNodes[rn.id] = rn;
      }

      final mergedEdges = <String, MindEdge>{
        for (final e in local.edges) e.id: e,
      };
      for (final re in remote.edges) {
        if (protectedEntityIds.contains(re.id)) continue;
        mergedEdges[re.id] = re;
      }

      working[idx] = local.copyWith(
        title: remote.title,
        rev: remote.rev,
        deletedAt: remote.deletedAt,
        clearDeletedAt: remote.deletedAt == null,
        updatedAt: remote.updatedAt,
        nodes: mergedNodes.values.toList(),
        edges: mergedEdges.values.toList(),
      );
    }

    final visible = working.where((b) => !b.isDeleted).toList();
    final nextActive = visible.any((b) => b.id == state.activeBoardId)
        ? state.activeBoardId
        : (visible.isNotEmpty ? visible.first.id : state.activeBoardId);

    state = state.copyWith(
      boards: working,
      activeBoardId: nextActive,
      serverRev: math.max(state.serverRev, newServerRev),
    );
    final storage = ref.read(hiveStorageProvider);
    await storage.saveAllBoards(working);
    await storage.saveServerRev(state.serverRev);
  }

  /// Восстановление из бэкапа (предварительно само делает снимок текущего состояния).
  Future<void> restoreFromBackup(String snapshotFileName) async {
    final backupService = ref.read(backupServiceProvider);
    await backupService.createSnapshot(
      boards: state.boards,
      serverRev: state.serverRev,
      reason: 'before_restore',
    );
    final loaded = await backupService.loadSnapshot(snapshotFileName);
    if (loaded.boards.isEmpty) return;

    final visible = loaded.boards.where((b) => !b.isDeleted).toList();
    final nextActive = visible.isNotEmpty ? visible.first.id : loaded.boards.first.id;
    state = state.copyWith(
      boards: loaded.boards,
      activeBoardId: nextActive,
      serverRev: math.max(state.serverRev + 1, loaded.serverRev),
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      history: const HistoryState(),
    );
    final storage = ref.read(hiveStorageProvider);
    await storage.saveAllBoards(loaded.boards);
    await storage.saveActiveBoardId(nextActive);
    await storage.saveServerRev(state.serverRev);
  }

  /// Ручная очистка tombstones старше [age] (например, 90 дней).
  Future<int> purgeOldTombstones(Duration age) async {
    final cutoff = DateTime.now().toUtc().subtract(age);
    var removed = 0;
    final nextBoards = <MindBoard>[];
    for (final b in state.boards) {
      if (b.isDeleted && b.deletedAt!.isBefore(cutoff)) {
        removed++;
        continue;
      }
      final keptNodes = b.nodes.where((n) {
        if (n.isDeleted && n.deletedAt!.isBefore(cutoff)) {
          removed++;
          return false;
        }
        return true;
      }).toList();
      final keptEdges = b.edges.where((e) {
        if (e.isDeleted && e.deletedAt!.isBefore(cutoff)) {
          removed++;
          return false;
        }
        return true;
      }).toList();
      nextBoards.add(b.copyWith(nodes: keptNodes, edges: keptEdges));
    }
    state = state.copyWith(boards: nextBoards);
    await ref.read(hiveStorageProvider).saveAllBoards(nextBoards);
    return removed;
  }

  // --- Undo / Redo ---

  void undo() {
    if (!state.history.canUndo) return;
    final board = state.activeBoard;
    final previous = state.history.past.last;
    final nextPast =
        state.history.past.sublist(0, state.history.past.length - 1);
    final currentSnapshot =
        GraphSnapshot(nodes: board.nodes, edges: board.edges);
    final nextFuture = [...state.history.future, currentSnapshot];
    final rev = _nextRev();

    final updatedBoard = board.copyWith(
      nodes: previous.nodes,
      edges: previous.edges,
      rev: rev,
      updatedAt: DateTime.now().toUtc(),
    );
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == updatedBoard.id) updatedBoard else b,
    ];
    state = state.copyWith(
      boards: updatedBoards,
      history: HistoryState(past: nextPast, future: nextFuture),
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      serverRev: rev,
    );
    _scheduleSave(updatedBoard);
    onBroadcastEvent?.call('board_updated', {'boardId': board.id, 'rev': rev});
  }

  void redo() {
    if (!state.history.canRedo) return;
    final board = state.activeBoard;
    final nextSnap = state.history.future.last;
    final nextFuture =
        state.history.future.sublist(0, state.history.future.length - 1);
    final currentSnapshot =
        GraphSnapshot(nodes: board.nodes, edges: board.edges);
    final nextPast = [...state.history.past, currentSnapshot];
    final rev = _nextRev();

    final updatedBoard = board.copyWith(
      nodes: nextSnap.nodes,
      edges: nextSnap.edges,
      rev: rev,
      updatedAt: DateTime.now().toUtc(),
    );
    final updatedBoards = [
      for (final b in state.boards)
        if (b.id == updatedBoard.id) updatedBoard else b,
    ];
    state = state.copyWith(
      boards: updatedBoards,
      history: HistoryState(past: nextPast, future: nextFuture),
      selectedNodeIds: const {},
      clearSelectedEdge: true,
      serverRev: rev,
    );
    _scheduleSave(updatedBoard);
    onBroadcastEvent?.call('board_updated', {'boardId': board.id, 'rev': rev});
  }

  // --- Демо-граф и авто-раскладка ---

  void loadDemoGraph() {
    final demo = DemoGraphGenerator.generate();
    _commitGraphMutation(
      demo.nodes,
      demo.edges,
      selectedNodeIds: const {},
    );
  }

  void autoLayout() {
    final board = state.activeBoard;
    final activeNodes = board.activeNodes;
    if (activeNodes.isEmpty) return;

    final childrenMap = <String, List<String>>{};
    final inDegree = <String, int>{
      for (final n in activeNodes) n.id: 0,
    };

    for (final e in board.activeEdges) {
      childrenMap.putIfAbsent(e.sourceId, () => []).add(e.targetId);
      inDegree[e.targetId] = (inDegree[e.targetId] ?? 0) + 1;
    }

    final roots = activeNodes
        .where((n) => (inDegree[n.id] ?? 0) == 0)
        .map((n) => n.id)
        .toList();
    if (roots.isEmpty) {
      roots.add(activeNodes.first.id);
    }

    final visited = <String>{};
    final levels = <int, List<String>>{};
    final queue = <({String id, int depth})>[
      for (final r in roots) (id: r, depth: 0),
    ];

    while (queue.isNotEmpty) {
      final item = queue.removeAt(0);
      if (!visited.add(item.id)) continue;
      levels.putIfAbsent(item.depth, () => []).add(item.id);
      for (final childId in childrenMap[item.id] ?? const <String>[]) {
        if (!visited.contains(childId)) {
          queue.add((id: childId, depth: item.depth + 1));
        }
      }
    }

    for (final n in activeNodes) {
      if (!visited.contains(n.id)) {
        levels.putIfAbsent(0, () => []).add(n.id);
      }
    }

    const startX = 12000.0;
    const startY = 12500.0;
    const colGap = 360.0;
    const rowGap = 210.0;

    final newPositions = <String, ({double x, double y})>{};
    final maxDepth = levels.keys.fold<int>(0, math.max);

    for (var d = 0; d <= maxDepth; d++) {
      final ids = levels[d] ?? const [];
      final totalHeight = (ids.length - 1) * rowGap;
      for (var i = 0; i < ids.length; i++) {
        newPositions[ids[i]] = (
          x: startX + d * colGap,
          y: startY - totalHeight / 2 + i * rowGap,
        );
      }
    }

    final now = DateTime.now().toUtc();
    final nextRev = state.serverRev + 1;
    final nextNodes = [
      for (final n in board.nodes)
        if (newPositions.containsKey(n.id))
          n.copyWith(
            x: newPositions[n.id]!.x,
            y: newPositions[n.id]!.y,
            rev: nextRev,
            updatedAt: now,
          )
        else
          n,
    ];

    _commitGraphMutation(nextNodes, board.edges);
  }

  PortSide _oppositePort(PortSide side) {
    return switch (side) {
      PortSide.top => PortSide.bottom,
      PortSide.right => PortSide.left,
      PortSide.bottom => PortSide.top,
      PortSide.left => PortSide.right,
    };
  }
}

final graphProvider = NotifierProvider<GraphNotifier, GraphWorkspaceState>(
  GraphNotifier.new,
);
