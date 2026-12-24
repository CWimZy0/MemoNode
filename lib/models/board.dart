import 'package:flutter/foundation.dart';
import 'edge.dart';
import 'node.dart';

@immutable
class MindBoard {
  const MindBoard({
    required this.id,
    required this.title,
    required this.nodes,
    required this.edges,
    this.rev = 0,
    this.deletedAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final List<MindNode> nodes;
  final List<MindEdge> edges;
  final int rev;
  final DateTime? deletedAt;
  final DateTime updatedAt;

  bool get isDeleted => deletedAt != null;

  List<MindNode> get activeNodes =>
      nodes.where((n) => !n.isDeleted).toList(growable: false);

  List<MindEdge> get activeEdges =>
      edges.where((e) => !e.isDeleted).toList(growable: false);

  MindBoard copyWith({
    String? id,
    String? title,
    List<MindNode>? nodes,
    List<MindEdge>? edges,
    int? rev,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    DateTime? updatedAt,
  }) {
    return MindBoard(
      id: id ?? this.id,
      title: title ?? this.title,
      nodes: nodes ?? this.nodes,
      edges: edges ?? this.edges,
      rev: rev ?? this.rev,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson({bool includeTombstones = true}) {
    final exportNodes = includeTombstones ? nodes : activeNodes;
    final exportEdges = includeTombstones ? edges : activeEdges;
    return {
      'id': id,
      'title': title,
      'nodes': exportNodes.map((e) => e.toJson()).toList(),
      'edges': exportEdges.map((e) => e.toJson()).toList(),
      'rev': rev,
      if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory MindBoard.fromJson(Map<dynamic, dynamic> json) {
    final rawNodes = (json['nodes'] as List<dynamic>?) ?? const [];
    final rawEdges = (json['edges'] as List<dynamic>?) ?? const [];
    final rawDeleted = json['deletedAt'];
    final parsedUpdated =
        DateTime.tryParse(json['updatedAt']?.toString() ?? '')?.toUtc() ??
            DateTime.now().toUtc();
    return MindBoard(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Новая доска',
      nodes: rawNodes
          .whereType<Map<dynamic, dynamic>>()
          .map(MindNode.fromJson)
          .toList(),
      edges: rawEdges
          .whereType<Map<dynamic, dynamic>>()
          .map(MindEdge.fromJson)
          .toList(),
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      deletedAt: rawDeleted != null
          ? DateTime.tryParse(rawDeleted.toString())?.toUtc()
          : null,
      updatedAt: parsedUpdated,
    );
  }
}
