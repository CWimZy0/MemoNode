import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../models/edge.dart';
import '../../models/frame.dart';
import '../../models/node.dart';
import '../../theme/mind_theme_extension.dart';
import 'canvas_geometry.dart';

class CanvasBackgroundPainter extends CustomPainter {
  CanvasBackgroundPainter({
    required this.matrix,
    required this.edges,
    required this.routesByEdgeId,
    required this.selectedEdgeId,
    required this.colorScheme,
    this.frames = const [],
    this.frameMemberCounts = const {},
    this.selectedFrameId,
    this.dimmedEdgeIds = const {},
    this.dimmedFrameIds = const {},
    this.themeExtension,
    this.hiddenEdgeId,
    this.draftStart,
    this.draftEnd,
    this.draftSourcePort,
    this.marqueeRectScreen,
    this.snapGuides = const [],
    this.showGrid = true,
  });

  final Matrix4 matrix;
  final List<MindEdge> edges;
  final Map<String, EdgeRoute> routesByEdgeId;
  final String? selectedEdgeId;
  final ColorScheme colorScheme;
  final List<MindFrame> frames;
  final Map<String, int> frameMemberCounts;
  final String? selectedFrameId;
  final Set<String> dimmedEdgeIds;
  final Set<String> dimmedFrameIds;
  final MindThemeExtension? themeExtension;
  final String? hiddenEdgeId;
  final Offset? draftStart;
  final Offset? draftEnd;
  final PortSide? draftSourcePort;
  final Rect? marqueeRectScreen;
  final List<({Offset start, Offset end})> snapGuides;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) {
      _paintDotGrid(canvas, size);
    }
    _paintExpandedFrames(canvas, size);
    _paintEdges(canvas, size);
    _paintSnapGuides(canvas);
    _paintDraftEdge(canvas);
    _paintMarquee(canvas);
  }

  (Color fill, Color headerFill, Color border, Color titleColor)
      _resolveFramePalette(MindFrame frame, bool isSelected) {
    final (container, onContainer, accent) = switch (frame.accent) {
      FrameAccent.primary => (
          colorScheme.primaryContainer,
          colorScheme.onPrimaryContainer,
          colorScheme.primary,
        ),
      FrameAccent.secondary => (
          colorScheme.secondaryContainer,
          colorScheme.onSecondaryContainer,
          colorScheme.secondary,
        ),
      FrameAccent.tertiary => (
          colorScheme.tertiaryContainer,
          colorScheme.onTertiaryContainer,
          colorScheme.tertiary,
        ),
      FrameAccent.neutral => (
          colorScheme.surfaceContainerHighest,
          colorScheme.onSurface,
          colorScheme.outline,
        ),
    };
    return (
      container.withValues(alpha: isSelected ? 0.24 : 0.14),
      container.withValues(alpha: isSelected ? 0.72 : 0.48),
      isSelected ? colorScheme.primary : accent.withValues(alpha: 0.65),
      onContainer,
    );
  }

  void _paintExpandedFrames(Canvas canvas, Size size) {
    if (frames.isEmpty) return;
    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];
    final viewportRect = Offset.zero & size;

    for (final frame in frames) {
      if (frame.isCollapsed) continue;
      final screenRect = Rect.fromLTWH(
        frame.x * scale + tx,
        frame.y * scale + ty,
        frame.width * scale,
        frame.height * scale,
      );
      if (!viewportRect.overlaps(screenRect.inflate(24))) continue;

      final isSelected = frame.id == selectedFrameId;
      final opacity = dimmedFrameIds.contains(frame.id) ? 0.2 : 1.0;
      final (fill, headerFill, border, titleColor) =
          _resolveFramePalette(frame, isSelected);

      Color applyOpacity(Color c) =>
          c.withValues(alpha: (c.a * opacity).clamp(0.0, 1.0));

      final radius = Radius.circular((20.0 * scale).clamp(8.0, 24.0));
      final outerRRect = RRect.fromRectAndRadius(screenRect, radius);

      // Полупрозрачная заливка контейнера фрейма
      canvas.drawRRect(
        outerRRect,
        Paint()
          ..color = applyOpacity(fill)
          ..style = PaintingStyle.fill,
      );

      // Плашка заголовка фрейма сверху
      final headerScreenH =
          math.min(MindFrame.headerHeight * scale, screenRect.height);
      final headerRect = Rect.fromLTWH(
        screenRect.left,
        screenRect.top,
        screenRect.width,
        headerScreenH,
      );
      final headerRRect = RRect.fromRectAndCorners(
        headerRect,
        topLeft: radius,
        topRight: radius,
      );
      canvas.drawRRect(
        headerRRect,
        Paint()
          ..color = applyOpacity(headerFill)
          ..style = PaintingStyle.fill,
      );

      // Рамка фрейма
      canvas.drawRRect(
        outerRRect,
        Paint()
          ..color = applyOpacity(border)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 2.5 : 1.5,
      );

      // Заголовок + счётчик нод + кнопка сворачивания в правом верхнем углу
      if (scale > 0.25 && screenRect.width > 60) {
        final count = frameMemberCounts[frame.id] ?? 0;
        final countSuffix = count > 0 ? ' · $count' : '';
        final lockPrefix = frame.isLocked ? 'Закреплён · ' : '';
        final fontSize = (13.0 * scale).clamp(10.0, 16.0);
        final baseStyle = TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: applyOpacity(titleColor),
        );
        final tp = TextPainter(
          text: TextSpan(
            text: '$lockPrefix${frame.title}$countSuffix',
            style: themeExtension != null
                ? themeExtension!.applyTagTypography(baseStyle)
                : baseStyle,
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: math.max(20.0, screenRect.width - 56.0 * scale));

        tp.paint(
          canvas,
          Offset(
            screenRect.left + 14.0 * scale,
            screenRect.top + (headerScreenH - tp.height) / 2,
          ),
        );

        // Иконка-пилюля «Свернуть в супер-ноду» справа на шапке
        if (screenRect.width > 120 * scale) {
          final btnSize = (24.0 * scale).clamp(16.0, 28.0);
          final btnRect = Rect.fromCenter(
            center: Offset(
              screenRect.right - (18.0 * scale),
              screenRect.top + headerScreenH / 2,
            ),
            width: btnSize,
            height: btnSize,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              btnRect,
              Radius.circular(btnSize * 0.35),
            ),
            Paint()
              ..color = applyOpacity(
                colorScheme.surfaceContainerHigh.withValues(alpha: 0.8),
              ),
          );
          // Две сходящиеся скобки (визуальный знак collapse)
          final iconPaint = Paint()
            ..color = applyOpacity(titleColor)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (1.6 * scale).clamp(1.1, 2.0);
          final cx = btnRect.center.dx;
          final cy = btnRect.center.dy;
          final arm = btnSize * 0.18;
          final path = Path()
            ..moveTo(cx - arm, cy - arm * 1.15)
            ..lineTo(cx, cy - arm * 0.15)
            ..lineTo(cx + arm, cy - arm * 1.15)
            ..moveTo(cx - arm, cy + arm * 1.15)
            ..lineTo(cx, cy + arm * 0.15)
            ..lineTo(cx + arm, cy + arm * 1.15);
          canvas.drawPath(path, iconPaint);
        }
      }

      // Уголок ресайза в правом нижнем углу для выделенного незаблокированного фрейма
      if (isSelected && !frame.isLocked) {
        final handleRadius = (6.0 * scale).clamp(4.5, 8.0);
        final corner = screenRect.bottomRight;
        canvas.drawCircle(
          corner,
          handleRadius,
          Paint()..color = applyOpacity(colorScheme.primary),
        );
        canvas.drawCircle(
          corner,
          handleRadius,
          Paint()
            ..color = applyOpacity(colorScheme.onPrimary)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  void _paintDotGrid(Canvas canvas, Size size) {
    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];

    double step = 32.0 * scale;
    while (step < 20.0) {
      step *= 2.0;
    }

    final startX = tx % step;
    final startY = ty % step;

    final cols = ((size.width - startX) / step).ceil().clamp(0, 2000);
    final rows = ((size.height - startY) / step).ceil().clamp(0, 2000);
    if (cols == 0 || rows == 0) return;

    final points = Float32List(cols * rows * 2);
    var idx = 0;
    for (var c = 0; c < cols; c++) {
      final x = startX + c * step;
      for (var r = 0; r < rows; r++) {
        points[idx++] = x;
        points[idx++] = startY + r * step;
      }
    }

    final diameter = (2.6 * scale).clamp(1.6, 4.4);
    final dotAlpha = themeExtension?.gridDotAlpha ?? 0.65;
    final dotPaint = Paint()
      ..color = colorScheme.outlineVariant.withValues(alpha: dotAlpha)
      ..strokeWidth = diameter
      ..strokeCap = StrokeCap.round;

    canvas.drawRawPoints(PointMode.points, points, dotPaint);
  }

  void _paintEdges(Canvas canvas, Size size) {
    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];

    Offset toScreen(Offset world) =>
        Offset(world.dx * scale + tx, world.dy * scale + ty);

    final viewportRect = Offset.zero & size;

    for (final edge in edges) {
      if (edge.id == hiddenEdgeId) continue;
      final route = routesByEdgeId[edge.id];
      if (route == null) continue;

      final wb = route.worldBounds();
      final screenBounds = Rect.fromLTRB(
        wb.left * scale + tx - 60,
        wb.top * scale + ty - 60,
        wb.right * scale + tx + 60,
        wb.bottom * scale + ty + 60,
      );
      if (!viewportRect.overlaps(screenBounds)) continue;

      final isSelected = edge.id == selectedEdgeId;
      final isDimmed = !isSelected && dimmedEdgeIds.contains(edge.id);
      final baseColor = isSelected ? colorScheme.primary : colorScheme.outline;
      final edgeColor =
          isDimmed ? baseColor.withValues(alpha: 0.2) : baseColor;
      final paint = Paint()
        ..color = edgeColor
        ..strokeWidth = isSelected ? 3.0 : 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final Path path;
      if (route.isBezier) {
        final s0 = toScreen(route.p0);
        final s1 = toScreen(route.p1);
        final s2 = toScreen(route.p2);
        final s3 = toScreen(route.p3);
        path = Path()
          ..moveTo(s0.dx, s0.dy)
          ..cubicTo(s1.dx, s1.dy, s2.dx, s2.dy, s3.dx, s3.dy);
      } else {
        final screenPts = route.points.map(toScreen).toList();
        path = _buildRoundedPolylinePath(screenPts, 18.0 * scale);
      }

      if (edge.lineStyle == EdgeLineStyle.dashed) {
        final dashed = _buildDashedPath(
          path,
          dashLength: 8.0 * scale.clamp(0.6, 1.4),
          gapLength: 6.0 * scale.clamp(0.6, 1.4),
        );
        canvas.drawPath(dashed, paint);
      } else {
        canvas.drawPath(path, paint);
      }

      final arrowSize = (isSelected ? 10.0 : 8.5) * scale.clamp(0.7, 1.3);
      if (edge.arrowMode == EdgeArrowMode.forward ||
          edge.arrowMode == EdgeArrowMode.bidirectional) {
        _paintArrowHead(
          canvas,
          toScreen(route.arrowFrom),
          toScreen(route.arrowTip),
          paint.color,
          arrowSize,
        );
      }
      if (edge.arrowMode == EdgeArrowMode.bidirectional) {
        final startTip = route.isBezier
            ? toScreen(route.p0)
            : (route.points.isNotEmpty ? toScreen(route.points.first) : null);
        final startFrom = route.isBezier
            ? toScreen(route.p1)
            : (route.points.length >= 2 ? toScreen(route.points[1]) : null);
        if (startTip != null && startFrom != null) {
          _paintArrowHead(
            canvas,
            startFrom,
            startTip,
            paint.color,
            arrowSize,
          );
        }
      }

      final displayLabel = edge.label.trim().isNotEmpty
          ? edge.label.trim()
          : (edge.meaning != EdgeMeaning.custom
              ? edge.meaning.defaultLabel
              : '');

      if (displayLabel.isNotEmpty && scale > 0.35) {
        final center = toScreen(route.midpoint());
        _paintEdgeLabel(
          canvas,
          center,
          displayLabel,
          isSelected,
          opacity: isDimmed ? 0.2 : 1.0,
        );
      }
    }
  }

  Path _buildDashedPath(
    Path source, {
    required double dashLength,
    required double gapLength,
  }) {
    final result = Path();
    for (final metric in source.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        result.addPath(metric.extractPath(distance, next), Offset.zero);
        distance = next + gapLength;
      }
    }
    return result;
  }

  Path _buildRoundedPolylinePath(List<Offset> pts, double cornerRadius) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts.last.dx, pts.last.dy);
      return path;
    }

    for (var i = 1; i < pts.length - 1; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final next = pts[i + 1];

      final v1 = prev - curr;
      final v2 = next - curr;
      final len1 = v1.distance;
      final len2 = v2.distance;

      if (len1 < 0.5 || len2 < 0.5) {
        path.lineTo(curr.dx, curr.dy);
        continue;
      }

      final r = math.min(cornerRadius, math.min(len1, len2) * 0.45);
      final pBefore = curr + (v1 / len1) * r;
      final pAfter = curr + (v2 / len2) * r;

      path.lineTo(pBefore.dx, pBefore.dy);
      path.quadraticBezierTo(curr.dx, curr.dy, pAfter.dx, pAfter.dy);
    }

    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  void _paintArrowHead(
    Canvas canvas,
    Offset from,
    Offset tip,
    Color color,
    double arrowSize,
  ) {
    final delta = tip - from;
    if (delta.distance < 0.5) return;
    final angle = delta.direction;
    const spread = 0.45;
    final p1 = tip - Offset.fromDirection(angle - spread, arrowSize);
    final p2 = tip - Offset.fromDirection(angle + spread, arrowSize);

    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  void _paintEdgeLabel(
    Canvas canvas,
    Offset center,
    String text,
    bool isSelected, {
    double opacity = 1.0,
  }) {
    Color fade(Color c) =>
        opacity >= 0.99 ? c : c.withValues(alpha: (c.a * opacity).clamp(0.0, 1.0));

    final baseStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: fade(
        isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurface,
      ),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: themeExtension != null
            ? themeExtension!.applyTagTypography(baseStyle)
            : baseStyle,
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 160);

    final pillRect = Rect.fromCenter(
      center: center,
      width: tp.width + 16,
      height: tp.height + 8,
    );
    final rrect = RRect.fromRectAndRadius(pillRect, const Radius.circular(10));

    canvas.drawRRect(
      rrect,
      Paint()
        ..color = fade(
          isSelected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHigh,
        ),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = fade(
          isSelected ? colorScheme.primary : colorScheme.outlineVariant,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  void _paintSnapGuides(Canvas canvas) {
    if (snapGuides.isEmpty) return;
    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];

    Offset toScreen(Offset world) =>
        Offset(world.dx * scale + tx, world.dy * scale + ty);

    final paint = Paint()
      ..color = colorScheme.primary.withValues(alpha: 0.85)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const dashLen = 6.0;
    const gapLen = 4.0;

    for (final guide in snapGuides) {
      final a = toScreen(guide.start);
      final b = toScreen(guide.end);
      final delta = b - a;
      final totalLen = delta.distance;
      if (totalLen < 1.0) continue;
      final dir = delta / totalLen;

      var d = 0.0;
      while (d < totalLen) {
        final endD = math.min(d + dashLen, totalLen);
        canvas.drawLine(a + dir * d, a + dir * endD, paint);
        d += dashLen + gapLen;
      }
    }
  }

  void _paintDraftEdge(Canvas canvas) {
    if (draftStart == null || draftEnd == null) return;
    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];
    final s0 = Offset(draftStart!.dx * scale + tx, draftStart!.dy * scale + ty);
    final s1 = Offset(draftEnd!.dx * scale + tx, draftEnd!.dy * scale + ty);

    final paint = Paint()
      ..color = colorScheme.primary
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final dist = (s1 - s0).distance * 0.4;
    final c1 = draftSourcePort != null
        ? s0 + CanvasGeometry.controlOffset(draftSourcePort!, dist) * scale
        : Offset((s0.dx + s1.dx) / 2, s0.dy);
    final c2 = Offset((s0.dx + s1.dx) / 2, s1.dy);

    final path = Path()
      ..moveTo(s0.dx, s0.dy)
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, s1.dx, s1.dy);
    canvas.drawPath(path, paint);

    _paintArrowHead(canvas, c2, s1, colorScheme.primary, 9.5);
  }

  void _paintMarquee(Canvas canvas) {
    if (marqueeRectScreen == null) return;
    final fillPaint = Paint()
      ..color = colorScheme.primary.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = colorScheme.primary
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    canvas.drawRect(marqueeRectScreen!, fillPaint);
    canvas.drawRect(marqueeRectScreen!, strokePaint);
  }

  @override
  bool shouldRepaint(covariant CanvasBackgroundPainter oldDelegate) {
    return oldDelegate.matrix != matrix ||
        oldDelegate.edges != edges ||
        oldDelegate.frames != frames ||
        oldDelegate.frameMemberCounts != frameMemberCounts ||
        oldDelegate.selectedFrameId != selectedFrameId ||
        oldDelegate.dimmedEdgeIds != dimmedEdgeIds ||
        oldDelegate.dimmedFrameIds != dimmedFrameIds ||
        oldDelegate.routesByEdgeId != routesByEdgeId ||
        oldDelegate.selectedEdgeId != selectedEdgeId ||
        oldDelegate.hiddenEdgeId != hiddenEdgeId ||
        oldDelegate.draftStart != draftStart ||
        oldDelegate.draftEnd != draftEnd ||
        oldDelegate.draftSourcePort != draftSourcePort ||
        oldDelegate.marqueeRectScreen != marqueeRectScreen ||
        oldDelegate.snapGuides != snapGuides ||
        oldDelegate.themeExtension != themeExtension ||
        oldDelegate.colorScheme != colorScheme;
  }
}
