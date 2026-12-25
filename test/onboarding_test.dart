import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memonode/models/app_settings.dart';
import 'package:memonode/models/board.dart';
import 'package:memonode/models/sync_models.dart';
import 'package:memonode/providers/storage_provider.dart';
import 'package:memonode/services/storage/asset_storage_service.dart';
import 'package:memonode/services/storage/backup_service.dart';
import 'package:memonode/services/storage/hive_storage_service.dart';
import 'package:memonode/services/sync/secure_key_store.dart';
import 'package:memonode/theme/mind_theme_extension.dart';
import 'package:memonode/widgets/canvas/desktop_search_panel.dart';
import 'package:memonode/widgets/canvas/mind_canvas_screen.dart';
import 'package:memonode/widgets/onboarding/onboarding_step.dart';

class _OnboardingMemoryStorage extends HiveStorageService {
  _OnboardingMemoryStorage({
    required this.settings,
    List<MindBoard>? initialBoards,
  }) {
    if (initialBoards != null) {
      _boards.addAll(initialBoards);
      if (initialBoards.isNotEmpty) {
        _activeId = initialBoards.first.id;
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

Widget _buildTestApp({
  required _OnboardingMemoryStorage storage,
  Brightness brightness = Brightness.dark,
}) {
  return ProviderScope(
    key: UniqueKey(),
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
        brightness: brightness,
      ),
      home: const MindCanvasScreen(),
    ),
  );
}

void main() {
  test('AppSettings persists onboardingCompletedV1 flag safely', () {
    const defaults = AppSettings();
    expect(defaults.onboardingCompletedV1, isFalse);

    final completed = defaults.copyWith(onboardingCompletedV1: true);
    expect(completed.onboardingCompletedV1, isTrue);

    final decoded = AppSettings.fromJson(completed.toJson());
    expect(decoded.onboardingCompletedV1, isTrue);

    final legacyDecoded = AppSettings.fromJson({'appearance': 'dark'});
    expect(legacyDecoded.onboardingCompletedV1, isFalse);
  });

  test('Desktop and Mobile onboarding steps are properly separated', () {
    final desktopSteps = buildOnboardingSteps(OnboardingPlatformMode.desktop);
    final mobileSteps = buildOnboardingSteps(OnboardingPlatformMode.mobile);

    expect(desktopSteps.length, greaterThanOrEqualTo(10));
    expect(mobileSteps.length, greaterThanOrEqualTo(7));
    expect(desktopSteps.first.isWelcome, isTrue);
    expect(desktopSteps.last.isFinal, isTrue);
    expect(mobileSteps.first.isWelcome, isTrue);
    expect(mobileSteps.last.isFinal, isTrue);

    final desktopAllText = desktopSteps
        .expand((s) => [
              s.title,
              if (s.lead != null) s.lead!,
              ...s.bullets,
              ...s.shortcuts.map((k) => '${k.keys} ${k.description}'),
            ])
        .join(' ');
    final mobileAllText = mobileSteps
        .expand((s) => [
              s.title,
              if (s.lead != null) s.lead!,
              ...s.bullets,
              ...s.shortcuts.map((k) => '${k.keys} ${k.description}'),
            ])
        .join(' ');

    // Десктоп не упоминает мобильные щипки пальцами
    expect(desktopAllText.contains('два пальца'), isFalse);
    expect(desktopAllText.contains('Ctrl + Scroll'), isTrue);
    expect(desktopAllText.contains('Alt + Click'), isTrue);

    // Мобильный не упоминает десктопные Ctrl+Scroll / ПКМ / Alt+Click
    expect(mobileAllText.contains('Ctrl + Scroll'), isFalse);
    expect(mobileAllText.contains('Alt + Click'), isFalse);
    expect(mobileAllText.contains('ПКМ'), isFalse);
    expect(mobileAllText.contains('два пальца'), isTrue);
  });

  testWidgets('First launch shows onboarding, skip saves flag and shows SnackBar', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _OnboardingMemoryStorage(settings: const AppSettings());
    await tester.pumpWidget(_buildTestApp(storage: storage));
    await tester.pumpAndSettle();

    expect(find.text('Начать обзор'), findsOneWidget);
    expect(find.text('Пропустить'), findsOneWidget);

    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();

    expect(find.text('Начать обзор'), findsNothing);
    expect(storage.settings.onboardingCompletedV1, isTrue);
    expect(
      find.text('Гайд пропущен — его можно снова открыть в Настройках'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Full desktop walkthrough completes, blocks canvas input while open, and keeps camera intact', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _OnboardingMemoryStorage(settings: const AppSettings());
    await tester.pumpWidget(_buildTestApp(storage: storage));
    await tester.pumpAndSettle();

    final beforeNodeCenter = tester.getCenter(find.text('Стартовая мысль'));

    // Пока гайд открыт: скролл, ПКМ и Ctrl+F не трогают холст
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(640, 360)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    final rmb = TestPointer(2, PointerDeviceKind.mouse, kSecondaryMouseButton);
    await tester.sendEventToBinding(
      rmb.down(const Offset(300, 200), buttons: kSecondaryMouseButton),
    );
    await tester.sendEventToBinding(rmb.up());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('Создать ноду здесь'), findsNothing);
    expect(
      tester.getSize(find.byType(DesktopCollapsibleSearch)).width,
      lessThan(80.0),
    );
    final duringNodeCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((duringNodeCenter - beforeNodeCenter).distance, lessThan(1.0));

    // Проходим весь гайд до конца
    await tester.tap(find.text('Начать обзор'));
    await tester.pumpAndSettle();

    final desktopSteps = buildOnboardingSteps(OnboardingPlatformMode.desktop);
    for (var i = 1; i < desktopSteps.length - 1; i++) {
      expect(find.text('Далее'), findsOneWidget);
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    expect(find.text('Начать работу'), findsOneWidget);
    await tester.tap(find.text('Начать работу'));
    await tester.pumpAndSettle();

    expect(find.text('Начать работу'), findsNothing);
    expect(storage.settings.onboardingCompletedV1, isTrue);
    expect(
      find.text('Гайд пропущен — его можно снова открыть в Настройках'),
      findsNothing,
    );

    final afterNodeCenter = tester.getCenter(find.text('Стартовая мысль'));
    expect((afterNodeCenter - beforeNodeCenter).distance, lessThan(1.0));

    // После закрытия горячая клавиша Ctrl+F снова работает
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(DesktopCollapsibleSearch)).width,
      greaterThan(200.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Replay from SettingsEndDrawer works on empty board and survives breakpoint resize', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final emptyBoard = MindBoard(
      id: 'empty-board',
      title: 'Пустая доска',
      nodes: const [],
      edges: const [],
      frames: const [],
      updatedAt: DateTime.now().toUtc(),
    );
    final storage = _OnboardingMemoryStorage(
      settings: const AppSettings(onboardingCompletedV1: true),
      initialBoards: [emptyBoard],
    );

    await tester.pumpWidget(_buildTestApp(storage: storage));
    await tester.pumpAndSettle();

    // Гайд не открылся сам, т.к. флаг уже true
    expect(find.text('Начать обзор'), findsNothing);

    // Открываем endDrawer и запускаем гайд заново
    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffoldState.openEndDrawer();
    await tester.pumpAndSettle();

    final replayTile = find.text('Пройти гайд заново');
    final drawerScrollable = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      replayTile,
      200,
      scrollable: drawerScrollable,
    );
    await tester.tap(replayTile);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Начать обзор'), findsOneWidget);
    await tester.tap(find.text('Начать обзор'));
    await tester.pumpAndSettle();

    // Пересекаем breakpoint во время активного гайда (Desktop -> Mobile -> Desktop)
    tester.view.physicalSize = const Size(420, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Закрываем по Escape
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Далее'), findsNothing);
    expect(storage.settings.onboardingCompletedV1, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Onboarding renders cleanly across Light, Dark, Amoled (MD3 & Nothing) and narrow 320x500', (tester) async {
    final configs = <({String label, AppSettings settings, Brightness brightness, Size size})>[
      (
        label: 'Light MD3 1280x720',
        settings: const AppSettings(
          appearance: AppThemeAppearance.light,
          themePreset: ThemePreset.material3,
        ),
        brightness: Brightness.light,
        size: const Size(1280, 720),
      ),
      (
        label: 'Dark Nothing 1280x720',
        settings: const AppSettings(
          appearance: AppThemeAppearance.dark,
          themePreset: ThemePreset.nothing,
          nothingAccent: NothingAccent.signalRed,
        ),
        brightness: Brightness.dark,
        size: const Size(1280, 720),
      ),
      (
        label: 'Amoled Nothing narrow 320x500',
        settings: const AppSettings(
          appearance: AppThemeAppearance.amoled,
          themePreset: ThemePreset.nothing,
          nothingAccent: NothingAccent.monochrome,
          useMonoLabels: true,
        ),
        brightness: Brightness.dark,
        size: const Size(320, 500),
      ),
    ];

    for (final cfg in configs) {
      tester.view.physicalSize = cfg.size;
      tester.view.devicePixelRatio = 1.0;

      final storage = _OnboardingMemoryStorage(settings: cfg.settings);
      await tester.pumpWidget(
        _buildTestApp(storage: storage, brightness: cfg.brightness),
      );
      await tester.pumpAndSettle();

      expect(find.text('Начать обзор'), findsOneWidget, reason: cfg.label);
      await tester.tap(find.text('Начать обзор'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Пропустить'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: cfg.label);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
