import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../../models/edge.dart';
import '../../models/frame.dart';
import '../../models/node.dart';
import '../../models/sync_models.dart';
import '../../models/tag_and_focus.dart';
import '../../providers/graph_provider.dart';
import '../storage/asset_storage_service.dart';
import '../storage/backup_service.dart';
import '../storage/hive_storage_service.dart';
import '../storage/path_security.dart';
import '../sync/lan_crypto.dart';
import '../sync/pairing_manager.dart';
import '../sync/secure_key_store.dart';

class _LanSession {
  _LanSession({
    required this.sessionId,
    required this.deviceId,
    required this.keys,
    required this.createdAt,
  });

  final String sessionId;
  final String deviceId;
  final SessionKeys keys;
  final DateTime createdAt;
  final ReplayWindow replayWindow = ReplayWindow();
  int serverSeq = 0;
}

class _PendingUpload {
  _PendingUpload({
    required this.uploadId,
    required this.boardId,
    required this.fileName,
    required this.expectedSha256,
    required this.totalSize,
    required this.totalChunks,
    required this.partFile,
  });

  final String uploadId;
  final String boardId;
  final String fileName;
  final String expectedSha256;
  final int totalSize;
  final int totalChunks;
  final File partFile;
  final Map<int, Uint8List> chunks = {};
}

class BridgeService {
  BridgeService({
    required this.graphNotifier,
    required this.storage,
    required this.assetStorage,
    required this.backupService,
    required this.keyStore,
    this.supportDirOverride,
  });

  static const _uuid = Uuid();
  static const int maxJsonBodyBytes = 10 * 1024 * 1024; // 10 MB

  final GraphNotifier graphNotifier;
  final HiveStorageService storage;
  final AssetStorageService assetStorage;
  final BackupService backupService;
  final SecureKeyStore keyStore;
  final Directory? supportDirOverride;

  final PairingManager pairingManager = PairingManager();
  final LanDiscoveryService discoveryService = LanDiscoveryService();

  HttpServer? _mcpServer;
  HttpServer? _lanServer;
  String? _mcpToken;
  File? _mcpBridgeFile;
  SimpleKeyPair? _serverKeyPair;
  String? _serverPubKeyB64;
  String? _serverId;

  final Map<String, _LanSession> _sessions = {};
  final Map<String, List<({WebSocket ws, _LanSession session})>> _wsByDevice = {};
  final Map<String, _PendingUpload> _pendingUploads = {};
  final Map<String, List<DateTime>> _rateLimitBuckets = {};

  int? get mcpPort => _mcpServer?.port;
  String? get mcpToken => _mcpToken;
  String? get mcpBridgeFilePath => _mcpBridgeFile?.path;
  int? get lanPort => _lanServer?.port;
  bool get isLanRunning => _lanServer != null;
  String? get serverId => _serverId;
  String? get serverPubKeyB64 => _serverPubKeyB64;
  String get serverName => Platform.localHostname;

  Future<void> initKeys() async {
    _serverKeyPair ??= await keyStore.getOrCreateServerKeyPair();
    _serverPubKeyB64 ??=
        await LanCrypto.extractPublicKeyBase64(_serverKeyPair!);
    _serverId ??= LanCrypto.serverIdFromPubKey(_serverPubKeyB64!);
  }

  /// Запускает локальный MCP-слушатель строго на `127.0.0.1`.
  Future<void> startMcpServer({int preferredPort = 47821}) async {
    if (_mcpServer != null) return;
    await initKeys();
    _mcpToken = LanCrypto.generateSecureToken(32);

    try {
      _mcpServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        preferredPort,
      );
    } catch (_) {
      _mcpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }

    final supportDir =
        supportDirOverride ?? await getApplicationSupportDirectory();
    _mcpBridgeFile = PathSecurity.resolveSafeChild(
      supportDir,
      'mcp_bridge.json',
    );
    final info = {
      'host': '127.0.0.1',
      'port': _mcpServer!.port,
      'token': _mcpToken,
      'pid': pid,
    };
    await PathSecurity.atomicWriteBytes(
      _mcpBridgeFile!,
      utf8.encode(const JsonEncoder.withIndent('  ').convert(info)),
    );
    await PathSecurity.restrictWindowsFileAcl(_mcpBridgeFile!);

    _mcpServer!.listen(_handleMcpRequest);
  }

  Future<void> stopMcpServer() async {
    await _mcpServer?.close(force: true);
    _mcpServer = null;
    if (_mcpBridgeFile != null && await _mcpBridgeFile!.exists()) {
      try {
        final decoded = jsonDecode(await _mcpBridgeFile!.readAsString());
        if (decoded is Map && decoded['pid'] == pid) {
          await _mcpBridgeFile!.delete();
        }
      } catch (_) {}
    }
  }

  /// Запускает LAN-слушатель для сопряжённых Android-устройств (по умолчанию выключен).
  Future<void> startLanServer({int preferredPort = 47822}) async {
    if (_lanServer != null) return;
    await initKeys();

    try {
      _lanServer = await HttpServer.bind(
        InternetAddress.anyIPv4,
        preferredPort,
      );
    } catch (_) {
      _lanServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }

    _lanServer!.listen(_handleLanRequest);

    await discoveryService.startBroadcasting(
      serverId: _serverId!,
      serverName: serverName,
      lanPort: _lanServer!.port,
      isPairingOpen: () => pairingManager.isPairingOpen,
    );
  }

  Future<void> stopLanServer() async {
    await discoveryService.stopBroadcasting();
    pairingManager.cancelPairing();
    for (final list in _wsByDevice.values) {
      for (final item in list) {
        unawaited(item.ws.close());
      }
    }
    _wsByDevice.clear();
    _sessions.clear();
    await _lanServer?.close(force: true);
    _lanServer = null;
  }

  /// Мгновенный отзыв доступа устройства: удаляет из списка, закрывает WS и обнуляет сессии.
  Future<void> revokeDevice(String deviceId) async {
    final devices = storage.loadPairedDevices();
    final updated = devices.where((d) => d.deviceId != deviceId).toList();
    await storage.savePairedDevices(updated);

    _sessions.removeWhere((_, s) => s.deviceId == deviceId);
    final sockets = _wsByDevice.remove(deviceId);
    if (sockets != null) {
      for (final item in sockets) {
        unawaited(item.ws.close(WebSocketStatus.policyViolation, 'Revoked'));
      }
    }
  }

  /// Рассылает зашифрованное событие всем подключённым WS-клиентам.
  void broadcastEvent(String eventType, Map<String, dynamic> data) {
    if (_wsByDevice.isEmpty) return;
    final payloadBytes = utf8.encode(
      jsonEncode({
        'type': eventType,
        'data': data,
        'ts': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    for (final entry in _wsByDevice.entries.toList()) {
      for (final item in entry.value.toList()) {
        item.session.serverSeq++;
        unawaited(() async {
          try {
            final env = await LanCrypto.encryptEnvelope(
              key: item.session.keys.serverToClient,
              plaintext: payloadBytes,
              deviceId: item.session.deviceId,
              sessionId: item.session.sessionId,
              seq: item.session.serverSeq,
            );
            item.ws.add(jsonEncode(env));
          } catch (_) {}
        }());
      }
    }
  }

  // --- Защита MCP (127.0.0.1) ---

  Future<void> _handleMcpRequest(HttpRequest req) async {
    try {
      // 1. Защита от DNS rebinding: проверяем Host
      final host = req.headers.value(HttpHeaders.hostHeader) ?? '';
      final port = _mcpServer?.port;
      final validHost = host == '127.0.0.1:$port' ||
          host == 'localhost:$port' ||
          host == '127.0.0.1' ||
          host == 'localhost';
      if (!validHost) {
        _sendJson(req.response, HttpStatus.forbidden, {
          'error': 'Invalid Host header',
        });
        return;
      }

      // 2. Защита от браузерного CSRF: отклоняем любой Origin
      final origin = req.headers.value('origin');
      if (origin != null && origin.isNotEmpty) {
        _sendJson(req.response, HttpStatus.forbidden, {
          'error': 'Origin header not allowed',
        });
        return;
      }

      // 3. Проверка Bearer-токена в константном времени
      final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
      if (!auth.startsWith('Bearer ')) {
        _sendJson(req.response, HttpStatus.unauthorized, {
          'error': 'Missing Bearer token',
        });
        return;
      }
      final token = auth.substring(7).trim();
      if (_mcpToken == null || !LanCrypto.constantTimeEquals(_mcpToken!, token)) {
        _sendJson(req.response, HttpStatus.unauthorized, {
          'error': 'Invalid Bearer token',
        });
        return;
      }

      final bodyMap = await _readJsonBody(req);
      final result = await _dispatchApi(
        method: req.method,
        uri: req.uri,
        body: bodyMap,
        isMcp: true,
      );
      _sendJson(req.response, result.status, result.body);
    } on _HttpError catch (e) {
      _sendJson(req.response, e.status, {'error': e.message});
    } catch (e) {
      _sendJson(req.response, HttpStatus.internalServerError, {
        'error': 'Internal server error',
      });
    }
  }

  // --- Защита LAN (шифрование + спаривание + rate limit) ---

  bool _checkRateLimit(String ip, {int maxPerMinute = 20}) {
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(const Duration(minutes: 1));
    final list = _rateLimitBuckets.putIfAbsent(ip, () => []);
    list.removeWhere((t) => t.isBefore(cutoff));
    if (list.length >= maxPerMinute) return false;
    list.add(now);
    return true;
  }

  Future<void> _handleLanRequest(HttpRequest req) async {
    try {
      // Отклоняем неожиданные браузерные Origin
      final origin = req.headers.value('origin');
      if (origin != null && origin.isNotEmpty) {
        _sendJson(req.response, HttpStatus.forbidden, {
          'error': 'Origin not allowed',
        });
        return;
      }

      final path = req.uri.path;
      final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';

      // Публичный легковесный /health (только несекретные метаданные)
      if (req.method == 'GET' && path == '/health') {
        _sendJson(req.response, HttpStatus.ok, {
          'protocolVersion': 1,
          'serverId': _serverId,
          'name': serverName,
          'pairingOpen': pairingManager.isPairingOpen,
        });
        return;
      }

      // Rate limit на спаривание и аутентификацию
      if (path.startsWith('/pair/') || path.startsWith('/auth/')) {
        if (!_checkRateLimit(remoteIp, maxPerMinute: 25)) {
          _sendJson(req.response, HttpStatus.tooManyRequests, {
            'error': 'Rate limit exceeded',
          });
          return;
        }
      }

      // Режим A — QR: зашифрованный /pair/claim
      if (req.method == 'POST' && path == '/pair/claim') {
        await _handlePairClaim(req);
        return;
      }

      // Режим B — 6-значный код + SAS
      if (req.method == 'POST' && path == '/pair/code-claim') {
        await _handlePairCodeClaim(req);
        return;
      }

      // Рукопожатие сессии: выдаёт одноразовый serverNonce и sessionId
      if (req.method == 'POST' && path == '/auth/handshake') {
        await _handleAuthHandshake(req);
        return;
      }

      // Защищённый WebSocket
      if (path == '/ws') {
        await _handleLanWebSocket(req);
        return;
      }

      // Защищённый AEAD RPC-канал для всех API/sync/chunk вызовов
      if (req.method == 'POST' && path == '/lan/rpc') {
        await _handleLanEncryptedRpc(req);
        return;
      }

      _sendJson(req.response, HttpStatus.notFound, {'error': 'Not found'});
    } on _HttpError catch (e) {
      _sendJson(req.response, e.status, {'error': e.message});
    } catch (_) {
      _sendJson(req.response, HttpStatus.internalServerError, {
        'error': 'Internal server error',
      });
    }
  }

  Future<void> _handlePairClaim(HttpRequest req) async {
    final outer = await _readJsonBody(req);
    final clientPubB64 = outer['clientPub']?.toString() ?? '';
    final envelope = outer['envelope'];
    if (clientPubB64.isEmpty || envelope is! Map<String, dynamic>) {
      throw const _HttpError(HttpStatus.badRequest, 'Invalid pair payload');
    }

    final clientPub = LanCrypto.publicKeyFromBase64(clientPubB64);
    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: _serverKeyPair!,
      remotePublicKey: clientPub,
      serverNonce: utf8.encode('memonode-pair-v1'),
    );

    final clearBytes = await LanCrypto.decryptEnvelope(
      key: keys.clientToServer,
      envelope: envelope,
      expectedDeviceId: 'pairing',
      expectedSessionId: 'pair',
    );
    final inner = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
    final pairToken = inner['pair']?.toString() ?? '';
    final deviceId = inner['deviceId']?.toString() ?? '';
    final deviceName = inner['deviceName']?.toString() ?? 'Android';

    final err = pairingManager.validatePairToken(pairToken);
    if (err != null) {
      throw _HttpError(HttpStatus.unauthorized, err);
    }

    final fingerprint = LanCrypto.keyFingerprint6(clientPubB64);
    final approved = pairingManager.onApprovalRequired != null
        ? await pairingManager.onApprovalRequired!(
            PairingRequest(
              deviceId: deviceId,
              deviceName: deviceName,
              devicePubKey: clientPubB64,
              fingerprintOrSas: fingerprint,
              isSasMode: false,
            ),
          )
        : true;

    if (!approved) {
      throw const _HttpError(
        HttpStatus.forbidden,
        'Пользователь отклонил подключение на ПК.',
      );
    }

    pairingManager.markConsumed();
    final deviceToken = await _saveNewPairedDevice(
      deviceId: deviceId,
      deviceName: deviceName,
      devicePubKey: clientPubB64,
    );

    final respPlain = utf8.encode(
      jsonEncode({
        'ok': true,
        'serverId': _serverId,
        'serverName': serverName,
        'deviceToken': deviceToken,
      }),
    );
    final respEnv = await LanCrypto.encryptEnvelope(
      key: keys.serverToClient,
      plaintext: respPlain,
      deviceId: 'pairing',
      sessionId: 'pair',
      seq: 1,
    );
    _sendJson(req.response, HttpStatus.ok, {'envelope': respEnv});
  }

  Future<void> _handlePairCodeClaim(HttpRequest req) async {
    final outer = await _readJsonBody(req);
    final clientPubB64 = outer['clientPub']?.toString() ?? '';
    final envelope = outer['envelope'];
    if (clientPubB64.isEmpty || envelope is! Map<String, dynamic>) {
      throw const _HttpError(HttpStatus.badRequest, 'Invalid code payload');
    }

    final clientPub = LanCrypto.publicKeyFromBase64(clientPubB64);
    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: _serverKeyPair!,
      remotePublicKey: clientPub,
      serverNonce: utf8.encode('memonode-code-pair-v1'),
    );

    final clearBytes = await LanCrypto.decryptEnvelope(
      key: keys.clientToServer,
      envelope: envelope,
      expectedDeviceId: 'pairing-code',
      expectedSessionId: 'code',
    );
    final inner = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
    final code = inner['code']?.toString() ?? '';
    final deviceId = inner['deviceId']?.toString() ?? '';
    final deviceName = inner['deviceName']?.toString() ?? 'Android';

    final err = pairingManager.validateSixDigitCode(code);
    if (err != null) {
      throw _HttpError(HttpStatus.unauthorized, err);
    }

    final sas = await LanCrypto.computeSasCode(
      localKeyPair: _serverKeyPair!,
      remotePublicKey: clientPub,
      pubServerB64: _serverPubKeyB64!,
      pubClientB64: clientPubB64,
      pairingCode: code,
    );

    final approved = pairingManager.onApprovalRequired != null
        ? await pairingManager.onApprovalRequired!(
            PairingRequest(
              deviceId: deviceId,
              deviceName: deviceName,
              devicePubKey: clientPubB64,
              fingerprintOrSas: sas,
              isSasMode: true,
            ),
          )
        : true;

    if (!approved) {
      throw const _HttpError(
        HttpStatus.forbidden,
        'Коды SAS не подтверждены на ПК.',
      );
    }

    pairingManager.markConsumed();
    final deviceToken = await _saveNewPairedDevice(
      deviceId: deviceId,
      deviceName: deviceName,
      devicePubKey: clientPubB64,
    );

    final respPlain = utf8.encode(
      jsonEncode({
        'ok': true,
        'serverId': _serverId,
        'serverName': serverName,
        'sas': sas,
        'deviceToken': deviceToken,
      }),
    );
    final respEnv = await LanCrypto.encryptEnvelope(
      key: keys.serverToClient,
      plaintext: respPlain,
      deviceId: 'pairing-code',
      sessionId: 'code',
      seq: 1,
    );
    _sendJson(req.response, HttpStatus.ok, {'envelope': respEnv});
  }

  Future<String> _saveNewPairedDevice({
    required String deviceId,
    required String deviceName,
    required String devicePubKey,
  }) async {
    // Автоматический снимок перед первой синхронизацией нового устройства
    try {
      await backupService.createSnapshot(
        boards: graphNotifier.currentState.boards,
        serverRev: graphNotifier.currentState.serverRev,
        reason: 'new_device_paired',
      );
    } catch (_) {}

    final deviceToken = LanCrypto.generateSecureToken(32);
    final tokenHash = LanCrypto.sha256String(deviceToken);
    final now = DateTime.now().toUtc();
    final existing = storage.loadPairedDevices();
    final updated = [
      ...existing.where((d) => d.deviceId != deviceId),
      PairedDevice(
        deviceId: deviceId,
        name: deviceName,
        devicePubKey: devicePubKey,
        tokenHash: tokenHash,
        createdAt: now,
        lastSeenAt: now,
      ),
    ];
    await storage.savePairedDevices(updated);
    return deviceToken;
  }

  Future<void> _handleAuthHandshake(HttpRequest req) async {
    final body = await _readJsonBody(req);
    final deviceId = body['deviceId']?.toString() ?? '';
    final device = storage
        .loadPairedDevices()
        .where((d) => d.deviceId == deviceId)
        .firstOrNull;
    if (device == null) {
      throw const _HttpError(HttpStatus.unauthorized, 'Unknown device');
    }

    final serverNonce = LanCrypto.randomBytes(16);
    final sessionId = _uuid.v4();
    final remotePub = LanCrypto.publicKeyFromBase64(device.devicePubKey);
    final keys = await LanCrypto.deriveSessionKeys(
      localKeyPair: _serverKeyPair!,
      remotePublicKey: remotePub,
      serverNonce: serverNonce,
    );

    _sessions[sessionId] = _LanSession(
      sessionId: sessionId,
      deviceId: deviceId,
      keys: keys,
      createdAt: DateTime.now().toUtc(),
    );

    _sendJson(req.response, HttpStatus.ok, {
      'sessionId': sessionId,
      'serverNonce': base64Encode(serverNonce),
      'serverId': _serverId,
      'serverPub': _serverPubKeyB64,
    });
  }

  Future<void> _handleLanEncryptedRpc(HttpRequest req) async {
    final outer = await _readJsonBody(req);
    final sessionId = outer['sessionId']?.toString() ?? '';
    final deviceId = outer['deviceId']?.toString() ?? '';
    final extraAad = outer['aad']?.toString();

    final session = _sessions[sessionId];
    if (session == null || session.deviceId != deviceId) {
      throw const _HttpError(HttpStatus.unauthorized, 'Invalid session');
    }

    final device = storage
        .loadPairedDevices()
        .where((d) => d.deviceId == deviceId)
        .firstOrNull;
    if (device == null) {
      _sessions.remove(sessionId);
      throw const _HttpError(HttpStatus.unauthorized, 'Device revoked');
    }

    final clearBytes = await LanCrypto.decryptEnvelope(
      key: session.keys.clientToServer,
      envelope: outer,
      expectedDeviceId: deviceId,
      expectedSessionId: sessionId,
      extraAad: extraAad,
      replayWindow: session.replayWindow,
    );

    final inner = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
    final token = inner['token']?.toString() ?? '';
    if (!LanCrypto.constantTimeEquals(
      LanCrypto.sha256String(token),
      device.tokenHash,
    )) {
      throw const _HttpError(HttpStatus.unauthorized, 'Invalid device token');
    }

    // Обновляем lastSeenAt
    final devices = storage.loadPairedDevices();
    await storage.savePairedDevices([
      for (final d in devices)
        if (d.deviceId == deviceId)
          d.copyWith(lastSeenAt: DateTime.now().toUtc())
        else
          d,
    ]);

    final method = inner['method']?.toString() ?? 'GET';
    final pathWithQuery = inner['path']?.toString() ?? '/health';
    final uri = Uri.parse('http://lan$pathWithQuery');
    final rawBody = inner['body'];
    final bodyMap = rawBody is Map<String, dynamic>
        ? rawBody
        : (rawBody is Map
            ? rawBody.map((k, v) => MapEntry(k.toString(), v))
            : <String, dynamic>{});

    final result = await _dispatchApi(
      method: method,
      uri: uri,
      body: bodyMap,
      isMcp: false,
      deviceId: deviceId,
    );

    session.serverSeq++;
    final respEnv = await LanCrypto.encryptEnvelope(
      key: session.keys.serverToClient,
      plaintext: utf8.encode(
        jsonEncode({'status': result.status, 'body': result.body}),
      ),
      deviceId: deviceId,
      sessionId: sessionId,
      seq: session.serverSeq,
    );
    _sendJson(req.response, HttpStatus.ok, respEnv);
  }

  Future<void> _handleLanWebSocket(HttpRequest req) async {
    final sessionId = req.headers.value('x-session-id') ?? '';
    final deviceId = req.headers.value('x-device-id') ?? '';
    final session = _sessions[sessionId];
    if (session == null || session.deviceId != deviceId) {
      _sendJson(req.response, HttpStatus.unauthorized, {'error': 'Unauthorized'});
      return;
    }

    final ws = await WebSocketTransformer.upgrade(req);
    final entry = (ws: ws, session: session);
    _wsByDevice.putIfAbsent(deviceId, () => []).add(entry);

    ws.listen(
      (raw) async {
        try {
          final env = jsonDecode(raw.toString()) as Map<String, dynamic>;
          final clear = await LanCrypto.decryptEnvelope(
            key: session.keys.clientToServer,
            envelope: env,
            expectedDeviceId: deviceId,
            expectedSessionId: sessionId,
            replayWindow: session.replayWindow,
          );
          final msg = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
          if (msg['type'] == 'ping') {
            session.serverSeq++;
            final pong = await LanCrypto.encryptEnvelope(
              key: session.keys.serverToClient,
              plaintext: utf8.encode(jsonEncode({'type': 'pong'})),
              deviceId: deviceId,
              sessionId: sessionId,
              seq: session.serverSeq,
            );
            ws.add(jsonEncode(pong));
          }
        } catch (_) {}
      },
      onDone: () {
        _wsByDevice[deviceId]?.remove(entry);
      },
      onError: (_) {
        _wsByDevice[deviceId]?.remove(entry);
      },
    );
  }

  // --- Единый маршрутизатор API (MCP + LAN) ---

  Future<({int status, Map<String, dynamic> body})> _dispatchApi({
    required String method,
    required Uri uri,
    required Map<String, dynamic> body,
    required bool isMcp,
    String? deviceId,
  }) async {
    final segs = uri.pathSegments;
    final state = graphNotifier.currentState;

    // GET /health
    if (method == 'GET' && segs.length == 1 && segs[0] == 'health') {
      return (
        status: HttpStatus.ok,
        body: {
          'protocolVersion': 1,
          'serverId': _serverId,
          'name': serverName,
          'serverRev': state.serverRev,
          'activeBoardId': state.activeBoardId,
        },
      );
    }

    // GET /boards
    if (method == 'GET' && segs.length == 1 && segs[0] == 'boards') {
      final includeDeleted = uri.queryParameters['includeDeleted'] == 'true';
      final list = includeDeleted ? state.boards : state.visibleBoards;
      return (
        status: HttpStatus.ok,
        body: {
          'serverRev': state.serverRev,
          'boards': [
            for (final b in list)
              {
                'id': b.id,
                'title': b.title,
                'nodeCount': b.activeNodes.length,
                'edgeCount': b.activeEdges.length,
                'frameCount': b.activeFrames.length,
                'rev': b.rev,
                'updatedAt': b.updatedAt.toUtc().toIso8601String(),
                if (b.deletedAt != null)
                  'deletedAt': b.deletedAt!.toUtc().toIso8601String(),
              },
          ],
        },
      );
    }

    // POST /boards
    if (method == 'POST' && segs.length == 1 && segs[0] == 'boards') {
      final title = body['title']?.toString() ?? 'Новая доска';
      final created = await graphNotifier.createBoard(title);
      return (
        status: HttpStatus.created,
        body: {'board': created.toJson(includeTombstones: false)},
      );
    }

    // /boards/:id/...
    if (segs.length >= 3 && segs[0] == 'boards') {
      final boardId = segs[1];
      final action = segs[2];
      final board = state.boards.where((b) => b.id == boardId).firstOrNull;
      if (board == null) {
        return (status: HttpStatus.notFound, body: {'error': 'Board not found'});
      }

      // GET /boards/:id/full
      if (method == 'GET' && action == 'full') {
        final includeTombstones =
            uri.queryParameters['includeTombstones'] == 'true';
        return (
          status: HttpStatus.ok,
          body: {
            'board': board.toJson(includeTombstones: includeTombstones),
            'serverRev': state.serverRev,
          },
        );
      }

      // GET /boards/:id/outline (без координат и бинарников; ?nodeId=&depth=)
      if (method == 'GET' && action == 'outline') {
        final rootId = uri.queryParameters['nodeId'];
        final depth = int.tryParse(uri.queryParameters['depth'] ?? '') ?? 99;
        var nodes = board.activeNodes;
        var edges = board.activeEdges;

        if (rootId != null && rootId.isNotEmpty) {
          final allowed = <String>{rootId};
          var frontier = <String>{rootId};
          for (var d = 0; d < depth && frontier.isNotEmpty; d++) {
            final next = <String>{};
            for (final e in edges) {
              if (frontier.contains(e.sourceId) && allowed.add(e.targetId)) {
                next.add(e.targetId);
              }
              if (frontier.contains(e.targetId) && allowed.add(e.sourceId)) {
                next.add(e.sourceId);
              }
            }
            frontier = next;
          }
          nodes = nodes.where((n) => allowed.contains(n.id)).toList();
          edges = edges
              .where(
                (e) =>
                    allowed.contains(e.sourceId) && allowed.contains(e.targetId),
              )
              .toList();
        }

        return (
          status: HttpStatus.ok,
          body: {
            'id': board.id,
            'title': board.title,
            'rev': board.rev,
            'tags': [
              for (final t in TagAndFocusUtils.collectBoardTags(nodes))
                {'tag': t.tag, 'count': t.count},
            ],
            'frames': [
              for (final f in board.activeFrames)
                {
                  'id': f.id,
                  'title': f.title,
                  'accent': f.accent.name,
                  'isCollapsed': f.isCollapsed,
                  'nodeCount':
                      board.activeNodes.where((n) => n.frameId == f.id).length,
                },
            ],
            'nodes': [
              for (final n in nodes)
                {
                  'id': n.id,
                  'title': n.title,
                  'content': n.content,
                  'status': n.status.name,
                  if (n.frameId != null) 'frameId': n.frameId,
                  'tags': TagAndFocusUtils.extractNodeTags(n).toList(),
                  'rev': n.rev,
                  'attachments': [
                    for (final a in n.attachments)
                      {
                        'id': a.id,
                        'type': a.type.name,
                        'label': a.label,
                        'isImage': a.isImage,
                      },
                  ],
                },
            ],
            'edges': [
              for (final e in edges)
                {
                  'id': e.id,
                  'sourceId': e.sourceId,
                  'targetId': e.targetId,
                  'label': e.label,
                  'meaning': e.meaning.name,
                },
            ],
          },
        );
      }

      // GET /boards/:id/search?q=...
      if (method == 'GET' && action == 'search') {
        final q = (uri.queryParameters['q'] ?? '').trim().toLowerCase();
        final matches = board.activeNodes.where((n) {
          if (q.isEmpty) return true;
          return n.title.toLowerCase().contains(q) ||
              n.content.toLowerCase().contains(q) ||
              n.attachments.any((a) => a.label.toLowerCase().contains(q));
        }).toList();
        return (
          status: HttpStatus.ok,
          body: {
            'results': [
              for (final n in matches)
                {
                  'id': n.id,
                  'title': n.title,
                  'content': n.content,
                  'status': n.status.name,
                },
            ],
          },
        );
      }

      // POST /boards/:id/nodes
      if (method == 'POST' && action == 'nodes' && segs.length == 3) {
        final node = graphNotifier.addNode(
          boardId: boardId,
          title: body['title']?.toString() ?? 'Новая мысль',
          content: body['content']?.toString() ?? '',
          status: NodeStatus.fromName(body['status']?.toString()),
          frameId: body['frameId']?.toString(),
          x: (body['x'] as num?)?.toDouble(),
          y: (body['y'] as num?)?.toDouble(),
        );
        return (status: HttpStatus.created, body: {'node': node.toJson()});
      }

      // PATCH / DELETE /boards/:id/nodes/:nodeId
      if (action == 'nodes' && segs.length == 4) {
        final nodeId = segs[3];
        final existing =
            board.activeNodes.where((n) => n.id == nodeId).firstOrNull;
        if (existing == null) {
          return (status: HttpStatus.notFound, body: {'error': 'Node not found'});
        }
        if (method == 'PATCH') {
          final hasFrameKey = body.containsKey('frameId');
          final rawFrameId = body['frameId']?.toString();
          final updated = existing.copyWith(
            title: body['title']?.toString() ?? existing.title,
            content: body['content']?.toString() ?? existing.content,
            status: body['status'] != null
                ? NodeStatus.fromName(body['status']?.toString())
                : existing.status,
            frameId: (hasFrameKey && rawFrameId != null && rawFrameId.isNotEmpty)
                ? rawFrameId
                : existing.frameId,
            clearFrameId:
                hasFrameKey && (rawFrameId == null || rawFrameId.isEmpty),
            x: (body['x'] as num?)?.toDouble() ?? existing.x,
            y: (body['y'] as num?)?.toDouble() ?? existing.y,
          );
          graphNotifier.updateNode(updated, boardId: boardId);
          return (status: HttpStatus.ok, body: {'node': updated.toJson()});
        }
        if (method == 'DELETE') {
          graphNotifier.deleteNodeById(nodeId, boardId: boardId);
          return (status: HttpStatus.ok, body: {'deleted': true});
        }
      }

      // POST /boards/:id/frames
      if (method == 'POST' && action == 'frames' && segs.length == 3) {
        final frame = graphNotifier.addFrame(
          boardId: boardId,
          title: body['title']?.toString() ?? 'Фрейм',
          accent: FrameAccent.fromName(body['accent']?.toString()),
          x: (body['x'] as num?)?.toDouble(),
          y: (body['y'] as num?)?.toDouble(),
          width: (body['width'] as num?)?.toDouble(),
          height: (body['height'] as num?)?.toDouble(),
        );
        return (status: HttpStatus.created, body: {'frame': frame.toJson()});
      }

      // PATCH / DELETE /boards/:id/frames/:frameId
      if (action == 'frames' && segs.length == 4) {
        final frameId = segs[3];
        final existing =
            board.activeFrames.where((f) => f.id == frameId).firstOrNull;
        if (existing == null) {
          return (
            status: HttpStatus.notFound,
            body: {'error': 'Frame not found'},
          );
        }
        if (method == 'PATCH') {
          final updated = existing.copyWith(
            title: body['title']?.toString() ?? existing.title,
            accent: body['accent'] != null
                ? FrameAccent.fromName(body['accent']?.toString())
                : existing.accent,
            isCollapsed: body['isCollapsed'] is bool
                ? body['isCollapsed'] as bool
                : existing.isCollapsed,
            x: (body['x'] as num?)?.toDouble() ?? existing.x,
            y: (body['y'] as num?)?.toDouble() ?? existing.y,
            width: (body['width'] as num?)?.toDouble() ?? existing.width,
            height: (body['height'] as num?)?.toDouble() ?? existing.height,
          );
          graphNotifier.updateFrame(
            updated,
            boardId: boardId,
            rebindContainedNodes: body['rebindNodes'] == true,
          );
          return (status: HttpStatus.ok, body: {'frame': updated.toJson()});
        }
        if (method == 'DELETE') {
          graphNotifier.deleteFrame(
            frameId,
            boardId: boardId,
            deleteContainedNodes: body['deleteNodes'] == true,
          );
          return (status: HttpStatus.ok, body: {'deleted': true});
        }
      }

      // POST /boards/:id/edges
      if (method == 'POST' && action == 'edges' && segs.length == 3) {
        final edge = graphNotifier.addEdge(
          boardId: boardId,
          sourceId: body['sourceId']?.toString() ?? '',
          sourcePort: PortSide.fromName(body['sourcePort']?.toString() ?? 'right'),
          targetId: body['targetId']?.toString() ?? '',
          targetPort: PortSide.fromName(body['targetPort']?.toString() ?? 'left'),
          label: body['label']?.toString() ?? '',
          meaning: EdgeMeaning.fromName(body['meaning']?.toString()),
        );
        if (edge == null) {
          return (
            status: HttpStatus.badRequest,
            body: {'error': 'Edge already exists or invalid'},
          );
        }
        return (status: HttpStatus.created, body: {'edge': edge.toJson()});
      }

      // PATCH / DELETE /boards/:id/edges/:edgeId
      if (action == 'edges' && segs.length == 4) {
        final edgeId = segs[3];
        final existing =
            board.activeEdges.where((e) => e.id == edgeId).firstOrNull;
        if (existing == null) {
          return (status: HttpStatus.notFound, body: {'error': 'Edge not found'});
        }
        if (method == 'PATCH') {
          final updated = existing.copyWith(
            label: body['label']?.toString() ?? existing.label,
            meaning: body['meaning'] != null
                ? EdgeMeaning.fromName(body['meaning']?.toString())
                : existing.meaning,
            sourcePort: body['sourcePort'] != null
                ? PortSide.fromName(body['sourcePort']?.toString())
                : existing.sourcePort,
            targetPort: body['targetPort'] != null
                ? PortSide.fromName(body['targetPort']?.toString())
                : existing.targetPort,
          );
          graphNotifier.updateEdge(updated, boardId: boardId);
          return (status: HttpStatus.ok, body: {'edge': updated.toJson()});
        }
        if (method == 'DELETE') {
          graphNotifier.deleteEdge(edgeId, boardId: boardId);
          return (status: HttpStatus.ok, body: {'deleted': true});
        }
      }

      // POST /boards/:id/batch
      if (method == 'POST' && action == 'batch') {
        final rawNodes = (body['nodes'] as List?) ?? const [];
        final rawEdges = (body['edges'] as List?) ?? const [];
        final res = graphNotifier.applyBatch(
          boardId: boardId,
          nodesPayload: rawNodes
              .whereType<Map>()
              .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
              .toList(),
          edgesPayload: rawEdges
              .whereType<Map>()
              .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
              .toList(),
        );
        return (
          status: HttpStatus.ok,
          body: {
            'idMap': res.idMap,
            'nodes': res.createdNodes.map((n) => n.toJson()).toList(),
            'edges': res.createdEdges.map((e) => e.toJson()).toList(),
            'serverRev': graphNotifier.currentState.serverRev,
          },
        );
      }

      // POST /boards/:id/focus
      if (method == 'POST' && action == 'focus') {
        final nodeIds = ((body['nodeIds'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        graphNotifier.requestFocusCamera(boardId, nodeIds);
        return (status: HttpStatus.ok, body: {'focused': true});
      }

      // Чанковая загрузка ассетов: init / chunk / commit
      if (action == 'assets' && segs.length == 4 && segs[3] == 'init' && method == 'POST') {
        return _handleAssetUploadInit(boardId, body);
      }
      if (action == 'assets' && segs.length == 5 && segs[4] == 'commit' && method == 'POST') {
        return _handleAssetUploadCommit(segs[3]);
      }
      if (action == 'assets' && segs.length == 5 && method == 'PUT') {
        final chunkIdx = int.tryParse(segs[4]) ?? -1;
        return _handleAssetUploadChunk(segs[3], chunkIdx, body);
      }

      // GET /boards/:id/assets/:attachmentId
      if (method == 'GET' && action == 'assets' && segs.length == 4) {
        final attId = segs[3];
        NodeAttachment? found;
        for (final n in board.nodes) {
          for (final a in n.attachments) {
            if (a.id == attId) {
              found = a;
              break;
            }
          }
        }
        if (found == null) {
          return (
            status: HttpStatus.notFound,
            body: {'error': 'Attachment not found'},
          );
        }
        final includeContent = uri.queryParameters['include'] == 'content';
        final resp = <String, dynamic>{'attachment': found.toJson()};
        if (includeContent && found.type == AttachmentType.file) {
          final file = assetStorage.resolveAssetFileSync(found.target);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            const maxInline = 2 * 1024 * 1024; // 2 MB safe limit
            final lower = found.label.toLowerCase();
            final isSafeTextOrImage = found.isImage ||
                lower.endsWith('.txt') ||
                lower.endsWith('.md') ||
                lower.endsWith('.json');
            if (bytes.length <= maxInline && (!isMcp || isSafeTextOrImage)) {
              resp['contentBase64'] = base64Encode(bytes);
              resp['sha256'] = sha256.convert(bytes).toString();
            }
          }
        }
        return (status: HttpStatus.ok, body: resp);
      }
    }

    // --- Эндпоинты синхронизации ---

    // GET /sync/manifest
    if (method == 'GET' &&
        segs.length == 2 &&
        segs[0] == 'sync' &&
        segs[1] == 'manifest') {
      final assetMap = await assetStorage.listAssetSha256Map();
      return (
        status: HttpStatus.ok,
        body: {
          'serverRev': state.serverRev,
          'assetHashes': assetMap.keys.toList(),
          'boards': [
            for (final b in state.boards)
              {
                'id': b.id,
                'title': b.title,
                'rev': b.rev,
                'updatedAt': b.updatedAt.toUtc().toIso8601String(),
                if (b.deletedAt != null)
                  'deletedAt': b.deletedAt!.toUtc().toIso8601String(),
                'nodeCount': b.activeNodes.length,
                'edgeCount': b.activeEdges.length,
                'frameCount': b.activeFrames.length,
              },
          ],
        },
      );
    }

    // POST /sync/push
    if (method == 'POST' &&
        segs.length == 2 &&
        segs[0] == 'sync' &&
        segs[1] == 'push') {
      final rawOps = (body['ops'] as List?) ?? const [];
      final forceOverwrite = body['forceOverwrite'] as bool? ?? false;
      final ops = rawOps
          .whereType<Map<dynamic, dynamic>>()
          .map(OutboxOp.fromJson)
          .toList();

      if (forceOverwrite) {
        try {
          await backupService.createSnapshot(
            boards: state.boards,
            serverRev: state.serverRev,
            reason: 'before_conflict_override',
          );
        } catch (_) {}
      }

      final assetMap = await assetStorage.listAssetSha256Map();
      final result = await graphNotifier.applySyncPush(
        ops: ops,
        availableServerAssetHashes: assetMap.keys.toSet(),
        forceOverwrite: forceOverwrite,
      );
      return (status: HttpStatus.ok, body: result);
    }

    // GET /sync/pull?sinceRev=<n>
    if (method == 'GET' &&
        segs.length == 2 &&
        segs[0] == 'sync' &&
        segs[1] == 'pull') {
      final sinceRev = int.tryParse(uri.queryParameters['sinceRev'] ?? '0') ?? 0;
      final changedBoards = <Map<String, dynamic>>[];

      for (final b in state.boards) {
        final isFullPull = sinceRev <= 0;
        final changedNodes = isFullPull
            ? b.nodes
            : b.nodes.where((n) => n.rev > sinceRev).toList();
        final changedEdges = isFullPull
            ? b.edges
            : b.edges.where((e) => e.rev > sinceRev).toList();
        final changedFrames = isFullPull
            ? b.frames
            : b.frames.where((f) => f.rev > sinceRev).toList();
        if (isFullPull ||
            b.rev > sinceRev ||
            changedNodes.isNotEmpty ||
            changedEdges.isNotEmpty ||
            changedFrames.isNotEmpty) {
          changedBoards.add(
            b
                .copyWith(
                  nodes: changedNodes,
                  edges: changedEdges,
                  frames: changedFrames,
                )
                .toJson(includeTombstones: true),
          );
        }
      }

      if (deviceId != null) {
        final devices = storage.loadPairedDevices();
        await storage.savePairedDevices([
          for (final d in devices)
            if (d.deviceId == deviceId)
              d.copyWith(lastSyncedRev: state.serverRev)
            else
              d,
        ]);
      }

      return (
        status: HttpStatus.ok,
        body: {
          'serverRev': state.serverRev,
          'boards': changedBoards,
        },
      );
    }

    return (status: HttpStatus.notFound, body: {'error': 'Unknown endpoint'});
  }

  // --- Чанковая загрузка файлов ---

  Future<({int status, Map<String, dynamic> body})> _handleAssetUploadInit(
    String boardId,
    Map<String, dynamic> body,
  ) async {
    final fileName = PathSecurity.sanitizeFileName(
      body['fileName']?.toString() ?? 'file.bin',
    );
    final expectedSha = (body['sha256']?.toString() ?? '').toLowerCase();
    final totalSize = (body['totalSize'] as num?)?.toInt() ?? 0;
    final totalChunks = (body['totalChunks'] as num?)?.toInt() ?? 1;

    final maxBytes = storage.loadBridgeConfig().maxFileSizeMb * 1024 * 1024;
    if (totalSize <= 0 || totalSize > maxBytes || totalChunks <= 0) {
      return (
        status: HttpStatus.badRequest,
        body: {'error': 'File size exceeds limit or invalid'},
      );
    }

    if (expectedSha.isNotEmpty) {
      final existing = await assetStorage.findAssetBySha256(expectedSha);
      if (existing != null) {
        return (
          status: HttpStatus.ok,
          body: {'alreadyExists': true, 'assetName': existing},
        );
      }
    }

    final uploadId = _uuid.v4();
    final partFile = PathSecurity.resolveSafeChild(
      assetStorage.assetsDir,
      '$uploadId.part',
    );
    _pendingUploads[uploadId] = _PendingUpload(
      uploadId: uploadId,
      boardId: boardId,
      fileName: fileName,
      expectedSha256: expectedSha,
      totalSize: totalSize,
      totalChunks: totalChunks,
      partFile: partFile,
    );

    return (
      status: HttpStatus.ok,
      body: {'alreadyExists': false, 'uploadId': uploadId},
    );
  }

  Future<({int status, Map<String, dynamic> body})> _handleAssetUploadChunk(
    String uploadId,
    int chunkIndex,
    Map<String, dynamic> body,
  ) async {
    final up = _pendingUploads[uploadId];
    if (up == null || chunkIndex < 0 || chunkIndex >= up.totalChunks) {
      return (status: HttpStatus.notFound, body: {'error': 'Upload not found'});
    }
    final dataB64 = body['dataBase64']?.toString() ?? '';
    final bytes = base64Decode(dataB64);
    up.chunks[chunkIndex] = Uint8List.fromList(bytes);
    return (
      status: HttpStatus.ok,
      body: {'received': chunkIndex, 'count': up.chunks.length},
    );
  }

  Future<({int status, Map<String, dynamic> body})> _handleAssetUploadCommit(
    String uploadId,
  ) async {
    final up = _pendingUploads.remove(uploadId);
    if (up == null) {
      return (status: HttpStatus.notFound, body: {'error': 'Upload not found'});
    }
    if (up.chunks.length != up.totalChunks) {
      return (
        status: HttpStatus.badRequest,
        body: {'error': 'Missing chunks'},
      );
    }
    final builder = BytesBuilder(copy: false);
    for (var i = 0; i < up.totalChunks; i++) {
      builder.add(up.chunks[i]!);
    }
    final allBytes = builder.takeBytes();
    if (allBytes.length != up.totalSize) {
      return (
        status: HttpStatus.badRequest,
        body: {'error': 'Size mismatch'},
      );
    }

    final saved = await assetStorage.importLocalFileBytes(
      allBytes,
      up.fileName,
      expectedSha256: up.expectedSha256.isNotEmpty ? up.expectedSha256 : null,
    );
    return (
      status: HttpStatus.ok,
      body: {
        'assetName': saved.assetName,
        'sha256': saved.sha256Hex,
        'size': saved.size,
      },
    );
  }

  // --- Утилиты HTTP ---

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest req) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req) {
      builder.add(chunk);
      if (builder.length > maxJsonBodyBytes) {
        throw const _HttpError(
          HttpStatus.requestEntityTooLarge,
          'Payload too large',
        );
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw const _HttpError(HttpStatus.badRequest, 'JSON object expected');
    }
    return decoded;
  }

  void _sendJson(HttpResponse res, int status, Map<String, dynamic> body) {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    unawaited(res.close());
  }
}

class _HttpError implements Exception {
  const _HttpError(this.status, this.message);
  final int status;
  final String message;
}
