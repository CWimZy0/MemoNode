import 'package:uuid/uuid.dart';
import '../models/edge.dart';
import '../models/node.dart';

class DemoGraphGenerator {
  static const _uuid = Uuid();

  static ({List<MindNode> nodes, List<MindEdge> edges}) generate() {
    final now = DateTime.now();
    final nodes = <MindNode>[];
    final edges = <MindEdge>[];

    const centerX = 12500.0;
    const centerY = 12500.0;

    final rootId = _uuid.v4();
    nodes.add(
      MindNode(
        id: rootId,
        title: 'Архитектура личной базы знаний',
        content:
            '- [x] Определить формат хранения\n- [ ] Спроектировать быстрый поиск\n- [ ] Связать ключевые идеи в граф',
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

    const subIdeas = [
      ('Использовать лёгкий JSON в Hive', 'Без кодогенерации и лишних зависимостей.', NodeStatus.argument, EdgeMeaning.support, 'обоснование'),
      ('Добавить автосохранение с дебаунсом', 'Чтобы не терять мысли при закрытии окна.', NodeStatus.thought, EdgeMeaning.consequence, 'следовательно'),
      ('Как избежать тормозов на 500+ нодах?', 'Нужен честный Viewport Culling и RepaintBoundary.', NodeStatus.question, EdgeMeaning.custom, 'вопрос'),
      ('Рисовать сетку и связи в одном CustomPainter', 'Строго по размеру экрана, без огромного холста.', NodeStatus.argument, EdgeMeaning.example, 'пример'),
      ('Разделять жесты мыши и перетаскивания', 'Отключать panEnabled при захвате ноды или порта.', NodeStatus.thought, EdgeMeaning.consequence, 'следовательно'),
      ('Адаптивное редактирование текста', 'Inline на десктопе и ModalBottomSheet на телефоне.', NodeStatus.summary, EdgeMeaning.support, 'итог'),
      ('Поддержка чекбоксов внутри заметок', '- [x] Быстрые задачи\n- [ ] Долгие проекты', NodeStatus.thought, EdgeMeaning.example, 'пример'),
      ('Что делать при потере фокуса Tab?', 'Перехватывать Tab только вне текстовых полей.', NodeStatus.question, EdgeMeaning.contradiction, 'но'),
      ('Плавный перелёт камеры к найденной ноде', 'Через AnimationController и TransformationController.', NodeStatus.argument, EdgeMeaning.support, 'решение'),
      ('Экспорт всей доски в один JSON-файл', 'Удобно для бэкапа и переноса между ПК и телефоном.', NodeStatus.summary, EdgeMeaning.consequence, 'следовательно'),
    ];

    for (var b = 0; b < branchTitles.length; b++) {
      final branchId = _uuid.v4();
      final angleFactor = b - (branchTitles.length - 1) / 2.0;
      final bx = centerX + (b.isEven ? 420.0 : -420.0) * (1 + (b ~/ 2) * 0.65);
      final by = centerY + angleFactor * 360.0;

      nodes.add(
        MindNode(
          id: branchId,
          title: branchTitles[b],
          content: 'Ключевое направление проработки #${b + 1}.',
          x: bx,
          y: by,
          status: b.isEven ? NodeStatus.thought : NodeStatus.argument,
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

        nodes.add(
          MindNode(
            id: nodeId,
            title: '${item.$1} (${b + 1}.${s + 1})',
            content: item.$2,
            x: nx,
            y: ny,
            status: item.$3,
            isCollapsed: s % 4 == 3,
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
    }

    return (nodes: nodes, edges: edges);
  }
}
