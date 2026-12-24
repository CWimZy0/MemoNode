import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../../models/board.dart';
import '../../models/sync_models.dart';
import 'path_security.dart';

class BackupService {
  static const int maxSnapshots = 10;
  late Directory _backupsDir;
  bool _initialized = false;

  Directory get backupsDir => _backupsDir;

  Future<void> init({Directory? overrideDir}) async {
    if (overrideDir != null) {
      _backupsDir = overrideDir;
    } else {
      final support = await getApplicationSupportDirectory();
      _backupsDir = Directory(
        '${support.path}${Platform.pathSeparator}backups',
      );
    }
    if (!await _backupsDir.exists()) {
      await _backupsDir.create(recursive: true);
    }
    _initialized = true;
  }

  /// Создаёт атомарный JSON-снимок всех досок (без дублирования бинарников `assets/`)
  /// и поддерживает не более [maxSnapshots] последних снимков.
  Future<BackupSnapshotMeta> createSnapshot({
    required List<MindBoard> boards,
    required int serverRev,
    required String reason,
  }) async {
    if (!_initialized) {
      throw StateError('BackupService is not initialized.');
    }
    final now = DateTime.now().toUtc();
    final safeReason =
        reason.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_').toLowerCase();
    final stamp = now.toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    final fileName = 'snapshot_${stamp}_$safeReason.json';

    final payload = {
      'version': 1,
      'createdAt': now.toIso8601String(),
      'reason': reason,
      'serverRev': serverRev,
      'boards': boards.map((b) => b.toJson(includeTombstones: true)).toList(),
    };
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(payload));
    final file = PathSecurity.resolveSafeChild(_backupsDir, fileName);
    await PathSecurity.atomicWriteBytes(file, bytes);

    await _pruneOldSnapshots();

    return BackupSnapshotMeta(
      fileName: fileName,
      createdAt: now,
      reason: reason,
      sizeBytes: bytes.length,
      boardCount: boards.length,
    );
  }

  Future<List<BackupSnapshotMeta>> listSnapshots() async {
    if (!_initialized || !await _backupsDir.exists()) return const [];
    final items = <BackupSnapshotMeta>[];
    await for (final entity in _backupsDir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith('snapshot_') || !name.endsWith('.json')) continue;
      try {
        final stat = await entity.stat();
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map<String, dynamic>) continue;
        final createdAt =
            DateTime.tryParse(decoded['createdAt']?.toString() ?? '')?.toUtc() ??
                stat.modified.toUtc();
        final reason = decoded['reason']?.toString() ?? 'manual';
        final boards = (decoded['boards'] as List?) ?? const [];
        items.add(
          BackupSnapshotMeta(
            fileName: name,
            createdAt: createdAt,
            reason: reason,
            sizeBytes: stat.size,
            boardCount: boards.length,
          ),
        );
      } catch (_) {}
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<({List<MindBoard> boards, int serverRev})> loadSnapshot(
    String fileName,
  ) async {
    final file = PathSecurity.resolveSafeChild(_backupsDir, fileName);
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Повреждённый файл бэкапа.');
    }
    final rawBoards = (decoded['boards'] as List?) ?? const [];
    final boards = rawBoards
        .whereType<Map<dynamic, dynamic>>()
        .map(MindBoard.fromJson)
        .toList();
    final serverRev = (decoded['serverRev'] as num?)?.toInt() ?? 0;
    return (boards: boards, serverRev: serverRev);
  }

  Future<void> _pruneOldSnapshots() async {
    final all = await listSnapshots();
    if (all.length <= maxSnapshots) return;
    for (final old in all.skip(maxSnapshots)) {
      try {
        final f = PathSecurity.resolveSafeChild(_backupsDir, old.fileName);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
