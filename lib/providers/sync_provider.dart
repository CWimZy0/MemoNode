import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../models/frame.dart';
import '../models/node.dart';
import '../models/sync_models.dart';
import '../services/bridge/bridge_service.dart';
import '../services/sync/lan_sync_client.dart';
import '../services/sync/pairing_manager.dart';
import 'graph_provider.dart';
import 'storage_provider.dart';

@immutable
class SyncUiState {
  const SyncUiState({
    required this.config,
    this.pairedDevices = const [],
    this.pendingOutboxCount = 0,
    this.conflicts = const [],
    this.pcOnline = false,
    this.isSyncing = false,
    this.syncStage = '',
    this.syncProgress = 0.0,
    this.mcpRunning = false,
    this.mcpPort,
    this.mcpBridgePath,
    this.lanRunning = false,
    this.lanPort,
    this.serverId,
    this.serverPubKey,
    this.localIps = const [],
    this.activeQrJson,
    this.activeSixDigitCode,
    this.lastError,
  });

  final BridgeConfig config;
  final List<PairedDevice> pairedDevices;
  final int pendingOutboxCount;
  final List<SyncConflict> conflicts;
  final bool pcOnline;
  final bool isSyncing;
  final String syncStage;
  final double syncProgress;
  final bool mcpRunning;
  final int? mcpPort;
  final String? mcpBridgePath;
  final bool lanRunning;
  final int? lanPort;
  final String? serverId;
  final String? serverPubKey;
  final List<String> localIps;
  final Map<String, dynamic>? activeQrJson;
  final String? activeSixDigitCode;
  final String? lastError;

  SyncUiState copyWith({
    BridgeConfig? config,
    List<PairedDevice>? pairedDevices,
    int? pendingOutboxCount,
    List<SyncConflict>? conflicts,
    bool? pcOnline,
    bool? isSyncing,
    String? syncStage,
    double? syncProgress,
    bool? mcpRunning,
    int? mcpPort,
    String? mcpBridgePath,
    bool? lanRunning,
    int? lanPort,
    String? serverId,
    String? serverPubKey,
    List<String>? localIps,
    Map<String, dynamic>? activeQrJson,
    String? activeSixDigitCode,
    bool clearPairingUi = false,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncUiState(
      config: config ?? this.config,
      pairedDevices: pairedDevices ?? this.pairedDevices,
      pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
      conflicts: conflicts ?? this.conflicts,
      pcOnline: pcOnline ?? this.pcOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      syncStage: syncStage ?? this.syncStage,
      syncProgress: syncProgress ?? this.syncProgress,
      mcpRunning: mcpRunning ?? this.mcpRunning,
      mcpPort: mcpPort ?? this.mcpPort,
      mcpBridgePath: mcpBridgePath ?? this.mcpBridgePath,
      lanRunning: lanRunning ?? this.lanRunning,
      lanPort: lanPort ?? this.lanPort,
      serverId: serverId ?? this.serverId,
      serverPubKey: serverPubKey ?? this.serverPubKey,
      localIps: localIps ?? this.localIps,
      activeQrJson: clearPairingUi ? null : (activeQrJson ?? this.activeQrJson),
      activeSixDigitCode: clearPairingUi
          ? null
          : (activeSixDigitCode ?? this.activeSixDigitCode),
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class SyncNotifier extends Notifier<SyncUiState> {
  static const _uuid = Uuid();
  BridgeService? _bridge;
  LanSyncClient? _client;
  bool _cancelRequested = false;

  BridgeService? get bridgeService => _bridge;

  @override
  SyncUiState build() {
    final storage = ref.read(hiveStorageProvider);
    var cfg = storage.loadBridgeConfig();
    if (cfg.localDeviceId == null || cfg.localDeviceId!.isEmpty) {
      cfg = cfg.copyWith(localDeviceId: _uuid.v4());
      unawaited(storage.saveBridgeConfig(cfg));
    }

    final graphNotifier = ref.read(graphProvider.notifier);
    final assetStorage = ref.read(assetStorageProvider);
    final backupService = ref.read(backupServiceProvider);
    final keyStore = ref.read(secureKeyStoreProvider);

    if (Platform.isWindows) {
      _bridge = BridgeService(
        graphNotifier: graphNotifier,
        storage: storage,
        assetStorage: assetStorage,
        backupService: backupService,
        keyStore: keyStore,
      );
      graphNotifier.onBroadcastEvent = _bridge!.broadcastEvent;
      unawaited(_startWindowsServices(cfg));
    } else if (Platform.isAndroid) {
      _client = LanSyncClient(
        storage: storage,
        assetStorage: assetStorage,
        backupService: backupService,
        keyStore: keyStore,
      );
      graphNotifier.onEnqueueOutboxOp = (op) async {
        final cur = storage.loadOutbox();
        final next = [...cur, op];
        await storage.saveOutbox(next);
        state = state.copyWith(
          pendingOutboxCount:
              next.where((o) => o.state == OutboxOpState.pending).length,
        );
      };
      unawaited(checkPcPresence(allowAutoSync: cfg.autoSyncOnStart));
    }

    ref.onDispose(() {
      unawaited(_bridge?.stopLanServer());
      unawaited(_bridge?.stopMcpServer());
    });

    return SyncUiState(
      config: cfg,
      pairedDevices: storage.loadPairedDevices(),
      pendingOutboxCount: storage
          .loadOutbox()
          .where((o) => o.state == OutboxOpState.pending)
          .length,
      conflicts: storage.loadConflicts(),
    );
  }

  Future<void> _startWindowsServices(BridgeConfig cfg) async {
    final bridge = _bridge;
    if (bridge == null) return;
    await bridge.startMcpServer(preferredPort: cfg.mcpPort);
    if (cfg.lanEnabled) {
      await bridge.startLanServer(preferredPort: cfg.lanPort);
    }
    final ips = await PairingManager.detectLocalIpv4Addresses();
    state = state.copyWith(
      mcpRunning: true,
      mcpPort: bridge.mcpPort,
      mcpBridgePath: bridge.mcpBridgeFilePath,
      lanRunning: bridge.isLanRunning,
      lanPort: bridge.lanPort,
      serverId: bridge.serverId,
      serverPubKey: bridge.serverPubKeyB64,
      localIps: ips,
      pairedDevices: ref.read(hiveStorageProvider).loadPairedDevices(),
    );
  }

  Future<void> setLanEnabled(bool enabled) async {
    final bridge = _bridge;
    if (bridge == null) return;
    final nextCfg = state.config.copyWith(lanEnabled: enabled);
    await ref.read(hiveStorageProvider).saveBridgeConfig(nextCfg);

    if (enabled) {
      await bridge.startLanServer(preferredPort: nextCfg.lanPort);
    } else {
      await bridge.stopLanServer();
    }
    final ips = await PairingManager.detectLocalIpv4Addresses();
    state = state.copyWith(
      config: nextCfg,
      lanRunning: bridge.isLanRunning,
      lanPort: bridge.lanPort,
      localIps: ips,
      clearPairingUi: !enabled,
    );
  }

  Future<void> setAutoSyncOnStart(bool value) async {
    final nextCfg = state.config.copyWith(autoSyncOnStart: value);
    await ref.read(hiveStorageProvider).saveBridgeConfig(nextCfg);
    state = state.copyWith(config: nextCfg);
  }

  Future<void> startPairingWindow() async {
    final bridge = _bridge;
    if (bridge == null) return;
    if (!bridge.isLanRunning) {
      await setLanEnabled(true);
    }
    final session = bridge.pairingManager.startPairing();
    final ips = await PairingManager.detectLocalIpv4Addresses();
    final qr = {
      'v': 1,
      'serverId': bridge.serverId,
      'name': bridge.serverName,
      'pub': bridge.serverPubKeyB64,
      'ips': ips,
      'port': bridge.lanPort ?? state.config.lanPort,
      'pair': session.pairToken,
    };
    state = state.copyWith(
      localIps: ips,
      activeQrJson: qr,
      activeSixDigitCode: session.sixDigitCode,
      clearError: true,
    );
  }

  void refreshPairedDevices() {
    state = state.copyWith(
      pairedDevices: ref.read(hiveStorageProvider).loadPairedDevices(),
    );
  }

  Future<void> revokeDevice(String deviceId) async {
    await _bridge?.revokeDevice(deviceId);
    refreshPairedDevices();
  }

  // --- Android: обнаружение ПК, спаривание и синхронизация ---

  Future<void> checkPcPresence({bool allowAutoSync = false}) async {
    final client = _client;
    final cfg = state.config;
    if (client == null || !cfg.isPairedWithPc) return;

    var host = cfg.pairedServerHost;
    var port = cfg.pairedServerPort;
    var online = false;

    if (host != null && host.isNotEmpty) {
      final health = await client.checkHealth(host, port);
      if (health != null && health['serverId'] == cfg.pairedServerId) {
        online = true;
      }
    }

    // Если ПК не ответил по сохранённому IP — однократный UDP-поиск в подсети (DHCP)
    if (!online && cfg.pairedServerId != null) {
      final found = await LanDiscoveryService.discoverServers(
        timeout: const Duration(milliseconds: 1800),
        filterServerIdPrefix: cfg.pairedServerId!.substring(0, 8),
      );
      for (final srv in found) {
        final health = await client.checkHealth(srv.host, srv.port);
        if (health != null && health['serverId'] == cfg.pairedServerId) {
          host = srv.host;
          port = srv.port;
          online = true;
          final updatedCfg = cfg.copyWith(
            pairedServerHost: host,
            pairedServerPort: port,
          );
          await ref.read(hiveStorageProvider).saveBridgeConfig(updatedCfg);
          state = state.copyWith(config: updatedCfg);
          break;
        }
      }
    }

    state = state.copyWith(pcOnline: online);
    if (online && allowAutoSync && !state.isSyncing) {
      unawaited(syncNow());
    }
  }

  Future<void> pairWithQr(Map<String, dynamic> qr) async {
    final client = _client;
    if (client == null) return;
    final res = await client.pairWithQrJson(
      qr: qr,
      deviceId: state.config.localDeviceId!,
      deviceName: 'Android',
    );
    final nextCfg = state.config.copyWith(
      pairedServerId: res.serverId,
      pairedServerName: res.serverName,
      pairedServerPubKey: res.serverPub,
      pairedServerHost: res.host,
      pairedServerPort: res.port,
      lastSyncRev: 0,
    );
    await ref.read(hiveStorageProvider).saveBridgeConfig(nextCfg);
    state = state.copyWith(config: nextCfg, pcOnline: true, clearError: true);
  }

  Future<String> pairWithSixDigitCode({
    required String host,
    required int port,
    required String serverPubB64,
    required String code,
  }) async {
    final client = _client;
    if (client == null) throw StateError('Only supported on Android');
    final res = await client.pairWithSixDigitCode(
      host: host,
      port: port,
      serverPubB64: serverPubB64,
      code: code,
      deviceId: state.config.localDeviceId!,
      deviceName: 'Android',
    );
    final nextCfg = state.config.copyWith(
      pairedServerId: res.serverId,
      pairedServerName: res.serverName,
      pairedServerPubKey: res.serverPub,
      pairedServerHost: host,
      pairedServerPort: port,
      lastSyncRev: 0,
    );
    await ref.read(hiveStorageProvider).saveBridgeConfig(nextCfg);
    state = state.copyWith(config: nextCfg, pcOnline: true, clearError: true);
    return res.sas;
  }

  void cancelSync() {
    _cancelRequested = true;
  }

  Future<void> syncNow() async {
    final client = _client;
    final cfg = state.config;
    if (client == null || !cfg.isPairedWithPc || state.isSyncing) return;

    _cancelRequested = false;
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Подключение к ПК...',
      syncProgress: 0.05,
      clearError: true,
    );

    try {
      final session = await client.openSession(
        host: cfg.pairedServerHost!,
        port: cfg.pairedServerPort,
        deviceId: cfg.localDeviceId!,
        expectedServerPubB64: cfg.pairedServerPubKey!,
      );
      final graphNotifier = ref.read(graphProvider.notifier);
      final res = await client.runFullSync(
        session: session,
        lastSyncRev: cfg.lastSyncRev,
        currentBoards: graphNotifier.currentState.boards,
        onApplyPull: (pulled, rev, protected) => graphNotifier.applySyncPull(
          pulledBoards: pulled,
          newServerRev: rev,
          protectedEntityIds: protected,
        ),
        onProgress: (stage, progress) {
          state = state.copyWith(syncStage: stage, syncProgress: progress);
        },
        isCancelled: () => _cancelRequested,
      );

      final storage = ref.read(hiveStorageProvider);
      if (!res.cancelled) {
        final nextCfg = cfg.copyWith(lastSyncRev: res.newServerRev);
        await storage.saveBridgeConfig(nextCfg);
        state = state.copyWith(config: nextCfg);
      }

      state = state.copyWith(
        isSyncing: false,
        pcOnline: true,
        pendingOutboxCount: storage
            .loadOutbox()
            .where((o) => o.state == OutboxOpState.pending)
            .length,
        conflicts: storage.loadConflicts(),
      );
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: e.toString(),
      );
    }
  }

  /// «Полная пересинхронизация»: делает снимок, сбрасывает ТОЛЬКО lastSyncRev=0,
  /// не очищает outbox или кэш.
  Future<void> fullResync() async {
    final graphNotifier = ref.read(graphProvider.notifier);
    await ref.read(backupServiceProvider).createSnapshot(
          boards: graphNotifier.currentState.boards,
          serverRev: state.config.lastSyncRev,
          reason: 'before_full_resync',
        );
    final nextCfg = state.config.copyWith(lastSyncRev: 0);
    await ref.read(hiveStorageProvider).saveBridgeConfig(nextCfg);
    state = state.copyWith(config: nextCfg);
    await syncNow();
  }

  /// Разрешение конфликта: 'keep_both' | 'keep_phone' | 'keep_pc'.
  Future<void> resolveConflict(SyncConflict conflict, String strategy) async {
    final storage = ref.read(hiveStorageProvider);
    final graphNotifier = ref.read(graphProvider.notifier);

    if (strategy == 'keep_both') {
      // Сохраняем серверную версию + добавляем клиентскую как отдельную сущность [Конфликтная копия]
      if (conflict.entityType == 'node') {
        final serverNode = MindNode.fromJson(conflict.serverPayload);
        final clientNode = MindNode.fromJson(conflict.clientPayload);
        graphNotifier.updateNode(serverNode, boardId: conflict.boardId);
        graphNotifier.addNode(
          boardId: conflict.boardId,
          title: '[Конфликтная копия] ${clientNode.title}',
          content: clientNode.content,
          status: clientNode.status,
          frameId: clientNode.frameId,
          x: serverNode.x + 320,
          y: serverNode.y + 40,
          attachments: clientNode.attachments,
        );
      } else if (conflict.entityType == 'frame') {
        final serverFrame = MindFrame.fromJson(conflict.serverPayload);
        final clientFrame = MindFrame.fromJson(conflict.clientPayload);
        graphNotifier.updateFrame(serverFrame, boardId: conflict.boardId);
        graphNotifier.addFrame(
          boardId: conflict.boardId,
          title: '[Конфликтная копия] ${clientFrame.title}',
          accent: clientFrame.accent,
          x: serverFrame.x + 60,
          y: serverFrame.y + 60,
          width: clientFrame.width,
          height: clientFrame.height,
        );
      }
    } else if (strategy == 'keep_pc') {
      await storage.archiveConflictVersion({
        'conflict': conflict.toJson(),
        'resolution': 'keep_pc',
      });
      if (conflict.entityType == 'node') {
        final serverNode = MindNode.fromJson(conflict.serverPayload);
        graphNotifier.updateNode(serverNode, boardId: conflict.boardId);
      } else if (conflict.entityType == 'frame') {
        final serverFrame = MindFrame.fromJson(conflict.serverPayload);
        graphNotifier.updateFrame(serverFrame, boardId: conflict.boardId);
      }
    } else if (strategy == 'keep_phone') {
      // Отправляем принудительную перезапись на ПК (ПК сам сделает бэкап старой версии)
      final client = _client;
      final cfg = state.config;
      if (client != null && cfg.isPairedWithPc) {
        final session = await client.openSession(
          host: cfg.pairedServerHost!,
          port: cfg.pairedServerPort,
          deviceId: cfg.localDeviceId!,
          expectedServerPubB64: cfg.pairedServerPubKey!,
        );
        await client.encryptedRpc(
          session: session,
          method: 'POST',
          path: '/sync/push',
          body: {
            'forceOverwrite': true,
            'ops': [
              OutboxOp(
                opId: _uuid.v4(),
                boardId: conflict.boardId,
                entityType: conflict.entityType,
                entityId: conflict.entityId,
                opType: 'upsert',
                baseRev: conflict.serverRev,
                payload: conflict.clientPayload,
                clientUpdatedAtUtc: DateTime.now().toUtc(),
              ).toJson(),
            ],
          },
        );
      }
    }

    final remainingConflicts =
        storage.loadConflicts().where((c) => c.opId != conflict.opId).toList();
    await storage.saveConflicts(remainingConflicts);
    final remainingOutbox =
        storage.loadOutbox().where((o) => o.opId != conflict.opId).toList();
    await storage.saveOutbox(remainingOutbox);

    state = state.copyWith(
      conflicts: remainingConflicts,
      pendingOutboxCount: remainingOutbox
          .where((o) => o.state == OutboxOpState.pending)
          .length,
    );
  }
}

final syncProvider = NotifierProvider<SyncNotifier, SyncUiState>(
  SyncNotifier.new,
);
