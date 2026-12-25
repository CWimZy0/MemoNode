import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:memonode/models/app_settings.dart';
import 'package:memonode/models/attachment.dart';
import 'package:memonode/models/board.dart';
import 'package:memonode/models/edge.dart';
import 'package:memonode/models/frame.dart';
import 'package:memonode/models/node.dart';
import 'package:memonode/models/sync_models.dart';
import 'package:memonode/providers/storage_provider.dart';
import 'package:memonode/services/storage/asset_storage_service.dart';
import 'package:memonode/services/storage/backup_service.dart';
import 'package:memonode/services/storage/board_export_service.dart';
import 'package:memonode/services/storage/hive_storage_service.dart';
import 'package:memonode/services/sync/secure_key_store.dart';
import 'package:memonode/theme/mind_theme_extension.dart';
import 'package:memonode/widgets/canvas/mind_canvas_screen.dart';

class _FeaturesMemoryStorage extends HiveStorageService {
  _FeaturesMemoryStorage({
    required this.settings,
    List<MindBoard>? boards,
  }) {
    if (boards != null) {
      _boards.addAll(boards);
      if (boards.isNotEmpty) {
        _activeId = boards.first.id;
      }
    }
  }

  final List<MindBoard> _boards = [];
  String? _activeId;
  AppSettings settings;
  int _rev = 0;
  BridgeConfig _bridgeConfig = const BridgeConfig();

  @override
  Future<void> init() async {}

  @override
  List<MindBoard> loadBoards({bool includeDeleted = false}) =>
      _boards.where((b) => includeDeleted || !b.isDeleted).toList();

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
  AppSettings loadSettings() => settings;

  @override
  Future<void> saveSettings(AppSettings s) async => settings = s;

  @override
  int loadServerRev() => _rev;

  @override
  Future<void> saveServerRev(int rev) async => _rev = rev;

  @override
  BridgeConfig loadBridgeConfig() => _bridgeConfig;

  @override
  Future<void> saveBridgeConfig(BridgeConfig config) async =>
      _bridgeConfig = config;

  @override
  List<PairedDevice> loadPairedDevices() => const [];

  @override
  Future<void> savePairedDevices(List<PairedDevice> devices) async {}

  @override
  List<String> loadAppliedOpIds() => const [];

  @override
  Future<void> recordAppliedOpId(String opId) async {}

  @override
  List<OutboxOp> loadOutbox() => const [];

  @override
  Future<void> saveOutbox(List<OutboxOp> ops) async {}

  @override
  List<SyncConflict> loadConflicts() => const [];

  @override
  Future<void> saveConflicts(List<SyncConflict> conflicts) async {}

  @override
  Future<void> archiveConflictVersion(Map<String, dynamic> entry) async {}
}

void main() {
  test('New model fields (NodeKind, isLocked, portal, EdgeStyle, Frame.isLocked) serialize cleanly', () {
    final now = DateTime.now().toUtc();
    final imgNode = MindNode(
      id: 'n1',
      title: 'Референс',
      content: '',
      x: 100,
      y: 200,
      width: 420,
      kind: NodeKind.image,
      isLocked: true,
      attachments: const [
        NodeAttachment(
          id: 'a1',
          type: AttachmentType.file,
          label: 'ref.png',
          target: 'abcd1234_ref.png',
          isImage: true,
          showAsButton: false,
        ),
      ],
      createdAt: now,
      updatedAt: now,
    );
    final decodedImg = MindNode.fromJson(imgNode.toJson());
    expect(decodedImg.kind, NodeKind.image);
    expect(decodedImg.isImageNode, isTrue);
    expect(decodedImg.isLocked, isTrue);
    expect(decodedImg.width, 420);

    final portalNode = MindNode(
      id: 'n2',
      title: 'Архитектура',
      content: '',
      x: 300,
      y: 200,
      kind: NodeKind.portal,
      linkedBoardId: 'board-2',
      createdAt: now,
      updatedAt: now,
    );
    final decodedPortal = MindNode.fromJson(portalNode.toJson());
    expect(decodedPortal.isPortalNode, isTrue);
    expect(decodedPortal.linkedBoardId, 'board-2');

    const edge = MindEdge(
      id: 'e1',
      sourceId: 'n1',
      sourcePort: PortSide.right,
      targetId: 'n2',
      targetPort: PortSide.left,
      label: 'гипотеза',
      lineStyle: EdgeLineStyle.dashed,
      arrowMode: EdgeArrowMode.bidirectional,
    );
    final decodedEdge = MindEdge.fromJson(edge.toJson());
    expect(decodedEdge.lineStyle, EdgeLineStyle.dashed);
    expect(decodedEdge.arrowMode, EdgeArrowMode.bidirectional);

    final frame = MindFrame(
      id: 'f1',
      title: 'Закреплённый фрейм',
      x: 0,
      y: 0,
      isLocked: true,
      createdAt: now,
      updatedAt: now,
    );
    final decodedFrame = MindFrame.fromJson(frame.toJson());
    expect(decodedFrame.isLocked, isTrue);
  });

  test('BoardExportService.buildMarkdown handles frames, edges, and cycles safely', () {
    final now = DateTime.now().toUtc();
    final board = MindBoard(
      id: 'b1',
      title: 'План релиза',
      frames: [
        MindFrame(
          id: 'f1',
          title: 'Идеи',
          x: 0,
          y: 0,
          createdAt: now,
          updatedAt: now,
        ),
      ],
      nodes: [
        MindNode(
          id: 'n1',
          title: 'Корень',
          content: '- [ ] Сделать экспорт',
          x: 10,
          y: 10,
          frameId: 'f1',
          createdAt: now,
          updatedAt: now,
        ),
        MindNode(
          id: 'n2',
          title: 'Дочерняя',
          content: 'Детали',
          x: 300,
          y: 10,
          frameId: 'f1',
          createdAt: now,
          updatedAt: now,
        ),
      ],
      edges: const [
        MindEdge(
          id: 'e1',
          sourceId: 'n1',
          sourcePort: PortSide.right,
          targetId: 'n2',
          targetPort: PortSide.left,
          label: 'шаг',
        ),
        MindEdge(
          id: 'e2',
          sourceId: 'n2',
          sourcePort: PortSide.left,
          targetId: 'n1',
          targetPort: PortSide.right,
          label: 'обратно',
        ),
      ],
      updatedAt: now,
    );

    final md = BoardExportService.buildMarkdown(board);
    expect(md, contains('# План релиза'));
    expect(md, contains('## Фрейм: Идеи'));
    expect(md, contains('**Корень**'));
    expect(md, contains('**Дочерняя**'));
    expect(md, contains('уже описано выше'));
  });

  testWidgets('Mobile multi-select and bulk delete button removes multiple nodes with Undo', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now().toUtc();
    final board = MindBoard(
      id: 'b-mobile',
      title: 'Мобильная доска',
      nodes: [
        MindNode(
          id: 'n1',
          title: 'Первая нода',
          content: '',
          x: 12360,
          y: 12300,
          createdAt: now,
          updatedAt: now,
        ),
        MindNode(
          id: 'n2',
          title: 'Вторая нода',
          content: '',
          x: 12360,
          y: 12520,
          createdAt: now,
          updatedAt: now,
        ),
      ],
      edges: const [],
      updatedAt: now,
    );

    final storage = _FeaturesMemoryStorage(
      settings: const AppSettings(onboardingCompletedV1: true),
      boards: [board],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveStorageProvider.overrideWithValue(storage),
          assetStorageProvider.overrideWithValue(AssetStorageService()),
          backupServiceProvider.overrideWithValue(BackupService()),
          secureKeyStoreProvider.overrideWithValue(
            SecureKeyStore(inMemoryOnly: true),
          ),
        ],
        child: MaterialApp(
          theme: MindThemeBuilder.build(
            settings: storage.settings,
            seedColor: storage.settings.seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Включаем мультивыделение в нижнем доке
    await tester.tap(find.byTooltip('Выделить несколько нод'));
    await tester.pumpAndSettle();

    // Выделяем обе ноды
    await tester.tap(find.text('Первая нода'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вторая нода'));
    await tester.pumpAndSettle();

    // Появилась кнопка массового удаления с количеством 2
    final bulkDelete = find.byTooltip('Удалить выбранные ноды (2)');
    expect(bulkDelete, findsOneWidget);

    await tester.tap(bulkDelete);
    await tester.pumpAndSettle();

    expect(find.text('Первая нода'), findsNothing);
    expect(find.text('Вторая нода'), findsNothing);
    expect(find.text('Удалено нод: 2'), findsOneWidget);

    // Отменяем массовое удаление одним нажатием
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(find.text('Первая нода'), findsOneWidget);
    expect(find.text('Вторая нода'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop Command Palette opens on Ctrl+K and switches themes', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _FeaturesMemoryStorage(
      settings: const AppSettings(onboardingCompletedV1: true),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveStorageProvider.overrideWithValue(storage),
          assetStorageProvider.overrideWithValue(AssetStorageService()),
          backupServiceProvider.overrideWithValue(BackupService()),
          secureKeyStoreProvider.overrideWithValue(
            SecureKeyStore(inMemoryOnly: true),
          ),
        ],
        child: MaterialApp(
          theme: MindThemeBuilder.build(
            settings: storage.settings,
            seedColor: storage.settings.seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Открываем палитру через Ctrl+K
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('Создать ноду'), findsOneWidget);
    expect(find.byIcon(Symbols.add_photo_alternate_rounded), findsWidgets);

    // Фильтруем по "Amoled" и применяем
    await tester.enterText(find.byType(TextField).last, 'Amoled');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тема: Amoled (#000000)'));
    await tester.pumpAndSettle();

    expect(storage.settings.appearance, AppThemeAppearance.amoled);
    expect(tester.takeException(), isNull);
  });
}
