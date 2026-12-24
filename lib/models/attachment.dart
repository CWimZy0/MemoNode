import 'package:flutter/foundation.dart';

enum AttachmentType {
  file,
  link;

  static AttachmentType fromName(String? name) {
    return AttachmentType.values.firstWhere(
      (e) => e.name == name,
      orElse: () => AttachmentType.link,
    );
  }
}

@immutable
class NodeAttachment {
  const NodeAttachment({
    required this.id,
    required this.type,
    required this.label,
    required this.target,
    required this.isImage,
    this.showAsButton = true,
  });

  final String id;
  final AttachmentType type;
  final String label;
  final String target;
  final bool isImage;
  final bool showAsButton;

  static const _imageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
  };

  static bool looksLikeImage(String pathOrUrl) {
    final lower = pathOrUrl.trim().toLowerCase();
    final withoutQuery = lower.split('?').first.split('#').first;
    for (final ext in _imageExtensions) {
      if (withoutQuery.endsWith(ext)) return true;
    }
    final uri = Uri.tryParse(lower);
    if (uri != null &&
        (uri.host == 'eblo.id' || uri.host.endsWith('.eblo.id')) &&
        uri.pathSegments.isNotEmpty) {
      return true;
    }
    return false;
  }

  static String defaultLabelForUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri != null && uri.host.isNotEmpty) {
      var host = uri.host;
      if (host.startsWith('www.')) host = host.substring(4);
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isNotEmpty) {
        final tail = segments.last;
        if (tail.length <= 24) {
          return '$host/$tail';
        }
      }
      return host;
    }
    return 'Открыть сайт';
  }

  NodeAttachment copyWith({
    String? id,
    AttachmentType? type,
    String? label,
    String? target,
    bool? isImage,
    bool? showAsButton,
  }) {
    final nextIsImage = isImage ?? this.isImage;
    // Исправление рассинхрона: если вложение помечено как картинка,
    // отдельная кнопка не должна дублироваться, если явно не задано обратное.
    final nextShowAsButton =
        showAsButton ?? (isImage != null ? !nextIsImage : this.showAsButton);
    return NodeAttachment(
      id: id ?? this.id,
      type: type ?? this.type,
      label: label ?? this.label,
      target: target ?? this.target,
      isImage: nextIsImage,
      showAsButton: nextShowAsButton,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'label': label,
      'target': target,
      'isImage': isImage,
      'showAsButton': showAsButton,
    };
  }

  factory NodeAttachment.fromJson(Map<dynamic, dynamic> json) {
    final target = json['target']?.toString() ?? '';
    return NodeAttachment(
      id: json['id']?.toString() ?? '',
      type: AttachmentType.fromName(json['type']?.toString()),
      label: json['label']?.toString() ?? 'Файл',
      target: target,
      isImage: json['isImage'] as bool? ?? looksLikeImage(target),
      showAsButton: json['showAsButton'] as bool? ?? true,
    );
  }
}
