import 'edge.dart';
import 'node.dart';

/// Парсинг `#тегов` в заголовках и текстах нод + обход графа для режима фокуса ветки.
class TagAndFocusUtils {
  static final RegExp _markdownLinkRegex = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

  /// Матчит `#тег` с поддержкой кириллицы, латиницы, цифр, `_` и `-`,
  /// требуя, чтобы тег начинался с буквы (исключает `#1` и чистые числа).
  static final RegExp hashtagRegex = RegExp(
    r'(^|[\s(\[{«"„])#([a-zA-Zа-яА-ЯёЁ][a-zA-Zа-яА-ЯёЁ0-9_-]{0,39})',
    multiLine: true,
  );

  /// Извлекает нормализованные (lowercase, без `#`) теги из текста и заголовка ноды,
  /// игнорируя URL внутри `[слово](url#anchor)`.
  static Set<String> extractNodeTags(MindNode node) {
    final result = <String>{};
    _collectFromText(node.title, result);
    // В теле заметки вырезаем target-часть markdown-ссылок, чтобы `#anchor` в URL не стал тегом.
    final cleanedContent = node.content.replaceAllMapped(
      _markdownLinkRegex,
      (m) => m.group(1) ?? '',
    );
    _collectFromText(cleanedContent, result);
    return result;
  }

  static void _collectFromText(String text, Set<String> out) {
    if (!text.contains('#')) return;
    for (final m in hashtagRegex.allMatches(text)) {
      final raw = m.group(2);
      if (raw != null && raw.isNotEmpty) {
        out.add(raw.toLowerCase());
      }
    }
  }

  /// Собирает все уникальные `#теги` активных нод доски, отсортированные по частоте и алфавиту.
  static List<({String tag, int count})> collectBoardTags(List<MindNode> nodes) {
    final counts = <String, int>{};
    for (final n in nodes) {
      if (n.isDeleted) continue;
      for (final tag in extractNodeTags(n)) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final entries = [
      for (final e in counts.entries) (tag: e.key, count: e.value),
    ];
    entries.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.tag.compareTo(b.tag);
    });
    return entries;
  }

  /// Находит полную цепочку рассуждений вокруг [focusNodeId]:
  /// сама нода + все её предки вверх по входящим рёбрам + все потомки вниз по исходящим рёбрам.
  static ({Set<String> nodeIds, Set<String> edgeIds}) computeBranchFocus({
    required String focusNodeId,
    required List<MindNode> activeNodes,
    required List<MindEdge> activeEdges,
  }) {
    final validIds = {for (final n in activeNodes) n.id};
    if (!validIds.contains(focusNodeId)) {
      return (nodeIds: const {}, edgeIds: const {});
    }

    final incoming = <String, List<MindEdge>>{};
    final outgoing = <String, List<MindEdge>>{};
    for (final e in activeEdges) {
      if (!validIds.contains(e.sourceId) || !validIds.contains(e.targetId)) {
        continue;
      }
      outgoing.putIfAbsent(e.sourceId, () => []).add(e);
      incoming.putIfAbsent(e.targetId, () => []).add(e);
    }

    final ancestors = <String>{focusNodeId};
    final descendants = <String>{focusNodeId};
    final branchEdges = <String>{};

    // Обход вверх к корням (предки)
    final upQueue = <String>[focusNodeId];
    while (upQueue.isNotEmpty) {
      final cur = upQueue.removeLast();
      for (final edge in incoming[cur] ?? const <MindEdge>[]) {
        branchEdges.add(edge.id);
        if (ancestors.add(edge.sourceId)) {
          upQueue.add(edge.sourceId);
        }
      }
    }

    // Обход вниз к листьям (потомки)
    final downQueue = <String>[focusNodeId];
    while (downQueue.isNotEmpty) {
      final cur = downQueue.removeLast();
      for (final edge in outgoing[cur] ?? const <MindEdge>[]) {
        branchEdges.add(edge.id);
        if (descendants.add(edge.targetId)) {
          downQueue.add(edge.targetId);
        }
      }
    }

    return (
      nodeIds: {...ancestors, ...descendants},
      edgeIds: branchEdges,
    );
  }
}
