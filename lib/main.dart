import 'dart:async';
import 'dart:io';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/graph_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/storage_provider.dart';
import 'services/desktop/windows_tray_service.dart';
import 'services/storage/asset_storage_service.dart';
import 'services/storage/backup_service.dart';
import 'services/storage/hive_storage_service.dart';
import 'services/storage/json_io_service.dart';
import 'theme/mind_theme_extension.dart';
import 'widgets/canvas/mind_canvas_screen.dart';

Future<void> _registerWindowsMnodeAssociation() async {
  if (!Platform.isWindows) return;
  try {
    final exe = Platform.resolvedExecutable;
    if (!exe.toLowerCase().endsWith('.exe')) return;
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Classes\.mnode',
      '/ve',
      '/d',
      'MemoNodes.Board',
      '/f',
    ]);
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Classes\MemoNodes.Board',
      '/ve',
      '/d',
      'Доска MemoNodes',
      '/f',
    ]);
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Classes\MemoNodes.Board\DefaultIcon',
      '/ve',
      '/d',
      '$exe,0',
      '/f',
    ]);
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Classes\MemoNodes.Board\shell\open\command',
      '/ve',
      '/d',
      '"$exe" "%1"',
      '/f',
    ]);
  } catch (_) {
    // Игнорируем, если реестр недоступен
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  final storage = HiveStorageService();
  await storage.init();
  final assetStorage = AssetStorageService();
  await assetStorage.init();
  final backupService = BackupService();
  await backupService.init();

  // Автоматический снимок перед первой миграцией схемы (v1 -> v2)
  if (storage.loadSchemaVersion() < HiveStorageService.currentSchemaVersion) {
    final existing = storage.loadBoards(includeDeleted: true);
    if (existing.isNotEmpty) {
      await backupService.createSnapshot(
        boards: existing,
        serverRev: storage.loadServerRev(),
        reason: 'schema_migration_v2',
      );
    }
    await storage.saveSchemaVersion(HiveStorageService.currentSchemaVersion);
  }

  unawaited(_registerWindowsMnodeAssociation());

  if (args.isNotEmpty) {
    final filePath = args.first;
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.mnode') ||
        lower.endsWith('.json') ||
        lower.endsWith('.zip')) {
      try {
        final io = JsonIoService(assetStorage);
        final openedBoard = await io.importBoardFromPath(
          filePath,
          preserveId: true,
        );
        if (openedBoard != null) {
          await storage.saveBoard(openedBoard);
          await storage.saveActiveBoardId(openedBoard.id);
        }
      } catch (_) {
        // Если файл повреждён, просто запускаем приложение как обычно
      }
    }
  }

  final container = ProviderContainer(
    overrides: [
      hiveStorageProvider.overrideWithValue(storage),
      assetStorageProvider.overrideWithValue(assetStorage),
      backupServiceProvider.overrideWithValue(backupService),
    ],
  );

  if (Platform.isWindows) {
    final trayService = WindowsTrayService(
      shouldMinimizeToTray: () =>
          container.read(settingsProvider).minimizeToTrayOnClose,
      onBeforeExit: () =>
          container.read(graphProvider.notifier).flushPendingSave(),
    );
    await trayService.init();
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MindNodesApp(),
    ),
  );
}

class MindNodesApp extends ConsumerWidget {
  const MindNodesApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final lightSeed = (settings.useDynamicColor && lightDynamic != null)
            ? lightDynamic.primary
            : settings.seedColor;
        final darkSeed = (settings.useDynamicColor && darkDynamic != null)
            ? darkDynamic.primary
            : settings.seedColor;

        final Widget app = MaterialApp(
          title: 'MemoNode',
          debugShowCheckedModeBanner: false,
          themeMode: settings.themeMode,
          theme: MindThemeBuilder.build(
            settings: settings,
            seedColor: lightSeed,
            brightness: Brightness.light,
          ),
          darkTheme: MindThemeBuilder.build(
            settings: settings,
            seedColor: darkSeed,
            brightness: Brightness.dark,
          ),
          home: _SystemUiSyncWrapper(
            isAmoled: settings.isAmoled,
            child: const MindCanvasScreen(),
          ),
        );
        return app;
      },
    );
  }
}

class _SystemUiSyncWrapper extends StatelessWidget {
  const _SystemUiSyncWrapper({
    required this.isAmoled,
    required this.child,
  });

  final bool isAmoled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final useAmoledBar = isDark && isAmoled;
    final overlay = SystemUiOverlayStyle(
      statusBarColor: useAmoledBar
          ? MindThemeBuilder.amoledBlack
          : cs.surface.withValues(alpha: 0.0),
      systemNavigationBarColor: useAmoledBar
          ? MindThemeBuilder.amoledBlack
          : cs.surface.withValues(alpha: 0.0),
      systemNavigationBarDividerColor: cs.surface.withValues(alpha: 0.0),
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: child,
    );
  }
}
