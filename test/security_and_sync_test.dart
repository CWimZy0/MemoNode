import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memonode/models/app_settings.dart';
import 'package:memonode/models/board.dart';
import 'package:memonode/models/frame.dart';
import 'package:memonode/models/node.dart';
import 'package:memonode/models/sync_models.dart';
import 'package:memonode/models/tag_and_focus.dart';
import 'package:memonode/providers/graph_provider.dart';
import 'package:memonode/providers/storage_provider.dart';
import 'package:memonode/services/bridge/bridge_service.dart';
import 'package:memonode/services/storage/asset_storage_service.dart';
import 'package:memonode/services/storage/backup_service.dart';
import 'package:memonode/services/storage/hive_storage_service.dart';
import 'package:memonode/services/storage/path_security.dart';
import 'package:memonode/services/sync/lan_crypto.dart';
import 'package:memonode/services/sync/lan_sync_client.dart';
import 'package:memonode/services/sync/pairing_manager.dart';
import 'package:memonode/services/sync/secure_key_store.dart';

class _InMemoryHive extends HiveStorageService {
  final List<MindBoard> _boards = [];
  String? _activeId;
  int _serverRev = 0;
  BridgeConfig _bridgeConfig = const BridgeConfig();
  List<PairedDevice> _paired = [];
  final List<String> _appliedOpIds = [];
  List<OutboxOp> _outbox = [];
  List<SyncConflict> _conflicts = [];
  final List<Map<String, dynamic>> _archive = [];

  @override
  Future<void> init() async {}

  @override
  List<MindBoard> loadBoards({bool includeDeleted = false}) {
    return _boards
        .where((b) => includeDeleted || !b.isDeleted)
        .toList();
  }

  @override
  Future<void> saveBoard(MindBoard board) async {
    _boards.removeWhere((b) => b.id == board.id);
    _boards.add(board);
  }

  @override
  Future<void> saveAllBoards(List<MindBoard> boards) async {
    _boards
      ..clear()
      ..addAll(boards);
  }

  @override
  Future<void> deleteBoard(String boardId) async {
    _boards.removeWhere((b) => b.id == boardId);
  }

  @override
  String? loadActiveBoardId() => _activeId;

  @override
  Future<void> saveActiveBoardId(String boardId) async => _activeId = boardId;

  @override
  AppSettings loadSettings() => const AppSettings();

  @override
  Future<void> saveSettings(AppSettings settings) async {}

  @override
  int loadServerRev() => _serverRev;

  @override
  Future<void> saveServerRev(int rev) async => _serverRev = rev;

  @override
  BridgeConfig loadBridgeConfig() => _bridgeConfig;

  @override
  Future<void> saveBridgeConfig(BridgeConfig config) async =>
      _bridgeConfig = config;

  @override
  List<PairedDevice> loadPairedDevices() => [..._paired];

  @override
  Future<void> savePairedDevices(List<PairedDevice> devices) async =>
      _paired = [...devices];

  @override
  List<String> loadAppliedOpIds() => [..._appliedOpIds];

  @override
  Future<void> recordAppliedOpId(String opId) async => _appliedOpIds.add(opId);

  @override
  List<OutboxOp> loadOutbox() => [..._outbox];

  @override
  Future<void> saveOutbox(List<OutboxOp> ops) async => _outbox = [...ops];

  @override
  List<SyncConflict> loadConflicts() => [..._conflicts];

  @override
  Future<void> saveConflicts(List<SyncConflict> conflicts) async =>
      _conflicts = [...conflicts];

  @override
  Future<void> archiveConflictVersion(Map<String, dynamic> entry) async =>
      _archive.add(entry);
}

void main() {
  group('Security tests', () {
    test('Pairing token & 6-digit code: invalid, expired, reused, 5-attempt lockout', () async {
      final pm = PairingManager();
      final s1 = pm.startPairing(customTtl: const Duration(milliseconds: 20));
      expect(pm.validatePairToken('wrong'), isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(pm.validatePairToken(s1.pairToken), contains('истёк'));

      final s2 = pm.startPairing();
      expect(pm.validatePairToken(s2.pairToken), isNull);
      pm.markConsumed();
      // Повторное использование отклоняется
      expect(pm.validatePairToken(s2.pairToken), isNotNull);

      // 5 неверных попыток 6-значного кода сжигают сессию + cooldown
      pm.startPairing();
      for (var i = 0; i < 4; i++) {
        expect(pm.validateSixDigitCode('000000'), isNotNull);
      }
      expect(pm.validateSixDigitCode('000000'), contains('аннулирован'));
      expect(pm.isInCooldown, isTrue);
      expect(pm.isPairingOpen, isFalse);
    });

    test('AEAD tampered packet and replay packet are rejected', () async {
      final alice = await LanCrypto.generateX25519KeyPair();
      final bob = await LanCrypto.generateX25519KeyPair();
      final nonce = LanCrypto.randomBytes(16);

      final aliceKeys = await LanCrypto.deriveSessionKeys(
        localKeyPair: alice,
        remotePublicKey: await bob.extractPublicKey(),
        serverNonce: nonce,
      );
      final bobKeys = await LanCrypto.deriveSessionKeys(
        localKeyPair: bob,
        remotePublicKey: await alice.extractPublicKey(),
        serverNonce: nonce,
      );

      final env = await LanCrypto.encryptEnvelope(
        key: aliceKeys.clientToServer,
        plaintext: utf8.encode('secret note'),
        deviceId: 'dev1',
        sessionId: 'sess1',
        seq: 1,
      );

      final replayWindow = ReplayWindow();
      final decrypted = await LanCrypto.decryptEnvelope(
        key: bobKeys.clientToServer,
        envelope: env,
        expectedDeviceId: 'dev1',
        expectedSessionId: 'sess1',
        replayWindow: replayWindow,
      );
      expect(utf8.decode(decrypted), 'secret note');

      // Replay отклоняется
      await expectLater(
        () => LanCrypto.decryptEnvelope(
          key: bobKeys.clientToServer,
          envelope: env,
          expectedDeviceId: 'dev1',
          expectedSessionId: 'sess1',
          replayWindow: replayWindow,
        ),
        throwsA(isA<LanCryptoException>()),
      );

      // Tampered ciphertext отклоняется
      final tampered = Map<String, dynamic>.from(env);
      final ct = base64Decode(tampered['ct'] as String);
      ct[0] ^= 0xFF;
      tampered['ct'] = base64Encode(ct);

      final env2 = await LanCrypto.encryptEnvelope(
        key: aliceKeys.clientToServer,
        plaintext: utf8.encode('hello'),
        deviceId: 'dev1',
        sessionId: 'sess1',
        seq: 2,
      );
      final tampered2 = Map<String, dynamic>.from(env2);
      final ct2 = base64Decode(tampered2['ct'] as String);
      ct2[0] ^= 0x01;
      tampered2['ct'] = base64Encode(ct2);

      await expectLater(
        () => LanCrypto.decryptEnvelope(
          key: bobKeys.clientToServer,
          envelope: tampered2,
          expectedDeviceId: 'dev1',
          expectedSessionId: 'sess1',
          replayWindow: replayWindow,
        ),
        throwsA(isA<LanCryptoException>()),
      );
    });

    test('Path traversal, Windows reserved names, Zip Slip & Zip Bomb rejected', () async {
      final tmp = await Directory.systemTemp.createTemp('memonode_sec_');
      addTearDown(() => tmp.delete(recursive: true));

      expect(
        () => PathSecurity.resolveSafeChild(tmp, '../../evil.txt'),
        throwsA(isA<PathSecurityException>()),
      );
      expect(
        () => PathSecurity.resolveSafeChild(tmp, 'CON.txt'),
        throwsA(isA<PathSecurityException>()),
      );
      expect(
        () => PathSecurity.resolveSafeChild(tmp, 'NUL'),
        throwsA(isA<PathSecurityException>()),
      );

      // Zip Slip
      final badZip = Archive()
        ..addFile(ArchiveFile('../outside.txt', 4, [1, 2, 3, 4]));
      expect(
        () => PathSecurity.validateArchive(badZip),
        throwsA(isA<PathSecurityException>()),
      );

      // Zip Bomb (лимит файлов)
      final bomb = Archive();
      for (var i = 0; i < 15; i++) {
        bomb.addFile(ArchiveFile('f$i.txt', 1, [65]));
      }
      expect(
        () => PathSecurity.validateArchive(bomb, maxEntries: 10),
        throwsA(isA<PathSecurityException>()),
      );
    });

    test('MCP rejects bad Host (DNS rebinding) and browser Origin (CSRF)', () async {
      final tmp = await Directory.systemTemp.createTemp('memonode_mcp_');
      addTearDown(() => tmp.delete(recursive: true));

      final hive = _InMemoryHive();
      final assets = AssetStorageService();
      await assets.init(overrideDir: Directory('${tmp.path}/assets'));
      final backups = BackupService();
      await backups.init(overrideDir: Directory('${tmp.path}/backups'));
      final keyStore = SecureKeyStore(inMemoryOnly: true);

      final container = ProviderContainer(
        overrides: [
          hiveStorageProvider.overrideWithValue(hive),
          assetStorageProvider.overrideWithValue(assets),
          backupServiceProvider.overrideWithValue(backups),
          secureKeyStoreProvider.overrideWithValue(keyStore),
        ],
      );
      addTearDown(container.dispose);

      final bridge = BridgeService(
        graphNotifier: container.read(graphProvider.notifier),
        storage: hive,
        assetStorage: assets,
        backupService: backups,
        keyStore: keyStore,
        supportDirOverride: tmp,
      );
      await bridge.startMcpServer(preferredPort: 0);
      addTearDown(bridge.stopMcpServer);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      // 1. Посторонний Origin -> 403
      final reqOrigin = await client.getUrl(
        Uri.http('127.0.0.1:${bridge.mcpPort}', '/health'),
      );
      reqOrigin.headers.set('Authorization', 'Bearer ${bridge.mcpToken}');
      reqOrigin.headers.set('Origin', 'https://evil.example');
      final resOrigin = await reqOrigin.close();
      expect(resOrigin.statusCode, HttpStatus.forbidden);

      // 2. Неверный Host (DNS rebinding) -> 403
      final reqHost = await client.getUrl(
        Uri.http('127.0.0.1:${bridge.mcpPort}', '/health'),
      );
      reqHost.headers.set('Authorization', 'Bearer ${bridge.mcpToken}');
      reqHost.headers.set('Host', 'attacker.com');
      final resHost = await reqHost.close();
      expect(resHost.statusCode, HttpStatus.forbidden);

      // 3. Валидный запрос -> 200
      final reqOk = await client.getUrl(
        Uri.http('127.0.0.1:${bridge.mcpPort}', '/health'),
      );
      reqOk.headers.set('Authorization', 'Bearer ${bridge.mcpToken}');
      final resOk = await reqOk.close();
      expect(resOk.statusCode, HttpStatus.ok);
    });
  });

  group('Data safety & sync tests', () {
    test('Idempotent push, missing asset guard, conflict on edit/delete, clock skew ±2h, backup restore, batch + single undo', () async {
      final tmp = await Directory.systemTemp.createTemp('memonode_sync_');
      addTearDown(() => tmp.delete(recursive: true));

      final hive = _InMemoryHive();
      final assets = AssetStorageService();
      await assets.init(overrideDir: Directory('${tmp.path}/assets'));
      final backups = BackupService();
      await backups.init(overrideDir: Directory('${tmp.path}/backups'));
      final keyStore = SecureKeyStore(inMemoryOnly: true);

      final container = ProviderContainer(
        overrides: [
          hiveStorageProvider.overrideWithValue(hive),
          assetStorageProvider.overrideWithValue(assets),
          backupServiceProvider.overrideWithValue(backups),
          secureKeyStoreProvider.overrideWithValue(keyStore),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(graphProvider.notifier);
      final board = container.read(graphProvider).activeBoard;
      final initialNodeCount = board.activeNodes.length;

      // 1. Batch create_branch + единый Undo
      final batch = notifier.applyBatch(
        boardId: board.id,
        nodesPayload: [
          {'tempId': 't1', 'title': 'Корень ветки', 'content': 'A'},
          {'tempId': 't2', 'title': 'Дочерняя', 'content': 'B'},
        ],
        edgesPayload: [
          {'sourceId': 't1', 'targetId': 't2', 'label': 'следовательно'},
        ],
      );
      expect(batch.createdNodes.length, 2);
      expect(batch.createdEdges.length, 1);
      expect(
        container.read(graphProvider).activeBoard.activeNodes.length,
        initialNodeCount + 2,
      );

      notifier.undo();
      expect(
        container.read(graphProvider).activeBoard.activeNodes.length,
        initialNodeCount,
      );

      // 2. Идемпотентный sync/push + сдвиг часов клиента на -2 часа
      final skewedTime = DateTime.now().toUtc().subtract(const Duration(hours: 2));
      final op1 = OutboxOp(
        opId: 'op-idem-1',
        boardId: board.id,
        entityType: 'node',
        entityId: 'node-sync-1',
        opType: 'upsert',
        baseRev: 0,
        payload: MindNode(
          id: 'node-sync-1',
          title: 'С телефона',
          content: 'Текст 1',
          x: 12000,
          y: 12000,
          createdAt: skewedTime,
          updatedAt: skewedTime,
        ).toJson(),
        clientUpdatedAtUtc: skewedTime,
      );

      final r1 = await notifier.applySyncPush(
        ops: [op1],
        availableServerAssetHashes: const {},
      );
      expect((r1['ackedOpIds'] as List), contains('op-idem-1'));
      final countAfterFirst =
          container.read(graphProvider).activeBoard.activeNodes.length;

      // Повтор с тем же opId не дублирует ноду
      final r2 = await notifier.applySyncPush(
        ops: [op1],
        availableServerAssetHashes: const {},
      );
      expect((r2['ackedOpIds'] as List), contains('op-idem-1'));
      expect(
        container.read(graphProvider).activeBoard.activeNodes.length,
        countAfterFirst,
      );

      // 3. Проверка отсутствующего ассета (не коммитит битую ноду)
      final fileBytes = utf8.encode('binary-file-content');
      final fileHash = sha256.convert(fileBytes).toString();
      final opMissing = OutboxOp(
        opId: 'op-missing-asset',
        boardId: board.id,
        entityType: 'node',
        entityId: 'node-with-file',
        opType: 'upsert',
        baseRev: 0,
        payload: MindNode(
          id: 'node-with-file',
          title: 'С файлом',
          content: '',
          x: 12100,
          y: 12100,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ).toJson(),
        requiredAssetHashes: [fileHash],
        clientUpdatedAtUtc: DateTime.now().toUtc(),
      );
      final rMissing = await notifier.applySyncPush(
        ops: [opMissing],
        availableServerAssetHashes: const {},
      );
      expect((rMissing['missingAssets'] as List), contains(fileHash));
      expect((rMissing['ackedOpIds'] as List), isEmpty);

      // После загрузки ассета операция успешно применяется
      final rResolved = await notifier.applySyncPush(
        ops: [opMissing],
        availableServerAssetHashes: {fileHash},
      );
      expect((rResolved['ackedOpIds'] as List), contains('op-missing-asset'));

      // 4. Конфликт «правка против удаления» (со сдвигом часов +2ч, но старым baseRev)
      final existingNode = container
          .read(graphProvider)
          .activeBoard
          .activeNodes
          .firstWhere((n) => n.id == 'node-sync-1');
      final oldRev = existingNode.rev;

      // Сервер удаляет ноду
      notifier.deleteNodeById(existingNode.id, boardId: board.id);

      // Клиент с часами +2ч присылает правку поверх oldRev
      final opConflict = OutboxOp(
        opId: 'op-conflict-del-edit',
        boardId: board.id,
        entityType: 'node',
        entityId: existingNode.id,
        opType: 'upsert',
        baseRev: oldRev,
        payload: existingNode
            .copyWith(title: 'Отредактировано на телефоне')
            .toJson(),
        clientUpdatedAtUtc: DateTime.now().toUtc().add(const Duration(hours: 2)),
      );
      final rConflict = await notifier.applySyncPush(
        ops: [opConflict],
        availableServerAssetHashes: const {},
      );
      final conflicts = rConflict['conflicts'] as List;
      expect(conflicts.length, 1);
      expect(conflicts.first['reason'], 'edit_vs_delete');

      // 5. Бэкап и восстановление
      final snap = await backups.createSnapshot(
        boards: container.read(graphProvider).boards,
        serverRev: container.read(graphProvider).serverRev,
        reason: 'test_backup',
      );
      final savedTitle = container.read(graphProvider).activeBoard.title;
      await notifier.renameBoard(board.id, 'Изменённое имя');
      expect(container.read(graphProvider).activeBoard.title, 'Изменённое имя');

      await notifier.restoreFromBackup(snap.fileName);
      expect(container.read(graphProvider).activeBoard.title, savedTitle);

      // 6. Сквозной тест зашифрованного LAN спаривания + RPC
      final bridge = BridgeService(
        graphNotifier: notifier,
        storage: hive,
        assetStorage: assets,
        backupService: backups,
        keyStore: keyStore,
        supportDirOverride: tmp,
      );
      await bridge.startLanServer(preferredPort: 0);
      addTearDown(bridge.stopLanServer);

      final pairing = bridge.pairingManager.startPairing();
      final clientKeyStore = SecureKeyStore(inMemoryOnly: true);
      final lanClient = LanSyncClient(
        storage: hive,
        assetStorage: assets,
        backupService: backups,
        keyStore: clientKeyStore,
      );

      final paired = await lanClient.pairWithQrJson(
        qr: {
          'v': 1,
          'serverId': bridge.serverId,
          'name': 'TestPC',
          'pub': bridge.serverPubKeyB64,
          'ips': ['127.0.0.1'],
          'port': bridge.lanPort,
          'pair': pairing.pairToken,
        },
        deviceId: 'phone-test-1',
        deviceName: 'Nothing Phone',
      );
      expect(paired.serverId, bridge.serverId);

      final session = await lanClient.openSession(
        host: '127.0.0.1',
        port: bridge.lanPort!,
        deviceId: 'phone-test-1',
        expectedServerPubB64: bridge.serverPubKeyB64!,
      );
      final manifest = await lanClient.encryptedRpc(
        session: session,
        method: 'GET',
        path: '/sync/manifest',
      );
      expect(manifest.status, HttpStatus.ok);
      expect(manifest.body['serverRev'], isA<int>());
    });

    test('v0.2.0: #tags parser, branch focus BFS, frame wrap/collapse/undo & sync push', () async {
      final tmp = await Directory.systemTemp.createTemp('memonode_frames_');
      addTearDown(() => tmp.delete(recursive: true));

      final hive = _InMemoryHive();
      final assets = AssetStorageService();
      await assets.init(overrideDir: Directory('${tmp.path}/assets'));
      final backups = BackupService();
      await backups.init(overrideDir: Directory('${tmp.path}/backups'));
      final keyStore = SecureKeyStore(inMemoryOnly: true);

      final container = ProviderContainer(
        overrides: [
          hiveStorageProvider.overrideWithValue(hive),
          assetStorageProvider.overrideWithValue(assets),
          backupServiceProvider.overrideWithValue(backups),
          secureKeyStoreProvider.overrideWithValue(keyStore),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(graphProvider.notifier);

      // 1. Парсинг #тегов (кириллица + латиница, игнор #anchor внутри markdown-ссылки)
      final nRoot = notifier.addNode(
        x: 12000,
        y: 12000,
        title: 'Корень #Архитектура',
        content: 'См. [док](https://example.com/page#ignoredAnchor) и #ux_2',
      );
      final nMid = notifier.addNode(
        x: 12400,
        y: 12000,
        title: 'Середина',
        content: 'Детали #ux_2',
      );
      final nLeaf = notifier.addNode(
        x: 12800,
        y: 12000,
        title: 'Лист',
        content: 'Вывод #итог',
      );
      final nUnrelated = notifier.addNode(
        x: 12000,
        y: 12500,
        title: 'Отдельная мысль',
        content: 'Вне цепочки',
      );

      final extracted = TagAndFocusUtils.extractNodeTags(nRoot);
      expect(extracted, containsAll(['архитектура', 'ux_2']));
      expect(extracted.contains('ignoredanchor'), isFalse);

      // 2. Обход графа для режима фокуса ветки (предки + потомки)
      notifier.addEdge(
        sourceId: nRoot.id,
        sourcePort: PortSide.right,
        targetId: nMid.id,
        targetPort: PortSide.left,
      );
      notifier.addEdge(
        sourceId: nMid.id,
        sourcePort: PortSide.right,
        targetId: nLeaf.id,
        targetPort: PortSide.left,
      );

      final boardAfterEdges = container.read(graphProvider).activeBoard;
      final branch = TagAndFocusUtils.computeBranchFocus(
        focusNodeId: nMid.id,
        activeNodes: boardAfterEdges.activeNodes,
        activeEdges: boardAfterEdges.activeEdges,
      );
      expect(branch.nodeIds, containsAll([nRoot.id, nMid.id, nLeaf.id]));
      expect(branch.nodeIds.contains(nUnrelated.id), isFalse);
      expect(branch.edgeIds.length, 2);

      // 3. Оборачивание выделенных нод во фрейм + сворачивание в супер-ноду + Undo
      notifier.setSelection({nRoot.id, nMid.id});
      final frame = notifier.addFrame(
        title: 'Ядро системы',
        accent: FrameAccent.secondary,
      );
      var curBoard = container.read(graphProvider).activeBoard;
      expect(curBoard.activeFrames.length, 1);
      expect(
        curBoard.activeNodes.firstWhere((n) => n.id == nRoot.id).frameId,
        frame.id,
      );
      expect(
        curBoard.activeNodes.firstWhere((n) => n.id == nMid.id).frameId,
        frame.id,
      );

      notifier.toggleCollapseFrame(frame.id);
      curBoard = container.read(graphProvider).activeBoard;
      expect(curBoard.activeFrames.first.isCollapsed, isTrue);

      notifier.undo(); // отмена сворачивания
      expect(
        container.read(graphProvider).activeBoard.activeFrames.first.isCollapsed,
        isFalse,
      );

      // 4. Синхронизация frame через applySyncPush
      final frameSyncOp = OutboxOp(
        opId: 'op-frame-sync-1',
        boardId: curBoard.id,
        entityType: 'frame',
        entityId: 'remote-frame-1',
        opType: 'upsert',
        baseRev: 0,
        payload: MindFrame(
          id: 'remote-frame-1',
          title: 'Фрейм с телефона',
          x: 13000,
          y: 13000,
          isCollapsed: true,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ).toJson(),
        clientUpdatedAtUtc: DateTime.now().toUtc(),
      );
      final pushRes = await notifier.applySyncPush(
        ops: [frameSyncOp],
        availableServerAssetHashes: const {},
      );
      expect(pushRes['ackedOpIds'], contains('op-frame-sync-1'));
      expect(
        container
            .read(graphProvider)
            .activeBoard
            .activeFrames
            .any((f) => f.id == 'remote-frame-1' && f.isCollapsed),
        isTrue,
      );
    });
  });
}
