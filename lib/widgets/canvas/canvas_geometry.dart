import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Matrix4;
import '../../models/edge.dart';
import '../../models/frame.dart';
import '../../models/node.dart';

class EdgeRoute {
  const EdgeRoute.bezier({
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.arrowFrom,
    required this.arrowTip,
  })  : isBezier = true,
        points = const [];

  const EdgeRoute.polyline({
    required this.points,
    required this.arrowFrom,
    required this.arrowTip,
  })  : isBezier = false,
        p0 = Offset.zero,
        p1 = Offset.zero,
        p2 = Offset.zero,
        p3 = Offset.zero;

  final bool isBezier;
  final Offset p0;
  final Offset p1;
  final Offset p2;
  final Offset p3;
  final List<Offset> points;
  final Offset arrowFrom;
  final Offset arrowTip;

  Rect worldBounds() {
    if (isBezier) {
      return Rect.fromLTRB(
        math.min(math.min(p0.dx, p3.dx), math.min(p1.dx, p2.dx)),
        math.min(math.min(p0.dy, p3.dy), math.min(p1.dy, p2.dy)),
        math.max(math.max(p0.dx, p3.dx), math.max(p1.dx, p2.dx)),
        math.max(math.max(p0.dy, p3.dy), math.max(p1.dy, p2.dy)),
      );
    }
    if (points.isEmpty) return Rect.zero;
    var minX = points.first.dx;
    var minY = points.first.dy;
    var maxX = points.first.dx;
    var maxY = points.first.dy;
    for (final pt in points) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  Offset midpoint() {
    if (isBezier) {
      return CanvasGeometry.evalBezier(p0, p1, p2, p3, 0.5);
    }
    if (points.length < 2) {
      return points.isEmpty ? Offset.zero : points.first;
    }
    var totalLen = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      totalLen += (points[i + 1] - points[i]).distance;
    }
    final half = totalLen / 2.0;
    var acc = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      final seg = (points[i + 1] - points[i]).distance;
      if (acc + seg >= half && seg > 0.001) {
        final t = (half - acc) / seg;
        return Offset.lerp(points[i], points[i + 1], t)!;
      }
      acc += seg;
    }
    return points[points.length ~/ 2];
  }

  double distanceTo(Offset point) {
    if (isBezier) {
      return CanvasGeometry.distanceToBezier(point, p0, p1, p2, p3);
    }
    if (points.length < 2) return double.infinity;
    var minDist = double.infinity;
    for (var i = 0; i < points.length - 1; i++) {
      final d = _distanceToSegment(point, points[i], points[i + 1]);
      if (d < minDist) minDist = d;
    }
    return minDist;
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }
}

class CanvasGeometry {
  static const double virtualSize = 25000.0;
  static const double portPadding = 14.0;
  static const double portVisualRadius = 7.0;

  /// Честный 2D-масштаб из 4x4 матрицы камеры (без учёта Z-оси storage[10] == 1.0).
  static double matrixScale(Matrix4 m) {
    final s = m.storage[0];
    return (s.isFinite && s > 0.05) ? s : 1.0;
  }

  /// Виртуальный узел для свёрнутого в супер-ноду фрейма,
  /// чтобы A*-роутер и порты стрелок стыковались с ней точь-в-точь как с карточкой.
  static String superNodeProxyId(String frameId) => '__frame_super__:$frameId';

  static MindNode buildCollapsedFrameProxyNode(MindFrame frame) {
    return MindNode(
      id: superNodeProxyId(frame.id),
      title: frame.title,
      content: '',
      x: frame.x,
      y: frame.y,
      width: MindFrame.collapsedCardWidth,
      isCollapsed: true,
      createdAt: frame.createdAt,
      updatedAt: frame.updatedAt,
    );
  }

  /// Визуальный прямоугольник свёрнутой супер-ноды (внутри Padding(14)).
  static Rect collapsedFrameCardRect(MindFrame frame, {double? actualHeight}) {
    final cardHeight = actualHeight != null
        ? (actualHeight - portPadding * 2).clamp(40.0, 4000.0)
        : MindFrame.collapsedCardHeight;
    return Rect.fromLTWH(
      frame.x + portPadding,
      frame.y + portPadding,
      MindFrame.collapsedCardWidth,
      cardHeight,
    );
  }

  /// Внешний прямоугольник виджета супер-ноды (включая поля портов).
  static Rect collapsedFrameOuterRect(MindFrame frame, {double? actualHeight}) {
    final totalHeight =
        actualHeight ?? (MindFrame.collapsedCardHeight + portPadding * 2);
    return Rect.fromLTWH(
      frame.x,
      frame.y,
      MindFrame.collapsedCardWidth + portPadding * 2,
      totalHeight,
    );
  }

  /// Визуальный прямоугольник карточки (внутри Padding(14) в NodeCard).
  static Rect cardRect(MindNode node, {double? actualHeight}) {
    final cardHeight = actualHeight != null
        ? (actualHeight - portPadding * 2).clamp(40.0, 4000.0)
        : node.estimatedHeight;
    return Rect.fromLTWH(
      node.x + portPadding,
      node.y + portPadding,
      node.width,
      cardHeight,
    );
  }

  /// Внешний прямоугольник виджета NodeCard (включая область портов).
  static Rect outerRect(MindNode node, {double? actualHeight}) {
    final totalHeight = actualHeight ?? (node.estimatedHeight + portPadding * 2);
    return Rect.fromLTWH(
      node.x,
      node.y,
      node.width + portPadding * 2,
      totalHeight,
    );
  }

  /// Точный мировой центр визуального кружка порта.
  static Offset portPosition(
    MindNode node,
    PortSide side, {
    double? actualHeight,
  }) {
    final rect = cardRect(node, actualHeight: actualHeight);
    return switch (side) {
      PortSide.top => Offset(rect.center.dx, rect.top),
      PortSide.right => Offset(rect.right, rect.center.dy),
      PortSide.bottom => Offset(rect.center.dx, rect.bottom),
      PortSide.left => Offset(rect.left, rect.center.dy),
    };
  }

  static Offset portNormal(PortSide side) {
    return switch (side) {
      PortSide.top => const Offset(0, -1),
      PortSide.right => const Offset(1, 0),
      PortSide.bottom => const Offset(0, 1),
      PortSide.left => const Offset(-1, 0),
    };
  }

  static Offset controlOffset(PortSide side, double distance) {
    final d = distance.clamp(44.0, 160.0);
    return portNormal(side) * d;
  }

  /// Главный роутер связей:
  /// - если порты направлены друг на друга и путь чист -> плавная S-кривая Безье;
  /// - иначе -> ортогональный скруглённый путь с обходом всех карточек.
  static EdgeRoute computeEdgeRoute(
    MindNode source,
    MindNode target,
    MindEdge edge, {
    required Map<String, MindNode> nodesById,
    required Map<String, double> nodeHeights,
  }) {
    final srcHeight = nodeHeights[source.id];
    final tgtHeight = nodeHeights[target.id];

    final srcCenter = portPosition(source, edge.sourcePort, actualHeight: srcHeight);
    final tgtCenter = portPosition(target, edge.targetPort, actualHeight: tgtHeight);
    final srcNormal = portNormal(edge.sourcePort);
    final tgtNormal = portNormal(edge.targetPort);

    final startEdge = srcCenter + srcNormal * portVisualRadius;
    final endEdge = tgtCenter + tgtNormal * portVisualRadius;
    final arrowFrom = endEdge + tgtNormal * 16.0;

    // 1. Проверяем, можно ли провести чистую прямую S-кривую Безье.
    final isDirectForward = switch ((edge.sourcePort, edge.targetPort)) {
      (PortSide.right, PortSide.left) => tgtCenter.dx - srcCenter.dx >= 52.0,
      (PortSide.left, PortSide.right) => srcCenter.dx - tgtCenter.dx >= 52.0,
      (PortSide.bottom, PortSide.top) => tgtCenter.dy - srcCenter.dy >= 52.0,
      (PortSide.top, PortSide.bottom) => srcCenter.dy - tgtCenter.dy >= 52.0,
      _ => false,
    };

    final obstacles = _collectRelevantObstacles(
      source: source,
      target: target,
      nodesById: nodesById,
      nodeHeights: nodeHeights,
    );

    if (isDirectForward) {
      final dist = (endEdge - startEdge).distance * 0.42;
      final c1 = startEdge + controlOffset(edge.sourcePort, dist);
      final c2 = endEdge + controlOffset(edge.targetPort, dist);

      if (!_bezierHitsAnyObstacle(
        startEdge,
        c1,
        c2,
        endEdge,
        obstacles,
        sourceId: source.id,
        targetId: target.id,
      )) {
        return EdgeRoute.bezier(
          p0: startEdge,
          p1: c1,
          p2: c2,
          p3: endEdge,
          arrowFrom: c2,
          arrowTip: endEdge,
        );
      }
    }

    // 2. Иначе строим аккуратный ортогональный путь с обходом всех карточек.
    const stubLen = 28.0;
    final startStub = srcCenter + srcNormal * stubLen;
    final endStub = tgtCenter + tgtNormal * stubLen;

    final routed = _routeOrthogonalAStar(
      startEdge: startEdge,
      startStub: startStub,
      endStub: endStub,
      endEdge: endEdge,
      sourcePort: edge.sourcePort,
      targetPort: edge.targetPort,
      obstacles: obstacles,
    );

    final effectiveArrowFrom =
        routed.length >= 2 ? routed[routed.length - 2] : arrowFrom;

    return EdgeRoute.polyline(
      points: routed,
      arrowFrom: effectiveArrowFrom,
      arrowTip: endEdge,
    );
  }

  static List<({String id, Rect rect})> _collectRelevantObstacles({
    required MindNode source,
    required MindNode target,
    required Map<String, MindNode> nodesById,
    required Map<String, double> nodeHeights,
  }) {
    final srcRect = cardRect(source, actualHeight: nodeHeights[source.id]);
    final tgtRect = cardRect(target, actualHeight: nodeHeights[target.id]);
    final searchBounds = srcRect.expandToInclude(tgtRect).inflate(180.0);

    final result = <({String id, Rect rect})>[];
    for (final n in nodesById.values) {
      final r = cardRect(n, actualHeight: nodeHeights[n.id]);
      if (n.id == source.id || n.id == target.id || searchBounds.overlaps(r)) {
        result.add((id: n.id, rect: r.inflate(16.0)));
      }
    }
    return result;
  }

  static bool _bezierHitsAnyObstacle(
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
    List<({String id, Rect rect})> obstacles, {
    required String sourceId,
    required String targetId,
  }) {
    const samples = 24;
    for (var i = 1; i < samples; i++) {
      final t = i / samples;
      final pt = evalBezier(p0, p1, p2, p3, t);
      for (final obs in obstacles) {
        if (obs.id == sourceId && t < 0.08) continue;
        if (obs.id == targetId && t > 0.92) continue;
        if (obs.rect.contains(pt)) return true;
      }
    }
    return false;
  }

  static List<Offset> _routeOrthogonalAStar({
    required Offset startEdge,
    required Offset startStub,
    required Offset endStub,
    required Offset endEdge,
    required PortSide sourcePort,
    required PortSide targetPort,
    required List<({String id, Rect rect})> obstacles,
  }) {
    const gridMargin = 10.0;

    var minX = math.min(startStub.dx, endStub.dx);
    var maxX = math.max(startStub.dx, endStub.dx);
    var minY = math.min(startStub.dy, endStub.dy);
    var maxY = math.max(startStub.dy, endStub.dy);

    final rawXs = <double>[
      startStub.dx,
      endStub.dx,
      (startStub.dx + endStub.dx) / 2.0,
    ];
    final rawYs = <double>[
      startStub.dy,
      endStub.dy,
      (startStub.dy + endStub.dy) / 2.0,
    ];

    for (final obs in obstacles) {
      final r = obs.rect;
      rawXs.add(r.left - gridMargin);
      rawXs.add(r.right + gridMargin);
      rawYs.add(r.top - gridMargin);
      rawYs.add(r.bottom + gridMargin);
      if (r.left < minX) minX = r.left;
      if (r.right > maxX) maxX = r.right;
      if (r.top < minY) minY = r.top;
      if (r.bottom > maxY) maxY = r.bottom;
    }

    rawXs.add(minX - 42.0);
    rawXs.add(maxX + 42.0);
    rawYs.add(minY - 42.0);
    rawYs.add(maxY + 42.0);

    final xs = _dedupeSorted(rawXs);
    final ys = _dedupeSorted(rawYs);

    final startIx = _nearestIndex(xs, startStub.dx);
    final startIy = _nearestIndex(ys, startStub.dy);
    final endIx = _nearestIndex(xs, endStub.dx);
    final endIy = _nearestIndex(ys, endStub.dy);

    final w = xs.length;
    final h = ys.length;
    final totalStates = w * h * 4;
    // dir: 0=right, 1=left, 2=down, 3=up
    final gScore = List<double>.filled(totalStates, double.infinity);
    final cameFrom = List<int>.filled(totalStates, -1);
    final closed = List<bool>.filled(totalStates, false);

    int stateId(int ix, int iy, int dir) => ((iy * w) + ix) * 4 + dir;

    int initialDir = switch (sourcePort) {
      PortSide.right => 0,
      PortSide.left => 1,
      PortSide.bottom => 2,
      PortSide.top => 3,
    };

    int targetEntryDir = switch (targetPort) {
      PortSide.left => 0,
      PortSide.right => 1,
      PortSide.top => 2,
      PortSide.bottom => 3,
    };

    final open = <({int state, double f})>[];

    void pushOpen(int state, double f) {
      open.add((state: state, f: f));
      var i = open.length - 1;
      while (i > 0) {
        final parent = (i - 1) >> 1;
        if (open[parent].f <= open[i].f) break;
        final tmp = open[parent];
        open[parent] = open[i];
        open[i] = tmp;
        i = parent;
      }
    }

    ({int state, double f}) popOpen() {
      final top = open.first;
      final last = open.removeLast();
      if (open.isNotEmpty) {
        open[0] = last;
        var i = 0;
        final n = open.length;
        while (true) {
          final left = (i << 1) + 1;
          final right = left + 1;
          var smallest = i;
          if (left < n && open[left].f < open[smallest].f) smallest = left;
          if (right < n && open[right].f < open[smallest].f) smallest = right;
          if (smallest == i) break;
          final tmp = open[i];
          open[i] = open[smallest];
          open[smallest] = tmp;
          i = smallest;
        }
      }
      return top;
    }

    double heuristic(int ix, int iy) {
      return (xs[ix] - xs[endIx]).abs() + (ys[iy] - ys[endIy]).abs();
    }

    final startState = stateId(startIx, startIy, initialDir);
    gScore[startState] = 0.0;
    pushOpen(startState, heuristic(startIx, startIy));

    const dxs = [1, -1, 0, 0];
    const dys = [0, 0, 1, -1];
    const turnPenalty = 38.0;

    int? goalState;

    while (open.isNotEmpty) {
      final current = popOpen();
      final s = current.state;
      if (closed[s]) continue;
      closed[s] = true;

      final dir = s % 4;
      final cell = s ~/ 4;
      final ix = cell % w;
      final iy = cell ~/ w;

      if (ix == endIx && iy == endIy) {
        goalState = s;
        break;
      }

      final curPt = Offset(xs[ix], ys[iy]);

      for (var nd = 0; nd < 4; nd++) {
        // Запрещаем разворот на 180 градусов на месте
        if ((dir == 0 && nd == 1) ||
            (dir == 1 && nd == 0) ||
            (dir == 2 && nd == 3) ||
            (dir == 3 && nd == 2)) {
          continue;
        }

        final nx = ix + dxs[nd];
        final ny = iy + dys[nd];
        if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;

        final nextPt = Offset(xs[nx], ys[ny]);
        final isEndpointSegment =
            (ix == startIx && iy == startIy) || (nx == endIx && ny == endIy);

        if (_segmentHitsObstacles(
          curPt,
          nextPt,
          obstacles,
          allowTouchEnds: isEndpointSegment,
        )) {
          continue;
        }

        final ns = stateId(nx, ny, nd);
        if (closed[ns]) continue;

        final stepDist = (nextPt.dx - curPt.dx).abs() + (nextPt.dy - curPt.dy).abs();
        var cost = stepDist + (nd == dir ? 0.0 : turnPenalty);

        // Предпочитаем подходить к endStub с правильной стороны порта
        if (nx == endIx && ny == endIy && nd != targetEntryDir) {
          cost += turnPenalty * 0.7;
        }

        final tentativeG = gScore[s] + cost;
        if (tentativeG < gScore[ns]) {
          gScore[ns] = tentativeG;
          cameFrom[ns] = s;
          pushOpen(ns, tentativeG + heuristic(nx, ny));
        }
      }
    }

    if (goalState == null) {
      // Фоллбэк: простой L/Z-маршрут через внешнюю границу
      final midY = minY - 42.0;
      return _simplifyPolyline([
        startEdge,
        startStub,
        Offset(startStub.dx, midY),
        Offset(endStub.dx, midY),
        endStub,
        endEdge,
      ]);
    }

    final rawPath = <Offset>[];
    var cur = goalState;
    while (cur != -1) {
      final cell = cur ~/ 4;
      final ix = cell % w;
      final iy = cell ~/ w;
      rawPath.add(Offset(xs[ix], ys[iy]));
      cur = cameFrom[cur];
    }
    final reversed = rawPath.reversed.toList();

    final full = <Offset>[
      startEdge,
      startStub,
      ...reversed,
      endStub,
      endEdge,
    ];
    return _simplifyPolyline(full);
  }

  static bool _segmentHitsObstacles(
    Offset a,
    Offset b,
    List<({String id, Rect rect})> obstacles, {
    required bool allowTouchEnds,
  }) {
    final segRect = Rect.fromPoints(a, b);
    for (final obs in obstacles) {
      final r = obs.rect;
      if (!segRect.overlaps(r)) continue;
      // Горизонтальный отрезок
      if ((a.dy - b.dy).abs() < 0.01) {
        if (a.dy > r.top + 0.5 && a.dy < r.bottom - 0.5) {
          final minX = math.min(a.dx, b.dx);
          final maxX = math.max(a.dx, b.dx);
          if (maxX > r.left + 0.5 && minX < r.right - 0.5) {
            if (!allowTouchEnds ||
                (!r.contains(a) && !r.contains(b))) {
              return true;
            }
          }
        }
      } else {
        // Вертикальный отрезок
        if (a.dx > r.left + 0.5 && a.dx < r.right - 0.5) {
          final minY = math.min(a.dy, b.dy);
          final maxY = math.max(a.dy, b.dy);
          if (maxY > r.top + 0.5 && minY < r.bottom - 0.5) {
            if (!allowTouchEnds ||
                (!r.contains(a) && !r.contains(b))) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }

  static List<double> _dedupeSorted(List<double> values) {
    final sorted = [...values]..sort();
    final result = <double>[];
    for (final v in sorted) {
      if (result.isEmpty || (v - result.last).abs() > 1.0) {
        result.add(v);
      }
    }
    return result;
  }

  static int _nearestIndex(List<double> sorted, double value) {
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < sorted.length; i++) {
      final d = (sorted[i] - value).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  static List<Offset> _simplifyPolyline(List<Offset> pts) {
    if (pts.length <= 2) return pts;
    final deduped = <Offset>[pts.first];
    for (var i = 1; i < pts.length; i++) {
      if ((pts[i] - deduped.last).distance > 0.5) {
        deduped.add(pts[i]);
      }
    }
    if (deduped.length <= 2) return deduped;

    final result = <Offset>[deduped.first];
    for (var i = 1; i < deduped.length - 1; i++) {
      final prev = result.last;
      final curr = deduped[i];
      final next = deduped[i + 1];
      final collinearX =
          (prev.dx - curr.dx).abs() < 0.5 && (curr.dx - next.dx).abs() < 0.5;
      final collinearY =
          (prev.dy - curr.dy).abs() < 0.5 && (curr.dy - next.dy).abs() < 0.5;
      if (!collinearX && !collinearY) {
        result.add(curr);
      }
    }
    result.add(deduped.last);
    return result;
  }

  static Offset evalBezier(
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
    double t,
  ) {
    final u = 1.0 - t;
    final tt = t * t;
    final uu = u * u;
    final uuu = uu * u;
    final ttt = tt * t;
    return p0 * uuu +
        p1 * (3.0 * uu * t) +
        p2 * (3.0 * u * tt) +
        p3 * ttt;
  }

  static double distanceToBezier(
    Offset point,
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
  ) {
    var minDist = double.infinity;
    const steps = 20;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final pt = evalBezier(p0, p1, p2, p3, t);
      final d = (point - pt).distance;
      if (d < minDist) minDist = d;
    }
    return minDist;
  }
}
