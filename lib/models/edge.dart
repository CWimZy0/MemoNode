import 'package:flutter/foundation.dart';
import 'node.dart';

enum EdgeMeaning {
  consequence('следовательно'),
  contradiction('но'),
  example('пример'),
  support('поддержка'),
  custom('связь');

  const EdgeMeaning(this.defaultLabel);
  final String defaultLabel;

  static EdgeMeaning fromName(String? name) {
    return EdgeMeaning.values.firstWhere(
      (e) => e.name == name,
      orElse: () => EdgeMeaning.custom,
    );
  }
}

@immutable
class MindEdge {
  const MindEdge({
    required this.id,
    required this.sourceId,
    required this.sourcePort,
    required this.targetId,
    required this.targetPort,
    this.label = '',
    this.meaning = EdgeMeaning.custom,
    this.rev = 0,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String sourceId;
  final PortSide sourcePort;
  final String targetId;
  final PortSide targetPort;
  final String label;
  final EdgeMeaning meaning;
  final int rev;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  MindEdge copyWith({
    String? id,
    String? sourceId,
    PortSide? sourcePort,
    String? targetId,
    PortSide? targetPort,
    String? label,
    EdgeMeaning? meaning,
    int? rev,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return MindEdge(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      sourcePort: sourcePort ?? this.sourcePort,
      targetId: targetId ?? this.targetId,
      targetPort: targetPort ?? this.targetPort,
      label: label ?? this.label,
      meaning: meaning ?? this.meaning,
      rev: rev ?? this.rev,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sourceId': sourceId,
      'sourcePort': sourcePort.name,
      'targetId': targetId,
      'targetPort': targetPort.name,
      'label': label,
      'meaning': meaning.name,
      'rev': rev,
      if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
      if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
    };
  }

  factory MindEdge.fromJson(Map<dynamic, dynamic> json) {
    final rawUpdated = json['updatedAt'];
    final rawDeleted = json['deletedAt'];
    return MindEdge(
      id: json['id']?.toString() ?? '',
      sourceId: json['sourceId']?.toString() ?? '',
      sourcePort: PortSide.fromName(json['sourcePort']?.toString()),
      targetId: json['targetId']?.toString() ?? '',
      targetPort: PortSide.fromName(json['targetPort']?.toString()),
      label: json['label']?.toString() ?? '',
      meaning: EdgeMeaning.fromName(json['meaning']?.toString()),
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      updatedAt: rawUpdated != null
          ? DateTime.tryParse(rawUpdated.toString())?.toUtc()
          : null,
      deletedAt: rawDeleted != null
          ? DateTime.tryParse(rawDeleted.toString())?.toUtc()
          : null,
    );
  }
}
