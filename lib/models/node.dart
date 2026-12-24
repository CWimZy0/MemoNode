import 'package:flutter/foundation.dart';
import 'attachment.dart';

enum NodeStatus {
  thought('Мысль'),
  argument('Аргумент'),
  question('Вопрос'),
  summary('Итог');

  const NodeStatus(this.label);
  final String label;

  static NodeStatus fromName(String? name) {
    return NodeStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => NodeStatus.thought,
    );
  }
}

enum PortSide {
  top,
  right,
  bottom,
  left;

  static PortSide fromName(String? name) {
    return PortSide.values.firstWhere(
      (e) => e.name == name,
      orElse: () => PortSide.right,
    );
  }
}

DateTime _parseUtcDate(dynamic raw, DateTime fallback) {
  if (raw == null) return fallback;
  final parsed = DateTime.tryParse(raw.toString());
  if (parsed == null) return fallback;
  return parsed.isUtc ? parsed : parsed.toUtc();
}

@immutable
class MindNode {
  const MindNode({
    required this.id,
    required this.title,
    required this.content,
    required this.x,
    required this.y,
    this.width = 264.0,
    this.status = NodeStatus.thought,
    this.isCollapsed = false,
    this.frameId,
    this.attachments = const [],
    this.rev = 0,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final double x;
  final double y;
  final double width;
  final NodeStatus status;
  final bool isCollapsed;
  final String? frameId;
  final List<NodeAttachment> attachments;
  final int rev;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isDeleted => deletedAt != null;
  double get estimatedHeight => isCollapsed ? 84.0 : 168.0;

  MindNode copyWith({
    String? id,
    String? title,
    String? content,
    double? x,
    double? y,
    double? width,
    NodeStatus? status,
    bool? isCollapsed,
    String? frameId,
    bool clearFrameId = false,
    List<NodeAttachment>? attachments,
    int? rev,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MindNode(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      status: status ?? this.status,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      frameId: clearFrameId ? null : (frameId ?? this.frameId),
      attachments: attachments ?? this.attachments,
      rev: rev ?? this.rev,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Сравнение смыслового содержимого (для определения реальных конфликтов).
  bool hasSameContentAs(MindNode other) {
    if (title != other.title ||
        content != other.content ||
        status != other.status ||
        isCollapsed != other.isCollapsed ||
        frameId != other.frameId ||
        isDeleted != other.isDeleted ||
        attachments.length != other.attachments.length) {
      return false;
    }
    for (var i = 0; i < attachments.length; i++) {
      final a = attachments[i];
      final b = other.attachments[i];
      if (a.id != b.id ||
          a.label != b.label ||
          a.target != b.target ||
          a.isImage != b.isImage ||
          a.showAsButton != b.showAsButton) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'x': x,
      'y': y,
      'width': width,
      'status': status.name,
      'isCollapsed': isCollapsed,
      if (frameId != null && frameId!.isNotEmpty) 'frameId': frameId,
      'attachments': attachments.map((a) => a.toJson()).toList(),
      'rev': rev,
      if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory MindNode.fromJson(Map<dynamic, dynamic> json) {
    final now = DateTime.now().toUtc();
    final rawAttachments = (json['attachments'] as List<dynamic>?) ?? const [];
    final rawDeleted = json['deletedAt'];
    final rawFrameId = json['frameId']?.toString();
    return MindNode(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 12000.0,
      y: (json['y'] as num?)?.toDouble() ?? 12000.0,
      width: (json['width'] as num?)?.toDouble() ?? 264.0,
      status: NodeStatus.fromName(json['status']?.toString()),
      isCollapsed: json['isCollapsed'] as bool? ?? false,
      frameId: (rawFrameId != null && rawFrameId.isNotEmpty) ? rawFrameId : null,
      attachments: rawAttachments
          .whereType<Map<dynamic, dynamic>>()
          .map(NodeAttachment.fromJson)
          .toList(),
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      deletedAt: rawDeleted != null ? _parseUtcDate(rawDeleted, now) : null,
      createdAt: _parseUtcDate(json['createdAt'], now),
      updatedAt: _parseUtcDate(json['updatedAt'], now),
    );
  }
}
