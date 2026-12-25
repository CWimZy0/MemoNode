import 'dart:ui';
import 'package:flutter/foundation.dart';

enum FrameAccent {
  primary('Основной'),
  secondary('Вторичный'),
  tertiary('Акцент'),
  neutral('Нейтральный');

  const FrameAccent(this.label);
  final String label;

  static FrameAccent fromName(String? name) {
    return FrameAccent.values.firstWhere(
      (e) => e.name == name,
      orElse: () => FrameAccent.primary,
    );
  }
}

DateTime _parseFrameUtcDate(dynamic raw, DateTime fallback) {
  if (raw == null) return fallback;
  final parsed = DateTime.tryParse(raw.toString());
  if (parsed == null) return fallback;
  return parsed.isUtc ? parsed : parsed.toUtc();
}

@immutable
class MindFrame {
  const MindFrame({
    required this.id,
    required this.title,
    required this.x,
    required this.y,
    this.width = 560.0,
    this.height = 380.0,
    this.accent = FrameAccent.primary,
    this.isCollapsed = false,
    this.isLocked = false,
    this.rev = 0,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final double x;
  final double y;
  final double width;
  final double height;
  final FrameAccent accent;
  final bool isCollapsed;
  final bool isLocked;
  final int rev;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  static const double minWidth = 280.0;
  static const double minHeight = 200.0;
  static const double headerHeight = 40.0;
  static const double collapsedCardWidth = 284.0;
  static const double collapsedCardHeight = 104.0;

  bool get isDeleted => deletedAt != null;

  /// Полный прямоугольник развёрнутого фрейма в мировых координатах.
  Rect get worldRect => Rect.fromLTWH(x, y, width, height);

  /// Прямоугольник заголовка развёрнутого фрейма.
  Rect get headerRect => Rect.fromLTWH(x, y, width, headerHeight);

  MindFrame copyWith({
    String? id,
    String? title,
    double? x,
    double? y,
    double? width,
    double? height,
    FrameAccent? accent,
    bool? isCollapsed,
    bool? isLocked,
    int? rev,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MindFrame(
      id: id ?? this.id,
      title: title ?? this.title,
      x: x ?? this.x,
      y: y ?? this.y,
      width: (width ?? this.width).clamp(minWidth, 12000.0),
      height: (height ?? this.height).clamp(minHeight, 12000.0),
      accent: accent ?? this.accent,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      isLocked: isLocked ?? this.isLocked,
      rev: rev ?? this.rev,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Сравнение смысловых параметров фрейма для обнаружения конфликтов синхронизации.
  bool hasSameContentAs(MindFrame other) {
    return title == other.title &&
        accent == other.accent &&
        isCollapsed == other.isCollapsed &&
        isLocked == other.isLocked &&
        isDeleted == other.isDeleted &&
        (width - other.width).abs() < 1.0 &&
        (height - other.height).abs() < 1.0;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'accent': accent.name,
      'isCollapsed': isCollapsed,
      if (isLocked) 'isLocked': true,
      'rev': rev,
      if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory MindFrame.fromJson(Map<dynamic, dynamic> json) {
    final now = DateTime.now().toUtc();
    final rawDeleted = json['deletedAt'];
    return MindFrame(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Фрейм',
      x: (json['x'] as num?)?.toDouble() ?? 12000.0,
      y: (json['y'] as num?)?.toDouble() ?? 12000.0,
      width: ((json['width'] as num?)?.toDouble() ?? 560.0)
          .clamp(minWidth, 12000.0),
      height: ((json['height'] as num?)?.toDouble() ?? 380.0)
          .clamp(minHeight, 12000.0),
      accent: FrameAccent.fromName(json['accent']?.toString()),
      isCollapsed: json['isCollapsed'] as bool? ?? false,
      isLocked: json['isLocked'] as bool? ?? false,
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      deletedAt: rawDeleted != null ? _parseFrameUtcDate(rawDeleted, now) : null,
      createdAt: _parseFrameUtcDate(json['createdAt'], now),
      updatedAt: _parseFrameUtcDate(json['updatedAt'], now),
    );
  }
}
