import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memonode/models/app_settings.dart';
import 'package:memonode/models/board.dart';
import 'package:memonode/models/sync_models.dart';
import 'package:memonode/providers/storage_provider.dart';
import 'package:memonode/services/demo_graph_generator.dart';
import 'package:memonode/services/storage/asset_storage_service.dart';
import 'package:memonode/services/storage/backup_service.dart';
import 'package:memonode/services/storage/hive_storage_service.dart';
import 'package:memonode/services/sync/secure_key_store.dart';
import 'package:memonode/theme/mind_theme_extension.dart';
import 'package:memonode/widgets/canvas/mind_canvas_screen.dart';

class _MemoryHiveStorage extends HiveStorageService {
  _MemoryHiveStorage({required this.settings});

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
  Future<void> saveActiveBoardId(String boardId) async {
    _activeId = boardId;
  }

  @override
  AppSettings loadSettings() => settings;

  @override
  Future<void> saveSettings(AppSettings s) async {
    settings = s;
  }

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
  test('DemoGraphGenerator creates 60+ nodes and edges and serializes cleanly', () {
    final demo = DemoGraphGenerator.generate();
    expect(demo.nodes.length, greaterThanOrEqualTo(60));
    expect(demo.edges.length, greaterThanOrEqualTo(60));

    final board = MindBoard(
      id: 'test-board',
      title: 'Тестовая доска',
      nodes: demo.nodes,
      edges: demo.edges,
      updatedAt: DateTime.now(),
    );
    final decoded = MindBoard.fromJson(board.toJson());
    expect(decoded.nodes.length, demo.nodes.length);
    expect(decoded.edges.length, demo.edges.length);
  });

  final sizes = <({String name, Size size})>[
    (name: 'portrait phone 360x800', size: const Size(360, 800)),
    (name: 'narrow split-screen 320x500', size: const Size(320, 500)),
    (name: 'landscape 800x360', size: const Size(800, 360)),
    (name: 'tablet 900x1200', size: const Size(900, 1200)),
  ];

  final presets = <({String name, AppSettings settings})>[
    (
      name: 'MD3 default',
      settings: const AppSettings(themePreset: ThemePreset.material3),
    ),
    (
      name: 'Nothing OLED Monochrome',
      settings: const AppSettings(
        themeMode: ThemeMode.dark,
        themePreset: ThemePreset.nothingOled,
        nothingAccent: NothingAccent.monochrome,
        useMonoLabels: true,
      ),
    ),
  ];

  for (final preset in presets) {
    for (final entry in sizes) {
      testWidgets(
        'No overflow on ${entry.name} (${preset.name})',
        (tester) async {
          tester.view.physicalSize = entry.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final storage = _MemoryHiveStorage(settings: preset.settings);
          final assetStorage = AssetStorageService();
          final backupService = BackupService();
          final keyStore = SecureKeyStore(inMemoryOnly: true);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                hiveStorageProvider.overrideWithValue(storage),
                assetStorageProvider.overrideWithValue(assetStorage),
                backupServiceProvider.overrideWithValue(backupService),
                secureKeyStoreProvider.overrideWithValue(keyStore),
              ],
              child: MaterialApp(
                theme: MindThemeBuilder.build(
                  settings: preset.settings,
                  seedColor: preset.settings.seedColor,
                  brightness: Brightness.dark,
                ),
                home: const MindCanvasScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Проверяем открытие бокового меню настроек и отсутствие overflow внутри
          final scaffoldState = tester.state<ScaffoldState>(
            find.byType(Scaffold),
          );
          scaffoldState.openEndDrawer();
          await tester.pumpAndSettle();
          expect(find.text('Настройки и сервисы'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('Deleting frame and deleting node via context menu does not assert', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _MemoryHiveStorage(settings: const AppSettings());
    final assetStorage = AssetStorageService();
    final backupService = BackupService();
    final keyStore = SecureKeyStore(inMemoryOnly: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveStorageProvider.overrideWithValue(storage),
          assetStorageProvider.overrideWithValue(assetStorage),
          backupServiceProvider.overrideWithValue(backupService),
          secureKeyStoreProvider.overrideWithValue(keyStore),
        ],
        child: MaterialApp(
          theme: MindThemeBuilder.build(
            settings: const AppSettings(),
            seedColor: const AppSettings().seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Создаём фрейм через кнопку тулбара (выделенная или обычная)
    await tester.tap(find.byTooltip('Добавить фрейм'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 2. Открываем настройки фрейма и удаляем только рамку
    await tester.tap(find.byTooltip('Настройки фрейма'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить только рамку фрейма'), findsOneWidget);
    await tester.tap(find.text('Удалить только рамку фрейма'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 3. Долгий тап по стартовой ноде и удаление через меню
    await tester.longPress(find.text('Стартовая мысль'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить ноду'), findsOneWidget);
    await tester.tap(find.text('Удалить ноду'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
