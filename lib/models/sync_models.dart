import 'package:flutter/foundation.dart';

@immutable
class PairedDevice {
  const PairedDevice({
    required this.deviceId,
    required this.name,
    required this.devicePubKey,
    required this.tokenHash,
    required this.createdAt,
    required this.lastSeenAt,
    this.lastSyncedRev = 0,
  });

  final String deviceId;
  final String name;
  final String devicePubKey;
  final String tokenHash;
  final DateTime createdAt;
  final DateTime lastSeenAt;
  final int lastSyncedRev;

  PairedDevice copyWith({
    String? name,
    String? devicePubKey,
    String? tokenHash,
    DateTime? lastSeenAt,
    int? lastSyncedRev,
  }) {
    return PairedDevice(
      deviceId: deviceId,
      name: name ?? this.name,
      devicePubKey: devicePubKey ?? this.devicePubKey,
      tokenHash: tokenHash ?? this.tokenHash,
      createdAt: createdAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      lastSyncedRev: lastSyncedRev ?? this.lastSyncedRev,
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'name': name,
        'devicePubKey': devicePubKey,
        'tokenHash': tokenHash,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'lastSeenAt': lastSeenAt.toUtc().toIso8601String(),
        'lastSyncedRev': lastSyncedRev,
      };

  factory PairedDevice.fromJson(Map<dynamic, dynamic> json) {
    final now = DateTime.now().toUtc();
    return PairedDevice(
      deviceId: json['deviceId']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Android',
      devicePubKey: json['devicePubKey']?.toString() ?? '',
      tokenHash: json['tokenHash']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toUtc() ?? now,
      lastSeenAt: DateTime.tryParse(json['lastSeenAt']?.toString() ?? '')?.toUtc() ?? now,
      lastSyncedRev: (json['lastSyncedRev'] as num?)?.toInt() ?? 0,
    );
  }
}

enum OutboxOpState {
  pending,
  acked,
  conflict;

  static OutboxOpState fromName(String? name) => OutboxOpState.values.firstWhere(
        (e) => e.name == name,
        orElse: () => OutboxOpState.pending,
      );
}

@immutable
class OutboxOp {
  const OutboxOp({
    required this.opId,
    required this.boardId,
    required this.entityType,
    required this.entityId,
    required this.opType,
    required this.baseRev,
    required this.payload,
    this.requiredAssetHashes = const [],
    required this.clientUpdatedAtUtc,
    this.state = OutboxOpState.pending,
  });

  final String opId;
  final String boardId;
  /// 'board' | 'node' | 'edge'
  final String entityType;
  final String entityId;
  /// 'upsert' | 'delete'
  final String opType;
  final int baseRev;
  final Map<String, dynamic> payload;
  final List<String> requiredAssetHashes;
  final DateTime clientUpdatedAtUtc;
  final OutboxOpState state;

  OutboxOp copyWith({OutboxOpState? state}) {
    return OutboxOp(
      opId: opId,
      boardId: boardId,
      entityType: entityType,
      entityId: entityId,
      opType: opType,
      baseRev: baseRev,
      payload: payload,
      requiredAssetHashes: requiredAssetHashes,
      clientUpdatedAtUtc: clientUpdatedAtUtc,
      state: state ?? this.state,
    );
  }

  Map<String, dynamic> toJson() => {
        'opId': opId,
        'boardId': boardId,
        'entityType': entityType,
        'entityId': entityId,
        'opType': opType,
        'baseRev': baseRev,
        'payload': payload,
        'requiredAssetHashes': requiredAssetHashes,
        'clientUpdatedAtUtc': clientUpdatedAtUtc.toUtc().toIso8601String(),
        'state': state.name,
      };

  factory OutboxOp.fromJson(Map<dynamic, dynamic> json) {
    final rawPayload = json['payload'];
    final payload = rawPayload is Map
        ? rawPayload.map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    final rawHashes = (json['requiredAssetHashes'] as List?) ?? const [];
    return OutboxOp(
      opId: json['opId']?.toString() ?? '',
      boardId: json['boardId']?.toString() ?? '',
      entityType: json['entityType']?.toString() ?? 'node',
      entityId: json['entityId']?.toString() ?? '',
      opType: json['opType']?.toString() ?? 'upsert',
      baseRev: (json['baseRev'] as num?)?.toInt() ?? 0,
      payload: payload,
      requiredAssetHashes: rawHashes.map((e) => e.toString()).toList(),
      clientUpdatedAtUtc:
          DateTime.tryParse(json['clientUpdatedAtUtc']?.toString() ?? '')
                  ?.toUtc() ??
              DateTime.now().toUtc(),
      state: OutboxOpState.fromName(json['state']?.toString()),
    );
  }
}

@immutable
class SyncConflict {
  const SyncConflict({
    required this.opId,
    required this.boardId,
    required this.entityType,
    required this.entityId,
    required this.clientPayload,
    required this.serverPayload,
    required this.serverRev,
    required this.clientUpdatedAtUtc,
    required this.reason,
  });

  final String opId;
  final String boardId;
  final String entityType;
  final String entityId;
  final Map<String, dynamic> clientPayload;
  final Map<String, dynamic> serverPayload;
  final int serverRev;
  final DateTime clientUpdatedAtUtc;
  /// 'edit_vs_edit' | 'delete_vs_edit' | 'edit_vs_delete'
  final String reason;

  Map<String, dynamic> toJson() => {
        'opId': opId,
        'boardId': boardId,
        'entityType': entityType,
        'entityId': entityId,
        'clientPayload': clientPayload,
        'serverPayload': serverPayload,
        'serverRev': serverRev,
        'clientUpdatedAtUtc': clientUpdatedAtUtc.toUtc().toIso8601String(),
        'reason': reason,
      };

  factory SyncConflict.fromJson(Map<dynamic, dynamic> json) {
    Map<String, dynamic> toStrMap(dynamic v) =>
        v is Map ? v.map((k, val) => MapEntry(k.toString(), val)) : {};
    return SyncConflict(
      opId: json['opId']?.toString() ?? '',
      boardId: json['boardId']?.toString() ?? '',
      entityType: json['entityType']?.toString() ?? 'node',
      entityId: json['entityId']?.toString() ?? '',
      clientPayload: toStrMap(json['clientPayload']),
      serverPayload: toStrMap(json['serverPayload']),
      serverRev: (json['serverRev'] as num?)?.toInt() ?? 0,
      clientUpdatedAtUtc:
          DateTime.tryParse(json['clientUpdatedAtUtc']?.toString() ?? '')
                  ?.toUtc() ??
              DateTime.now().toUtc(),
      reason: json['reason']?.toString() ?? 'edit_vs_edit',
    );
  }
}

@immutable
class BridgeConfig {
  const BridgeConfig({
    this.lanEnabled = false,
    this.lanPort = 47822,
    this.mcpPort = 47821,
    this.maxFileSizeMb = 100,
    this.autoSyncOnStart = false,
    this.pairedServerId,
    this.pairedServerName,
    this.pairedServerPubKey,
    this.pairedServerHost,
    this.pairedServerPort = 47822,
    this.lastSyncRev = 0,
    this.localDeviceId,
  });

  final bool lanEnabled;
  final int lanPort;
  final int mcpPort;
  final int maxFileSizeMb;
  final bool autoSyncOnStart;
  final String? pairedServerId;
  final String? pairedServerName;
  final String? pairedServerPubKey;
  final String? pairedServerHost;
  final int pairedServerPort;
  final int lastSyncRev;
  final String? localDeviceId;

  bool get isPairedWithPc =>
      pairedServerId != null &&
      pairedServerId!.isNotEmpty &&
      pairedServerPubKey != null &&
      pairedServerPubKey!.isNotEmpty;

  BridgeConfig copyWith({
    bool? lanEnabled,
    int? lanPort,
    int? mcpPort,
    int? maxFileSizeMb,
    bool? autoSyncOnStart,
    String? pairedServerId,
    String? pairedServerName,
    String? pairedServerPubKey,
    String? pairedServerHost,
    int? pairedServerPort,
    int? lastSyncRev,
    String? localDeviceId,
    bool clearPairedServer = false,
  }) {
    return BridgeConfig(
      lanEnabled: lanEnabled ?? this.lanEnabled,
      lanPort: lanPort ?? this.lanPort,
      mcpPort: mcpPort ?? this.mcpPort,
      maxFileSizeMb: maxFileSizeMb ?? this.maxFileSizeMb,
      autoSyncOnStart: autoSyncOnStart ?? this.autoSyncOnStart,
      pairedServerId:
          clearPairedServer ? null : (pairedServerId ?? this.pairedServerId),
      pairedServerName: clearPairedServer
          ? null
          : (pairedServerName ?? this.pairedServerName),
      pairedServerPubKey: clearPairedServer
          ? null
          : (pairedServerPubKey ?? this.pairedServerPubKey),
      pairedServerHost: clearPairedServer
          ? null
          : (pairedServerHost ?? this.pairedServerHost),
      pairedServerPort: pairedServerPort ?? this.pairedServerPort,
      lastSyncRev: clearPairedServer ? 0 : (lastSyncRev ?? this.lastSyncRev),
      localDeviceId: localDeviceId ?? this.localDeviceId,
    );
  }

  Map<String, dynamic> toJson() => {
        'lanEnabled': lanEnabled,
        'lanPort': lanPort,
        'mcpPort': mcpPort,
        'maxFileSizeMb': maxFileSizeMb,
        'autoSyncOnStart': autoSyncOnStart,
        'pairedServerId': pairedServerId,
        'pairedServerName': pairedServerName,
        'pairedServerPubKey': pairedServerPubKey,
        'pairedServerHost': pairedServerHost,
        'pairedServerPort': pairedServerPort,
        'lastSyncRev': lastSyncRev,
        'localDeviceId': localDeviceId,
      };

  factory BridgeConfig.fromJson(Map<dynamic, dynamic> json) {
    return BridgeConfig(
      lanEnabled: json['lanEnabled'] as bool? ?? false,
      lanPort: (json['lanPort'] as num?)?.toInt() ?? 47822,
      mcpPort: (json['mcpPort'] as num?)?.toInt() ?? 47821,
      maxFileSizeMb: (json['maxFileSizeMb'] as num?)?.toInt() ?? 100,
      autoSyncOnStart: json['autoSyncOnStart'] as bool? ?? false,
      pairedServerId: json['pairedServerId']?.toString(),
      pairedServerName: json['pairedServerName']?.toString(),
      pairedServerPubKey: json['pairedServerPubKey']?.toString(),
      pairedServerHost: json['pairedServerHost']?.toString(),
      pairedServerPort: (json['pairedServerPort'] as num?)?.toInt() ?? 47822,
      lastSyncRev: (json['lastSyncRev'] as num?)?.toInt() ?? 0,
      localDeviceId: json['localDeviceId']?.toString(),
    );
  }
}

@immutable
class BackupSnapshotMeta {
  const BackupSnapshotMeta({
    required this.fileName,
    required this.createdAt,
    required this.reason,
    required this.sizeBytes,
    required this.boardCount,
  });

  final String fileName;
  final DateTime createdAt;
  final String reason;
  final int sizeBytes;
  final int boardCount;
}
