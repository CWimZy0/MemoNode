import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import '../../models/board.dart';
import '../../models/sync_models.dart';
import '../storage/asset_storage_service.dart';
import '../storage/backup_service.dart';
import '../storage/hive_storage_service.dart';
import 'lan_crypto.dart';
import 'secure_key_store.dart';

class ClientLanSession {
  ClientLanSession({
    required this.host,
    required this.port,
    required this.deviceId,
    required this.sessionId,
    required this.deviceToken,
    required this.keys,
  });

  final String host;
  final int port;
  final String deviceId;
  final String sessionId;
  final String deviceToken;
  final SessionKeys keys;
  int clientSeq = 0;
  final ReplayWindow serverReplayWindow = ReplayWindow();
}

class SyncRunResult {
  const SyncRunResult({
    required this.ackedCount,
    required this.conflicts,
    required this.pulledBoardsCount,
    required this.newServerRev,
    this.cancelled = false,
  });

  final int ackedCount;
  final List<SyncConflict> conflicts;
  final int pulledBoardsCount;
  final int newServerRev;
  final bool cancelled;
}

class LanSyncClient {
  LanSyncClient({
    required this.storage,
    required this.assetStorage,
    required this.backupService,
    required this.keyStore,
  });

  final HiveStorageService storage;
  final AssetStorageService assetStorage;
  final BackupService backupService;
  final SecureKeyStore keyStore;

  static const int chunkSizeBytes = 1024 * 1024; // 1 MB

  Future<Map<String, dynamic>?> checkHealth(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .getUrl(Uri.http('$host:$port', '/health'))
          .timeout(timeout);
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != HttpStatus.ok) return null;
      final body = await utf8.decoder.bind(resp).join().timeout(timeout);
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Режим A — спаривание по QR-коду (перебор IP, pinning pub, зашифрованный /pair/claim).
  Future<({String host, int port, String serverId, String serverName, String serverPub})>
      pairWithQrJson({
    required Map<String, dynamic> qr,
    required String deviceId,
    required String deviceName,
  }) async {
    final ips = ((qr['ips'] as List?) ?? const []).map((e) => e.toString()).toList();
    final port = (qr['port'] as num?)?.toInt() ?? 47822;
    final serverPubB64 = qr['pub']?.toString() ?? '';
    final pairToken = qr['pair']?.toString() ?? '';
    if (ips.isEmpty || serverPubB64.isEmpty || pairToken.isEmpty) {
      throw const FormatException('Некорректный QR-код спаривания.');
    }

    final clientKp = await keyStore.getOrCreateClientKeyPair();
    final clientPubB64 = await LanCrypto.extractPublicKeyBase64(clientKp);
    final serverPub = LanCrypto.publicKeyFromBase64(serverPubB64);

    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: clientKp,
      remotePublicKey: serverPub,
      serverNonce: utf8.encode('memonode-pair-v1'),
    );

    final innerBytes = utf8.encode(
      jsonEncode({
        'pair': pairToken,
        'deviceId': deviceId,
        'deviceName': deviceName,
      }),
    );
    final env = await LanCrypto.encryptEnvelope(
      key: keys.clientToServer,
      plaintext: innerBytes,
      deviceId: 'pairing',
      sessionId: 'pair',
      seq: 1,
    );

    Object? lastErr;
    for (final ip in ips) {
      try {
        final respMap = await _postJson(
          ip,
          port,
          '/pair/claim',
          {'clientPub': clientPubB64, 'envelope': env},
          timeout: const Duration(seconds: 30),
        );
        final respEnv = respMap['envelope'] as Map<String, dynamic>;
        final clear = await LanCrypto.decryptEnvelope(
          key: keys.serverToClient,
          envelope: respEnv,
          expectedDeviceId: 'pairing',
          expectedSessionId: 'pair',
        );
        final decoded = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
        final deviceToken = decoded['deviceToken']?.toString() ?? '';
        if (deviceToken.isEmpty) {
          throw const LanCryptoException('Сервер не вернул токен устройства.');
        }
        await keyStore.savePairedDeviceToken(deviceToken);
        return (
          host: ip,
          port: port,
          serverId: decoded['serverId']?.toString() ?? '',
          serverName: decoded['serverName']?.toString() ?? 'ПК',
          serverPub: serverPubB64,
        );
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? const SocketException('Не удалось подключиться ни к одному IP ПК.');
  }

  /// Режим B — спаривание по 6-значному коду + SAS.
  Future<({String serverId, String serverName, String serverPub, String sas})>
      pairWithSixDigitCode({
    required String host,
    required int port,
    required String serverPubB64,
    required String code,
    required String deviceId,
    required String deviceName,
  }) async {
    final clientKp = await keyStore.getOrCreateClientKeyPair();
    final clientPubB64 = await LanCrypto.extractPublicKeyBase64(clientKp);
    final serverPub = LanCrypto.publicKeyFromBase64(serverPubB64);

    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: clientKp,
      remotePublicKey: serverPub,
      serverNonce: utf8.encode('memonode-code-pair-v1'),
    );

    final expectedSas = await LanCrypto.computeSasCode(
      localKeyPair: clientKp,
      remotePublicKey: serverPub,
      pubServerB64: serverPubB64,
      pubClientB64: clientPubB64,
      pairingCode: code,
    );

    final innerBytes = utf8.encode(
      jsonEncode({
        'code': code,
        'deviceId': deviceId,
        'deviceName': deviceName,
      }),
    );
    final env = await LanCrypto.encryptEnvelope(
      key: keys.clientToServer,
      plaintext: innerBytes,
      deviceId: 'pairing-code',
      sessionId: 'code',
      seq: 1,
    );

    final respMap = await _postJson(
      host,
      port,
      '/pair/code-claim',
      {'clientPub': clientPubB64, 'envelope': env},
      timeout: const Duration(seconds: 45),
    );
    final respEnv = respMap['envelope'] as Map<String, dynamic>;
    final clear = await LanCrypto.decryptEnvelope(
      key: keys.serverToClient,
      envelope: respEnv,
      expectedDeviceId: 'pairing-code',
      expectedSessionId: 'code',
    );
    final decoded = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    final deviceToken = decoded['deviceToken']?.toString() ?? '';
    await keyStore.savePairedDeviceToken(deviceToken);
    return (
      serverId: decoded['serverId']?.toString() ?? '',
      serverName: decoded['serverName']?.toString() ?? 'ПК',
      serverPub: serverPubB64,
      sas: expectedSas,
    );
  }

  /// Открывает зашифрованную сессию с сервером (pinning `expectedServerPubB64`).
  Future<ClientLanSession> openSession({
    required String host,
    required int port,
    required String deviceId,
    required String expectedServerPubB64,
  }) async {
    final token = await keyStore.getPairedDeviceToken();
    if (token == null || token.isEmpty) {
      throw const LanCryptoException('Токен устройства отсутствует.');
    }

    final hs = await _postJson(host, port, '/auth/handshake', {
      'deviceId': deviceId,
    });
    final serverPubB64 = hs['serverPub']?.toString() ?? '';
    if (!LanCrypto.constantTimeEquals(serverPubB64, expectedServerPubB64)) {
      throw const LanCryptoException(
        'Публичный ключ сервера не совпадает с закреплённым (pinning mismatch)!',
      );
    }

    final sessionId = hs['sessionId']?.toString() ?? '';
    final serverNonce = base64Decode(hs['serverNonce']?.toString() ?? '');
    final clientKp = await keyStore.getOrCreateClientKeyPair();
    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: clientKp,
      remotePublicKey: LanCrypto.publicKeyFromBase64(serverPubB64),
      serverNonce: serverNonce,
    );

    return ClientLanSession(
      host: host,
      port: port,
      deviceId: deviceId,
      sessionId: sessionId,
      deviceToken: token,
      keys: keys,
    );
  }

  /// Зашифрованный RPC-вызов поверх `/lan/rpc`.
  Future<({int status, Map<String, dynamic> body})> encryptedRpc({
    required ClientLanSession session,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    String? extraAad,
  }) async {
    session.clientSeq++;
    final inner = utf8.encode(
      jsonEncode({
        'method': method,
        'path': path,
        'token': session.deviceToken,
        'body': body ?? const {},
      }),
    );
    final env = await LanCrypto.encryptEnvelope(
      key: session.keys.clientToServer,
      plaintext: inner,
      deviceId: session.deviceId,
      sessionId: session.sessionId,
      seq: session.clientSeq,
      extraAad: extraAad,
    );
    if (extraAad != null) {
      env['aad'] = extraAad;
    }

    final respEnv = await _postJson(
      session.host,
      session.port,
      '/lan/rpc',
      env,
      timeout: const Duration(seconds: 20),
    );
    final clear = await LanCrypto.decryptEnvelope(
      key: session.keys.serverToClient,
      envelope: respEnv,
      expectedDeviceId: session.deviceId,
      expectedSessionId: session.sessionId,
      replayWindow: session.serverReplayWindow,
    );
    final decoded = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    final status = (decoded['status'] as num?)?.toInt() ?? 500;
    final rawBody = decoded['body'];
    final map = rawBody is Map<String, dynamic>
        ? rawBody
        : (rawBody is Map
            ? rawBody.map((k, v) => MapEntry(k.toString(), v))
            : <String, dynamic>{});
    return (status: status, body: map);
  }

  /// Чанковая выгрузка файла в `assets/` на ПК с проверкой SHA-256 и AAD на каждый чанк.
  Future<bool> uploadAssetChunked({
    required ClientLanSession session,
    required String boardId,
    required String assetName,
    bool Function()? isCancelled,
  }) async {
    final file = assetStorage.resolveAssetFileSync(assetName);
    if (!await file.exists()) return false;
    final bytes = await file.readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final totalChunks = math.max(1, (bytes.length / chunkSizeBytes).ceil());

    final initRes = await encryptedRpc(
      session: session,
      method: 'POST',
      path: '/boards/$boardId/assets/init',
      body: {
        'fileName': assetName,
        'sha256': digest,
        'totalSize': bytes.length,
        'totalChunks': totalChunks,
      },
    );
    if (initRes.status != HttpStatus.ok) return false;
    if (initRes.body['alreadyExists'] == true) return true;

    final uploadId = initRes.body['uploadId']?.toString() ?? '';
    if (uploadId.isEmpty) return false;

    for (var i = 0; i < totalChunks; i++) {
      if (isCancelled?.call() ?? false) return false;
      final start = i * chunkSizeBytes;
      final end = math.min(bytes.length, start + chunkSizeBytes);
      final slice = bytes.sublist(start, end);
      final chunkAad = 'chunk|$uploadId|$i|$totalChunks';

      final putRes = await encryptedRpc(
        session: session,
        method: 'PUT',
        path: '/boards/$boardId/assets/$uploadId/$i',
        body: {'dataBase64': base64Encode(slice)},
        extraAad: chunkAad,
      );
      if (putRes.status != HttpStatus.ok) return false;
    }

    final commitRes = await encryptedRpc(
      session: session,
      method: 'POST',
      path: '/boards/$boardId/assets/$uploadId/commit',
    );
    return commitRes.status == HttpStatus.ok;
  }

  /// Строгий 6-шаговый цикл синхронизации.
  Future<SyncRunResult> runFullSync({
    required ClientLanSession session,
    required int lastSyncRev,
    required List<MindBoard> currentBoards,
    required Future<void> Function(
      List<MindBoard> pulledBoards,
      int newServerRev,
      Set<String> protectedEntityIds,
    ) onApplyPull,
    void Function(String stage, double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    // 1. Локальный снимок при первой синхронизации
    if (lastSyncRev == 0) {
      onProgress?.call('Создание локального снимка...', 0.1);
      try {
        await backupService.createSnapshot(
          boards: currentBoards,
          serverRev: lastSyncRev,
          reason: 'before_first_sync',
        );
      } catch (_) {}
    }

    if (isCancelled?.call() ?? false) {
      return SyncRunResult(
        ackedCount: 0,
        conflicts: const [],
        pulledBoardsCount: 0,
        newServerRev: lastSyncRev,
        cancelled: true,
      );
    }

    // 2. GET /sync/manifest
    onProgress?.call('Получение манифеста с ПК...', 0.2);
    final manifestRes = await encryptedRpc(
      session: session,
      method: 'GET',
      path: '/sync/manifest',
    );
    if (manifestRes.status != HttpStatus.ok) {
      throw const LanCryptoException('Не удалось получить манифест синхронизации.');
    }
    final serverAssetHashes =
        ((manifestRes.body['assetHashes'] as List?) ?? const [])
            .map((e) => e.toString().toLowerCase())
            .toSet();

    // 3. Чанковая выгрузка недостающих ассетов из outbox
    final outbox = storage.loadOutbox();
    final pendingOps =
        outbox.where((o) => o.state == OutboxOpState.pending).toList();

    onProgress?.call('Проверка и отправка файлов...', 0.35);
    final localHashMap = await assetStorage.listAssetSha256Map();
    for (final op in pendingOps) {
      if (isCancelled?.call() ?? false) {
        return SyncRunResult(
          ackedCount: 0,
          conflicts: const [],
          pulledBoardsCount: 0,
          newServerRev: lastSyncRev,
          cancelled: true,
        );
      }
      for (final hash in op.requiredAssetHashes) {
        final lower = hash.toLowerCase();
        if (!serverAssetHashes.contains(lower)) {
          final localName = localHashMap[lower];
          if (localName != null) {
            final ok = await uploadAssetChunked(
              session: session,
              boardId: op.boardId,
              assetName: localName,
              isCancelled: isCancelled,
            );
            if (ok) serverAssetHashes.add(lower);
          }
        }
      }
    }

    // 4. POST /sync/push батчами по 50 операций
    onProgress?.call('Отправка локальных правок...', 0.55);
    final ackedIds = <String>{};
    final allConflicts = <SyncConflict>[];
    var latestServerRev = (manifestRes.body['serverRev'] as num?)?.toInt() ?? lastSyncRev;

    const batchSize = 50;
    for (var i = 0; i < pendingOps.length; i += batchSize) {
      if (isCancelled?.call() ?? false) break;
      final batch = pendingOps.sublist(
        i,
        math.min(i + batchSize, pendingOps.length),
      );
      final pushRes = await encryptedRpc(
        session: session,
        method: 'POST',
        path: '/sync/push',
        body: {'ops': batch.map((o) => o.toJson()).toList()},
      );
      if (pushRes.status == HttpStatus.ok) {
        final acked = ((pushRes.body['ackedOpIds'] as List?) ?? const [])
            .map((e) => e.toString());
        ackedIds.addAll(acked);
        final rawConflicts = (pushRes.body['conflicts'] as List?) ?? const [];
        for (final c in rawConflicts) {
          if (c is Map) allConflicts.add(SyncConflict.fromJson(c));
        }
        latestServerRev =
            (pushRes.body['serverRev'] as num?)?.toInt() ?? latestServerRev;
      }
    }

    // Удаляем из outbox ТОЛЬКО явно подтверждённые операции
    final conflictOpIds = allConflicts.map((c) => c.opId).toSet();
    final remainingOutbox = <OutboxOp>[];
    for (final op in outbox) {
      if (ackedIds.contains(op.opId)) continue;
      if (conflictOpIds.contains(op.opId)) {
        remainingOutbox.add(op.copyWith(state: OutboxOpState.conflict));
      } else {
        remainingOutbox.add(op);
      }
    }
    await storage.saveOutbox(remainingOutbox);

    if (allConflicts.isNotEmpty) {
      final existingConflicts = storage.loadConflicts();
      final byOp = {for (final c in existingConflicts) c.opId: c};
      for (final c in allConflicts) {
        byOp[c.opId] = c;
      }
      await storage.saveConflicts(byOp.values.toList());
    }

    if (isCancelled?.call() ?? false) {
      return SyncRunResult(
        ackedCount: ackedIds.length,
        conflicts: allConflicts,
        pulledBoardsCount: 0,
        newServerRev: lastSyncRev,
        cancelled: true,
      );
    }

    // 5. GET /sync/pull?sinceRev=<lastSyncRev>
    onProgress?.call('Получение обновлений с ПК...', 0.8);
    final pullRes = await encryptedRpc(
      session: session,
      method: 'GET',
      path: '/sync/pull?sinceRev=$lastSyncRev',
    );
    var pulledCount = 0;
    if (pullRes.status == HttpStatus.ok) {
      final rawBoards = (pullRes.body['boards'] as List?) ?? const [];
      final pulledBoards = rawBoards
          .whereType<Map<dynamic, dynamic>>()
          .map(MindBoard.fromJson)
          .toList();
      pulledCount = pulledBoards.length;
      latestServerRev =
          (pullRes.body['serverRev'] as num?)?.toInt() ?? latestServerRev;

      final protectedIds = <String>{
        for (final op in remainingOutbox) op.entityId,
        for (final c in storage.loadConflicts()) c.entityId,
      };
      await onApplyPull(pulledBoards, latestServerRev, protectedIds);

      // Докачиваем с ПК локальные картинки-вложения, которых ещё нет на телефоне
      for (final b in pulledBoards) {
        for (final n in b.activeNodes) {
          for (final att in n.attachments) {
            if (isCancelled?.call() ?? false) break;
            if (att.type.name != 'file' || !att.isImage) continue;
            final localFile = assetStorage.resolveAssetFileSync(att.target);
            if (await localFile.exists()) continue;
            try {
              final res = await encryptedRpc(
                session: session,
                method: 'GET',
                path: '/boards/${b.id}/assets/${att.id}?include=content',
              );
              final b64 = res.body['contentBase64']?.toString();
              if (res.status == HttpStatus.ok && b64 != null && b64.isNotEmpty) {
                await assetStorage.writeAssetBytes(
                  att.target,
                  base64Decode(b64),
                  expectedSha256: res.body['sha256']?.toString(),
                );
              }
            } catch (_) {}
          }
        }
      }
    }

    onProgress?.call('Синхронизация завершена', 1.0);
    return SyncRunResult(
      ackedCount: ackedIds.length,
      conflicts: allConflicts,
      pulledBoardsCount: pulledCount,
      newServerRev: latestServerRev,
    );
  }

  Future<Map<String, dynamic>> _postJson(
    String host,
    int port,
    String path,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .postUrl(Uri.http('$host:$port', path))
          .timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));
      final resp = await req.close().timeout(timeout);
      final body = await utf8.decoder.bind(resp).join().timeout(timeout);
      final decoded = jsonDecode(body);
      if (resp.statusCode >= 400) {
        final msg = decoded is Map ? decoded['error']?.toString() : body;
        throw LanCryptoException(msg ?? 'HTTP ${resp.statusCode}');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const LanCryptoException('Ожидался JSON-объект от сервера.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}
