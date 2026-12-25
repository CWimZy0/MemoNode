import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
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
      settings: const AppSettings(
        themePreset: ThemePreset.material3,
        onboardingCompletedV1: true,
      ),
    ),
    (
      name: 'Nothing Amoled Monochrome',
      settings: const AppSettings(
        appearance: AppThemeAppearance.amoled,
        themePreset: ThemePreset.nothing,
        nothingAccent: NothingAccent.monochrome,
        useMonoLabels: true,
        onboardingCompletedV1: true,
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

    final storage = _MemoryHiveStorage(
      settings: const AppSettings(onboardingCompletedV1: true),
    );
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

  testWidgets('Desktop layout 1280x720: dock, collapsible search, breakpoint & no overflow', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _MemoryHiveStorage(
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
            settings: const AppSettings(),
            seedColor: const AppSettings().seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Свёрнутый поиск и процент зума в левом доке
    expect(find.text('100%'), findsOneWidget);

    // Раскрываем поиск кликом по кнопке лупы (44x44)
    await tester.tap(find.byIcon(Symbols.search_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Стартовая');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Сужаем окно ниже breakpoint (< 600) и возвращаем обратно
    tester.view.physicalSize = const Size(480, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop mouse navigation, RMB menu, camera buttons and inline edit stability', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _MemoryHiveStorage(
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
            settings: const AppSettings(),
            seedColor: const AppSettings().seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Кнопки камеры (приближение, сброс, fit-to-screen) не вызывают ошибок и не теряют 100%
    final initialNodeCenter = tester.getCenter(find.text('Стартовая мысль'));
    await tester.tap(find.byIcon(Symbols.zoom_in_rounded));
    await tester.pumpAndSettle();
    expect(find.text('120%'), findsOneWidget);
    final zoomedInCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((zoomedInCenter - initialNodeCenter).distance, lessThan(40.0));

    await tester.tap(find.text('120%'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    final resetCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((resetCenter - initialNodeCenter).distance, lessThan(2.0));

    // Ctrl + Scroll зум к курсору (курсор на центре ноды)
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(resetCenter));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final ctrlZoomCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((ctrlZoomCenter - resetCenter).distance, lessThan(2.0));

    // Сброс обратно на 100%
    await tester.tap(find.text('120%'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    // Ctrl + Scroll ВНИЗ (отдаление ниже 100%) к курсору на центре ноды
    await tester.sendEventToBinding(pointer.hover(resetCenter));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('70%'), findsOneWidget);
    final zoomedOutCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((zoomedOutCenter - resetCenter).distance, lessThan(4.0));
    expect((zoomedOutCenter - resetCenter).distance, lessThan(4.0));

    // Сброс обратно на 100%
    await tester.tap(find.byIcon(Symbols.fit_screen_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('%'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    // Колесо мыши над холстом: обычный Scroll панит, а ПКМ открывает контекстное меню
    final beforeScrollCenter = tester.getCenter(find.text('Стартовая мысль'));
    await tester.sendEventToBinding(pointer.hover(const Offset(640, 360)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 60)));
    await tester.pumpAndSettle();
    final afterScrollCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((afterScrollCenter.dy - (beforeScrollCenter.dy - 60)).abs(), lessThan(2.0));
    expect((afterScrollCenter.dx - beforeScrollCenter.dx).abs(), lessThan(1.0));
    expect(tester.takeException(), isNull);

    // ПКМ на пустом холсте -> меню с "Создать ноду здесь"
    final rmbPointer = TestPointer(2, PointerDeviceKind.mouse, kSecondaryMouseButton);
    await tester.sendEventToBinding(rmbPointer.down(const Offset(300, 200), buttons: kSecondaryMouseButton));
    await tester.sendEventToBinding(rmbPointer.up());
    await tester.pumpAndSettle();
    expect(find.text('Создать ноду здесь'), findsOneWidget);

    // Повторный ПКМ в другой точке переоткрывает меню
    await tester.sendEventToBinding(rmbPointer.down(const Offset(900, 200), buttons: kSecondaryMouseButton));
    await tester.sendEventToBinding(rmbPointer.up());
    await tester.pumpAndSettle();
    expect(find.text('Создать ноду здесь'), findsOneWidget);

    // Вход и выход из inline-редактирования ноды не сдвигают камеру
    final beforeEditCenter = tester.getCenter(find.text('Стартовая мысль'));
    await tester.tap(find.byTooltip('Редактировать').first);
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsOneWidget);
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsNothing);
    final afterEditCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((afterEditCenter - beforeEditCenter).distance, lessThan(20.0));

    // Выход из редактирования кликом мимо по пустому холсту не сдвигает камеру
    await tester.tap(find.byTooltip('Редактировать').first);
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsOneWidget);
    await tester.tapAt(const Offset(200, 200));
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsNothing);
    final afterTapOutsideCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((afterTapOutsideCenter - beforeEditCenter).distance, lessThan(20.0));

    // Fit to screen не уносит камеру
    await tester.tap(find.byIcon(Symbols.fit_screen_rounded));
    await tester.pumpAndSettle();
    final afterFitCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect(afterFitCenter.dx, inInclusiveRange(100.0, 1200.0));
    expect(afterFitCenter.dy, inInclusiveRange(80.0, 650.0));
    expect(tester.takeException(), isNull);
  });

  test('Dark and Amoled themes produce distinct surfaces and migrate legacy settings', () {
    const darkMd3 = AppSettings(
      appearance: AppThemeAppearance.dark,
      themePreset: ThemePreset.material3,
    );
    const amoledMd3 = AppSettings(
      appearance: AppThemeAppearance.amoled,
      themePreset: ThemePreset.material3,
    );
    const darkNothing = AppSettings(
      appearance: AppThemeAppearance.dark,
      themePreset: ThemePreset.nothing,
    );
    const amoledNothing = AppSettings(
      appearance: AppThemeAppearance.amoled,
      themePreset: ThemePreset.nothing,
    );

    final darkTheme = MindThemeBuilder.build(
      settings: darkMd3,
      seedColor: darkMd3.seedColor,
      brightness: Brightness.dark,
    );
    final amoledTheme = MindThemeBuilder.build(
      settings: amoledMd3,
      seedColor: amoledMd3.seedColor,
      brightness: Brightness.dark,
    );
    final darkNothingTheme = MindThemeBuilder.build(
      settings: darkNothing,
      seedColor: darkNothing.seedColor,
      brightness: Brightness.dark,
    );
    final amoledNothingTheme = MindThemeBuilder.build(
      settings: amoledNothing,
      seedColor: amoledNothing.seedColor,
      brightness: Brightness.dark,
    );

    expect(darkTheme.colorScheme.surface, isNot(const Color(0xFF000000)));
    expect(darkNothingTheme.colorScheme.surface, isNot(const Color(0xFF000000)));
    expect(amoledTheme.colorScheme.surface, const Color(0xFF000000));
    expect(amoledTheme.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(amoledNothingTheme.colorScheme.surface, const Color(0xFF000000));
    expect(amoledNothingTheme.scaffoldBackgroundColor, const Color(0xFF000000));

    final migratedLegacy = AppSettings.fromJson({
      'themeMode': 'dark',
      'themePreset': 'nothingOled',
    });
    expect(migratedLegacy.appearance, AppThemeAppearance.amoled);
    expect(migratedLegacy.themePreset, ThemePreset.nothing);

    final migratedOledName = AppSettings.fromJson({
      'appearance': 'oled',
    });
    expect(migratedOledName.appearance, AppThemeAppearance.amoled);
  });

  testWidgets('Switching Светлая / Тёмная / Amoled in endDrawer saves and has no overflow', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _MemoryHiveStorage(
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
            settings: const AppSettings(),
            seedColor: const AppSettings().seedColor,
            brightness: Brightness.dark,
          ),
          home: const MindCanvasScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffoldState.openEndDrawer();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Светлая'));
    await tester.pumpAndSettle();
    expect(storage.settings.appearance, AppThemeAppearance.light);

    await tester.tap(find.text('Тёмная'));
    await tester.pumpAndSettle();
    expect(storage.settings.appearance, AppThemeAppearance.dark);

    await tester.tap(find.text('Amoled'));
    await tester.pumpAndSettle();
    expect(storage.settings.appearance, AppThemeAppearance.amoled);
    expect(tester.takeException(), isNull);
  });
}
