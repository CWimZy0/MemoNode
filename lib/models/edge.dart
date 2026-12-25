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

enum EdgeLineStyle {
  solid('Сплошная'),
  dashed('Пунктир');

  const EdgeLineStyle(this.label);
  final String label;

  static EdgeLineStyle fromName(String? name) {
    return EdgeLineStyle.values.firstWhere(
      (e) => e.name == name,
      orElse: () => EdgeLineStyle.solid,
    );
  }
}

enum EdgeArrowMode {
  forward('Стрелка →'),
  bidirectional('Двусторонняя ↔'),
  none('Линия —');

  const EdgeArrowMode(this.label);
  final String label;

  static EdgeArrowMode fromName(String? name) {
    return EdgeArrowMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => EdgeArrowMode.forward,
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
    this.lineStyle = EdgeLineStyle.solid,
    this.arrowMode = EdgeArrowMode.forward,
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
  final EdgeLineStyle lineStyle;
  final EdgeArrowMode arrowMode;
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
    EdgeLineStyle? lineStyle,
    EdgeArrowMode? arrowMode,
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
      lineStyle: lineStyle ?? this.lineStyle,
      arrowMode: arrowMode ?? this.arrowMode,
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
      if (lineStyle != EdgeLineStyle.solid) 'lineStyle': lineStyle.name,
      if (arrowMode != EdgeArrowMode.forward) 'arrowMode': arrowMode.name,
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
      lineStyle: EdgeLineStyle.fromName(json['lineStyle']?.toString()),
      arrowMode: EdgeArrowMode.fromName(json['arrowMode']?.toString()),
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
