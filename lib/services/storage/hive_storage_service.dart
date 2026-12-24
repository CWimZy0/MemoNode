import 'package:hive_ce_flutter/hive_flutter.dart';
import '../../models/app_settings.dart';
import '../../models/board.dart';
import '../../models/sync_models.dart';

class HiveStorageService {
  static const String _boardsBoxName = 'mind_boards_box';
  static const String _metaBoxName = 'mind_meta_box';
  static const String _activeBoardKey = 'active_board_id';
  static const String _settingsKey = 'app_settings';
  static const String _serverRevKey = 'server_rev';
  static const String _bridgeConfigKey = 'bridge_config';
  static const String _pairedDevicesKey = 'paired_devices';
  static const String _appliedOpIdsKey = 'applied_op_ids';
  static const String _outboxKey = 'outbox_ops';
  static const String _conflictsKey = 'sync_conflicts';
  static const String _conflictArchiveKey = 'conflict_archive';
  static const String _schemaVersionKey = 'schema_version';

  static const int currentSchemaVersion = 2;
  static const int maxAppliedOpIds = 5000;

  late final Box<dynamic> _boardsBox;
  late final Box<dynamic> _metaBox;

  Future<void> init() async {
    await Hive.initFlutter('mind_nodes_db');
    _boardsBox = await Hive.openBox<dynamic>(_boardsBoxName);
    _metaBox = await Hive.openBox<dynamic>(_metaBoxName);
  }

  int loadSchemaVersion() =>
      (_metaBox.get(_schemaVersionKey) as num?)?.toInt() ?? 1;

  Future<void> saveSchemaVersion(int version) async {
    await _metaBox.put(_schemaVersionKey, version);
  }

  List<MindBoard> loadBoards({bool includeDeleted = false}) {
    final boards = <MindBoard>[];
    for (final key in _boardsBox.keys) {
      final raw = _boardsBox.get(key);
      if (raw is Map<dynamic, dynamic>) {
        final board = MindBoard.fromJson(raw);
        if (includeDeleted || !board.isDeleted) {
          boards.add(board);
        }
      }
    }
    boards.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return boards;
  }

  Future<void> saveBoard(MindBoard board) async {
    await _boardsBox.put(board.id, board.toJson(includeTombstones: true));
  }

  Future<void> saveAllBoards(List<MindBoard> boards) async {
    await _boardsBox.clear();
    for (final b in boards) {
      await _boardsBox.put(b.id, b.toJson(includeTombstones: true));
    }
  }

  Future<void> deleteBoard(String boardId) async {
    await _boardsBox.delete(boardId);
  }

  String? loadActiveBoardId() {
    return _metaBox.get(_activeBoardKey)?.toString();
  }

  Future<void> saveActiveBoardId(String boardId) async {
    await _metaBox.put(_activeBoardKey, boardId);
  }

  AppSettings loadSettings() {
    final raw = _metaBox.get(_settingsKey);
    if (raw is Map<dynamic, dynamic>) {
      return AppSettings.fromJson(raw);
    }
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _metaBox.put(_settingsKey, settings.toJson());
  }

  // --- Ревизии ---

  int loadServerRev() => (_metaBox.get(_serverRevKey) as num?)?.toInt() ?? 0;

  Future<void> saveServerRev(int rev) async {
    await _metaBox.put(_serverRevKey, rev);
  }

  // --- Конфиг моста и сопряжённые устройства ---

  BridgeConfig loadBridgeConfig() {
    final raw = _metaBox.get(_bridgeConfigKey);
    if (raw is Map<dynamic, dynamic>) {
      return BridgeConfig.fromJson(raw);
    }
    return const BridgeConfig();
  }

  Future<void> saveBridgeConfig(BridgeConfig config) async {
    await _metaBox.put(_bridgeConfigKey, config.toJson());
  }

  List<PairedDevice> loadPairedDevices() {
    final raw = _metaBox.get(_pairedDevicesKey);
    if (raw is List) {
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(PairedDevice.fromJson)
          .toList();
    }
    return const [];
  }

  Future<void> savePairedDevices(List<PairedDevice> devices) async {
    await _metaBox.put(
      _pairedDevicesKey,
      devices.map((d) => d.toJson()).toList(),
    );
  }

  // --- Идемпотентный журнал appliedOpIds (минимум 5000) ---

  List<String> loadAppliedOpIds() {
    final raw = _metaBox.get(_appliedOpIdsKey);
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return const [];
  }

  Future<void> recordAppliedOpId(String opId) async {
    final list = [...loadAppliedOpIds(), opId];
    if (list.length > maxAppliedOpIds) {
      list.removeRange(0, list.length - maxAppliedOpIds);
    }
    await _metaBox.put(_appliedOpIdsKey, list);
  }

  // --- Outbox (Android) ---

  List<OutboxOp> loadOutbox() {
    final raw = _metaBox.get(_outboxKey);
    if (raw is List) {
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(OutboxOp.fromJson)
          .toList();
    }
    return const [];
  }

  Future<void> saveOutbox(List<OutboxOp> ops) async {
    await _metaBox.put(_outboxKey, ops.map((o) => o.toJson()).toList());
  }

  // --- Конфликты и 30-дневный архив конфликтов ---

  List<SyncConflict> loadConflicts() {
    final raw = _metaBox.get(_conflictsKey);
    if (raw is List) {
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(SyncConflict.fromJson)
          .toList();
    }
    return const [];
  }

  Future<void> saveConflicts(List<SyncConflict> conflicts) async {
    await _metaBox.put(
      _conflictsKey,
      conflicts.map((c) => c.toJson()).toList(),
    );
  }

  Future<void> archiveConflictVersion(Map<String, dynamic> entry) async {
    final raw = _metaBox.get(_conflictArchiveKey);
    final list = raw is List
        ? raw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
            .toList()
        : <Map<String, dynamic>>[];

    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 30));
    list.removeWhere((item) {
      final ts = DateTime.tryParse(item['archivedAt']?.toString() ?? '');
      return ts != null && ts.isBefore(cutoff);
    });
    list.add({
      ...entry,
      'archivedAt': DateTime.now().toUtc().toIso8601String(),
    });
    await _metaBox.put(_conflictArchiveKey, list);
  }
}
