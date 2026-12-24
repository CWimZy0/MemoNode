import 'package:flutter/foundation.dart';
import 'edge.dart';
import 'node.dart';

@immutable
class GraphSnapshot {
  const GraphSnapshot({
    required this.nodes,
    required this.edges,
  });

  final List<MindNode> nodes;
  final List<MindEdge> edges;
}

@immutable
class HistoryState {
  const HistoryState({
    this.past = const [],
    this.future = const [],
  });

  final List<GraphSnapshot> past;
  final List<GraphSnapshot> future;

  bool get canUndo => past.isNotEmpty;
  bool get canRedo => future.isNotEmpty;
}
