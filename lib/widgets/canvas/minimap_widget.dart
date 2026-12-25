import 'package:flutter/material.dart';
import '../../models/frame.dart';
import '../../models/node.dart';
import 'canvas_geometry.dart';

class MinimapWidget extends StatelessWidget {
  const MinimapWidget({
    super.key,
    required this.nodes,
    required this.selectedNodeIds,
    required this.matrix,
    required this.viewportSize,
    required this.onNavigate,
    this.frames = const [],
    this.selectedFrameId,
  });

  final List<MindNode> nodes;
  final Set<String> selectedNodeIds;
  final Matrix4 matrix;
  final Size viewportSize;
  final ValueChanged<Offset> onNavigate;
  final List<MindFrame> frames;
  final String? selectedFrameId;

  static const double _mapWidth = 180.0;
  static const double _mapHeight = 130.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onTapDown: (details) => _handleTap(details.localPosition),
        onPanUpdate: (details) => _handleTap(details.localPosition),
        child: SizedBox(
          width: _mapWidth,
          height: _mapHeight,
          child: CustomPaint(
            painter: _MinimapPainter(
              nodes: nodes,
              frames: frames,
              selectedNodeIds: selectedNodeIds,
              selectedFrameId: selectedFrameId,
              matrix: matrix,
              viewportSize: viewportSize,
              colorScheme: cs,
            ),
          ),
        ),
      ),
    );
  }

  void _handleTap(Offset localPos) {
    const worldSize = CanvasGeometry.virtualSize;
    final wx = (localPos.dx / _mapWidth) * worldSize;
    final wy = (localPos.dy / _mapHeight) * worldSize;
    onNavigate(Offset(wx, wy));
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter({
    required this.nodes,
    required this.frames,
    required this.selectedNodeIds,
    required this.selectedFrameId,
    required this.matrix,
    required this.viewportSize,
    required this.colorScheme,
  });

  final List<MindNode> nodes;
  final List<MindFrame> frames;
  final Set<String> selectedNodeIds;
  final String? selectedFrameId;
  final Matrix4 matrix;
  final Size viewportSize;
  final ColorScheme colorScheme;

  @override
  void paint(Canvas canvas, Size size) {
    const worldSize = CanvasGeometry.virtualSize;
    final sx = size.width / worldSize;
    final sy = size.height / worldSize;

    final collapsedFrameIds = <String>{};
    for (final frame in frames) {
      if (frame.isCollapsed) {
        collapsedFrameIds.add(frame.id);
        final isSelected = frame.id == selectedFrameId;
        final rect = Rect.fromLTWH(
          frame.x * sx,
          frame.y * sy,
          (MindFrame.collapsedCardWidth * sx).clamp(4.0, 16.0),
          (MindFrame.collapsedCardHeight * sy).clamp(3.0, 12.0),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2.0)),
          Paint()
            ..color = isSelected ? colorScheme.primary : colorScheme.secondary
            ..style = PaintingStyle.fill,
        );
      } else {
        final isSelected = frame.id == selectedFrameId;
        final rect = Rect.fromLTWH(
          frame.x * sx,
          frame.y * sy,
          (frame.width * sx).clamp(6.0, size.width),
          (frame.height * sy).clamp(5.0, size.height),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2.0)),
          Paint()
            ..color = (isSelected ? colorScheme.primary : colorScheme.outline)
                .withValues(alpha: 0.22)
            ..style = PaintingStyle.fill,
        );
      }
    }

    for (final node in nodes) {
      if (node.frameId != null && collapsedFrameIds.contains(node.frameId)) {
        continue;
      }
      final isSelected = selectedNodeIds.contains(node.id);
      final paint = Paint()
        ..color = isSelected ? colorScheme.primary : colorScheme.outline
        ..style = PaintingStyle.fill;
      final rect = Rect.fromLTWH(
        node.x * sx,
        node.y * sy,
        (node.width * sx).clamp(3.0, 14.0),
        (node.estimatedHeight * sy).clamp(2.5, 10.0),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
        paint,
      );
    }

    final scale = CanvasGeometry.matrixScale(matrix);
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];

    final viewLeft = (-tx / scale) * sx;
    final viewTop = (-ty / scale) * sy;
    final viewWidth = (viewportSize.width / scale) * sx;
    final viewHeight = (viewportSize.height / scale) * sy;

    final viewRect = Rect.fromLTWH(viewLeft, viewTop, viewWidth, viewHeight);
    canvas.drawRect(
      viewRect,
      Paint()
        ..color = colorScheme.primary.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRect(
      viewRect,
      Paint()
        ..color = colorScheme.primary
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) {
    return oldDelegate.nodes != nodes ||
        oldDelegate.frames != frames ||
        oldDelegate.selectedNodeIds != selectedNodeIds ||
        oldDelegate.selectedFrameId != selectedFrameId ||
        oldDelegate.matrix != matrix ||
        oldDelegate.viewportSize != viewportSize ||
        oldDelegate.colorScheme != colorScheme;
  }
}
