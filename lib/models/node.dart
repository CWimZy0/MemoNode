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

enum NodeKind {
  text('Заметка'),
  image('Картинка'),
  portal('Портал');

  const NodeKind(this.label);
  final String label;

  static NodeKind fromName(String? name) {
    return NodeKind.values.firstWhere(
      (e) => e.name == name,
      orElse: () => NodeKind.text,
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
    this.kind = NodeKind.text,
    this.isCollapsed = false,
    this.isLocked = false,
    this.frameId,
    this.linkedBoardId,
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
  final NodeKind kind;
  final bool isCollapsed;
  final bool isLocked;
  final String? frameId;
  final String? linkedBoardId;
  final List<NodeAttachment> attachments;
  final int rev;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isDeleted => deletedAt != null;
  bool get isImageNode => kind == NodeKind.image;
  bool get isPortalNode => kind == NodeKind.portal;
  double get estimatedHeight {
    if (isCollapsed) return 84.0;
    if (isImageNode) return 240.0;
    if (isPortalNode) return 96.0;
    return 168.0;
  }

  MindNode copyWith({
    String? id,
    String? title,
    String? content,
    double? x,
    double? y,
    double? width,
    NodeStatus? status,
    NodeKind? kind,
    bool? isCollapsed,
    bool? isLocked,
    String? frameId,
    bool clearFrameId = false,
    String? linkedBoardId,
    bool clearLinkedBoardId = false,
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
      kind: kind ?? this.kind,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      isLocked: isLocked ?? this.isLocked,
      frameId: clearFrameId ? null : (frameId ?? this.frameId),
      linkedBoardId:
          clearLinkedBoardId ? null : (linkedBoardId ?? this.linkedBoardId),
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
        kind != other.kind ||
        isCollapsed != other.isCollapsed ||
        isLocked != other.isLocked ||
        frameId != other.frameId ||
        linkedBoardId != other.linkedBoardId ||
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
      if (kind != NodeKind.text) 'kind': kind.name,
      'isCollapsed': isCollapsed,
      if (isLocked) 'isLocked': true,
      if (frameId != null && frameId!.isNotEmpty) 'frameId': frameId,
      if (linkedBoardId != null && linkedBoardId!.isNotEmpty)
        'linkedBoardId': linkedBoardId,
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
    final rawLinkedBoardId = json['linkedBoardId']?.toString();
    return MindNode(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 12000.0,
      y: (json['y'] as num?)?.toDouble() ?? 12000.0,
      width: (json['width'] as num?)?.toDouble() ?? 264.0,
      status: NodeStatus.fromName(json['status']?.toString()),
      kind: NodeKind.fromName(json['kind']?.toString()),
      isCollapsed: json['isCollapsed'] as bool? ?? false,
      isLocked: json['isLocked'] as bool? ?? false,
      frameId: (rawFrameId != null && rawFrameId.isNotEmpty) ? rawFrameId : null,
      linkedBoardId:
          (rawLinkedBoardId != null && rawLinkedBoardId.isNotEmpty)
              ? rawLinkedBoardId
              : null,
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
