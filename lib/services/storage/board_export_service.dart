import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import '../../models/board.dart';
import '../../models/edge.dart';
import '../../models/node.dart';
import 'path_security.dart';

/// Экспорт доски в структурированный Markdown (.md) и растровый снимок PNG (.png).
class BoardExportService {
  static String _safeBaseName(String rawTitle) {
    final safe = rawTitle
        .trim()
        .replaceAll(RegExp(r'[^\wа-яА-ЯёЁ\- ]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return safe.isEmpty ? 'board' : safe;
  }

  /// Преобразует граф доски в структурированный Markdown с учётом фреймов и связей.
  static String buildMarkdown(MindBoard board) {
    final buf = StringBuffer();
    buf.writeln('# ${board.title}');
    buf.writeln();

    final nodes = board.activeNodes;
    final edges = board.activeEdges;
    final frames = board.activeFrames;

    if (nodes.isEmpty) {
      buf.writeln('_Доска пока пуста._');
      return buf.toString();
    }

    final nodesById = {for (final n in nodes) n.id: n};
    final outgoing = <String, List<MindEdge>>{};
    final inDegree = <String, int>{for (final n in nodes) n.id: 0};

    for (final e in edges) {
      if (!nodesById.containsKey(e.sourceId) ||
          !nodesById.containsKey(e.targetId)) {
        continue;
      }
      outgoing.putIfAbsent(e.sourceId, () => []).add(e);
      inDegree[e.targetId] = (inDegree[e.targetId] ?? 0) + 1;
    }

    final visited = <String>{};

    void writeNodeTree(MindNode node, int depth, {String? edgePrefix}) {
      final indent = '  ' * depth;
      final prefix = edgePrefix != null && edgePrefix.isNotEmpty
          ? '*($edgePrefix)* '
          : '';
      final kindBadge = switch (node.kind) {
        NodeKind.image => '[Картинка] ',
        NodeKind.portal => '[Портал] ',
        NodeKind.text => '[${node.status.label}] ',
      };
      final title = node.title.trim().isEmpty ? 'Без названия' : node.title.trim();

      if (visited.contains(node.id)) {
        buf.writeln('$indent- $prefix↗ **$title** _(уже описано выше)_');
        return;
      }
      visited.add(node.id);

      buf.writeln('$indent- $prefix$kindBadge**$title**');
      if (node.content.trim().isNotEmpty) {
        for (final line in node.content.trim().split('\n')) {
          buf.writeln('$indent  $line');
        }
      }

      final children = outgoing[node.id] ?? const <MindEdge>[];
      for (final edge in children) {
        final target = nodesById[edge.targetId];
        if (target == null) continue;
        final label = edge.label.trim().isNotEmpty
            ? edge.label.trim()
            : (edge.meaning != EdgeMeaning.custom
                ? edge.meaning.defaultLabel
                : '');
        writeNodeTree(target, depth + 1, edgePrefix: label);
      }
    }

    // 1. Сначала группируем по фреймам
    for (final frame in frames) {
      final members = nodes.where((n) => n.frameId == frame.id).toList();
      if (members.isEmpty) continue;
      buf.writeln('## Фрейм: ${frame.title}');
      buf.writeln();
      final frameRoots = members
          .where((n) => (inDegree[n.id] ?? 0) == 0)
          .toList();
      for (final root in frameRoots) {
        if (!visited.contains(root.id)) {
          writeNodeTree(root, 0);
        }
      }
      for (final m in members) {
        if (!visited.contains(m.id)) {
          writeNodeTree(m, 0);
        }
      }
      buf.writeln();
    }

    // 2. Затем свободные ноды (не во фреймах)
    final loose = nodes.where((n) => !visited.contains(n.id)).toList();
    if (loose.isNotEmpty) {
      if (frames.isNotEmpty) {
        buf.writeln('## Основной холст');
        buf.writeln();
      }
      final roots = loose.where((n) => (inDegree[n.id] ?? 0) == 0).toList();
      for (final root in roots) {
        if (!visited.contains(root.id)) {
          writeNodeTree(root, 0);
        }
      }
      for (final n in loose) {
        if (!visited.contains(n.id)) {
          writeNodeTree(n, 0);
        }
      }
    }

    return buf.toString();
  }

  /// Сохраняет Markdown-версию доски в файл `.md`.
  static Future<bool> exportMarkdown(MindBoard board) async {
    final md = buildMarkdown(board);
    final bytes = Uint8List.fromList(utf8.encode(md));
    final fileName = '${_safeBaseName(board.title)}.md';

    final outputUri = await FilePicker.saveFile(
      dialogTitle: 'Экспорт доски в Markdown (.md)',
      fileName: fileName,
      bytes: bytes,
    );
    if (outputUri == null) return false;

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final file = File.fromUri(outputUri);
      await PathSecurity.atomicWriteBytes(file, bytes);
    }
    return true;
  }

  /// Сохраняет PNG-снимок виджета под [boundaryKey] в файл `.png`.
  static Future<bool> exportCanvasPng({
    required RenderRepaintBoundary boundary,
    required String boardTitle,
    double pixelRatio = 2.0,
  }) async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return false;

    final bytes = byteData.buffer.asUint8List();
    final fileName = '${_safeBaseName(boardTitle)}.png';

    final outputUri = await FilePicker.saveFile(
      dialogTitle: 'Экспорт холста в PNG',
      fileName: fileName,
      bytes: bytes,
    );
    if (outputUri == null) return false;

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final file = File.fromUri(outputUri);
      await PathSecurity.atomicWriteBytes(file, bytes);
    }
    return true;
  }
}
