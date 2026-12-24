import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:tray_manager/legacy.dart';
// ignore: deprecated_member_use
import 'package:window_manager/legacy.dart';

/// Управление сворачиванием окна в системный трей на Windows.
class WindowsTrayService with WindowListener, TrayListener {
  WindowsTrayService({
    required this.shouldMinimizeToTray,
    required this.onBeforeExit,
  });

  final bool Function() shouldMinimizeToTray;
  final Future<void> Function() onBeforeExit;

  bool _initialized = false;
  bool _isExiting = false;

  Future<void> init() async {
    if (!Platform.isWindows || _initialized) return;
    _initialized = true;

    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    try {
      await trayManager.setIcon('assets/app_icon.ico');
      await trayManager.setToolTip('MemoNode');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(
              key: 'open',
              label: 'Открыть MemoNode',
            ),
            MenuItem.separator(),
            MenuItem(
              key: 'exit',
              label: 'Выход',
            ),
          ],
        ),
      );
      trayManager.addListener(this);
    } catch (e) {
      debugPrint('Tray init skipped: $e');
    }
  }

  Future<void> showMainWindow() async {
    if (!Platform.isWindows) return;
    final isMinimized = await windowManager.isMinimized();
    if (isMinimized) {
      await windowManager.restore();
    }
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> exitApplication() async {
    if (!Platform.isWindows || _isExiting) return;
    _isExiting = true;
    try {
      await onBeforeExit();
    } catch (_) {}
    try {
      trayManager.removeListener(this);
      await trayManager.destroy();
    } catch (_) {}
    windowManager.removeListener(this);
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  Future<void> onWindowClose() async {
    if (!Platform.isWindows || _isExiting) return;
    final minimize = shouldMinimizeToTray();
    if (minimize) {
      await windowManager.hide();
    } else {
      await exitApplication();
    }
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(showMainWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') {
      unawaited(showMainWindow());
    } else if (menuItem.key == 'exit') {
      unawaited(exitApplication());
    }
  }
}
