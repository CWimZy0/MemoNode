import 'package:uuid/uuid.dart';
import '../models/edge.dart';
import '../models/frame.dart';
import '../models/node.dart';

class DemoGraphGenerator {
  static const _uuid = Uuid();

  static ({
    List<MindNode> nodes,
    List<MindEdge> edges,
    List<MindFrame> frames,
  }) generate() {
    final now = DateTime.now().toUtc();
    final nodes = <MindNode>[];
    final edges = <MindEdge>[];
    final frames = <MindFrame>[];

    const centerX = 12500.0;
    const centerY = 12500.0;

    final rootId = _uuid.v4();
    nodes.add(
      MindNode(
        id: rootId,
        title: 'Архитектура личной базы знаний',
        content:
            '- [x] Определить формат хранения #архитектура\n- [ ] Спроектировать быстрый поиск #ux\n- [ ] Связать ключевые идеи в граф #фокус',
        x: centerX,
        y: centerY,
        status: NodeStatus.summary,
        createdAt: now,
        updatedAt: now,
      ),
    );

    const branchTitles = [
      'Локальное хранение данных',
      'Визуализация бесконечного холста',
      'Продуктивность и горячие клавиши',
      'Синхронизация и экспорт',
      'Мобильный опыт на Android',
      'Анализ и поиск по смыслу',
    ];

    const branchTags = [
      '#хранение',
      '#холст',
      '#ux',
      '#sync',
      '#android',
      '#фокус',
    ];

    const subIdeas = [
      ('Использовать лёгкий JSON в Hive', 'Без кодогенерации и лишних зависимостей #архитектура.', NodeStatus.argument, EdgeMeaning.support, 'обоснование'),
      ('Добавить автосохранение с дебаунсом', 'Чтобы не терять мысли при закрытии окна #хранение.', NodeStatus.thought, EdgeMeaning.consequence, 'следовательно'),
      ('Как избежать тормозов на 500+ нодах?', 'Нужен честный Viewport Culling и RepaintBoundary #холст.', NodeStatus.question, EdgeMeaning.custom, 'вопрос'),
      ('Рисовать сетку и связи в одном CustomPainter', 'Строго по размеру экрана, без огромного холста #холст.', NodeStatus.argument, EdgeMeaning.example, 'пример'),
      ('Разделять жесты мыши и перетаскивания', 'Отключать panEnabled при захвате ноды или порта #ux.', NodeStatus.thought, EdgeMeaning.consequence, 'следовательно'),
      ('Адаптивное редактирование текста', 'Inline на десктопе и ModalBottomSheet на телефоне #android.', NodeStatus.summary, EdgeMeaning.support, 'итог'),
      ('Поддержка чекбоксов внутри заметок', '- [x] Быстрые задачи\n- [ ] Долгие проекты #ux', NodeStatus.thought, EdgeMeaning.example, 'пример'),
      ('Что делать при потере фокуса Tab?', 'Перехватывать Tab только вне текстовых полей #ux.', NodeStatus.question, EdgeMeaning.contradiction, 'но'),
      ('Плавный перелёт камеры к найденной ноде', 'Через AnimationController и TransformationController #фокус.', NodeStatus.argument, EdgeMeaning.support, 'решение'),
      ('Экспорт всей доски в один .mnode-архив', 'Удобно для бэкапа и переноса между ПК и телефоном #sync.', NodeStatus.summary, EdgeMeaning.consequence, 'следовательно'),
    ];

    const frameAccents = [
      FrameAccent.primary,
      FrameAccent.secondary,
      FrameAccent.tertiary,
    ];

    for (var b = 0; b < branchTitles.length; b++) {
      final branchId = _uuid.v4();
      final angleFactor = b - (branchTitles.length - 1) / 2.0;
      final bx = centerX + (b.isEven ? 420.0 : -420.0) * (1 + (b ~/ 2) * 0.65);
      final by = centerY + angleFactor * 360.0;

      // Оборачиваем первые 3 ветки в наглядные фреймы
      String? branchFrameId;
      double minFx = bx;
      double minFy = by;
      double maxFx = bx + 264.0;
      double maxFy = by + 180.0;
      if (b < 3) {
        branchFrameId = _uuid.v4();
      }

      nodes.add(
        MindNode(
          id: branchId,
          title: branchTitles[b],
          content: 'Ключевое направление проработки ${branchTags[b]}.',
          x: bx,
          y: by,
          status: b.isEven ? NodeStatus.thought : NodeStatus.argument,
          frameId: branchFrameId,
          createdAt: now,
          updatedAt: now,
        ),
      );

      edges.add(
        MindEdge(
          id: _uuid.v4(),
          sourceId: rootId,
          sourcePort: b.isEven ? PortSide.right : PortSide.left,
          targetId: branchId,
          targetPort: b.isEven ? PortSide.left : PortSide.right,
          label: b.isEven ? 'ветка' : 'детализация',
          meaning: EdgeMeaning.support,
        ),
      );

      String prevId = branchId;
      for (var s = 0; s < 10; s++) {
        final item = subIdeas[(b + s) % subIdeas.length];
        final nodeId = _uuid.v4();
        final dir = b.isEven ? 1.0 : -1.0;
        final nx = bx + dir * (340.0 * ((s % 3) + 1));
        final ny = by + (s - 4.5) * 210.0;

        if (branchFrameId != null && s < 3) {
          if (nx < minFx) minFx = nx;
          if (ny < minFy) minFy = ny;
          if (nx + 264.0 > maxFx) maxFx = nx + 264.0;
          if (ny + 190.0 > maxFy) maxFy = ny + 190.0;
        }

        nodes.add(
          MindNode(
            id: nodeId,
            title: '${item.$1} (${b + 1}.${s + 1})',
            content: item.$2,
            x: nx,
            y: ny,
            status: item.$3,
            isCollapsed: s % 4 == 3,
            frameId: (branchFrameId != null && s < 3) ? branchFrameId : null,
            createdAt: now,
            updatedAt: now,
          ),
        );

        edges.add(
          MindEdge(
            id: _uuid.v4(),
            sourceId: s % 3 == 0 ? branchId : prevId,
            sourcePort: dir > 0 ? PortSide.right : PortSide.left,
            targetId: nodeId,
            targetPort: dir > 0 ? PortSide.left : PortSide.right,
            label: item.$5,
            meaning: item.$4,
          ),
        );
        prevId = nodeId;
      }

      if (branchFrameId != null) {
        frames.add(
          MindFrame(
            id: branchFrameId,
            title: 'Блок: ${branchTitles[b]}',
            x: minFx - 28.0,
            y: minFy - MindFrame.headerHeight - 18.0,
            width: (maxFx - minFx) + 56.0,
            height: (maxFy - minFy) + MindFrame.headerHeight + 44.0,
            accent: frameAccents[b % frameAccents.length],
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }

    return (nodes: nodes, edges: edges, frames: frames);
  }
}
