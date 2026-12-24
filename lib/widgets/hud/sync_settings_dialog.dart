import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../models/sync_models.dart';
import '../../providers/graph_provider.dart';
import '../../providers/storage_provider.dart';
import '../../providers/sync_provider.dart';
import '../../services/sync/pairing_manager.dart';
import 'conflict_resolution_sheet.dart';

Future<void> showSyncSettings(BuildContext context) {
  final isCompact = Platform.isAndroid || MediaQuery.sizeOf(context).width < 600;
  if (isCompact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _SyncSettingsContent(isSheet: true),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: const _SyncSettingsContent(isSheet: false),
      ),
    ),
  );
}

class _SyncSettingsContent extends ConsumerStatefulWidget {
  const _SyncSettingsContent({required this.isSheet});
  final bool isSheet;

  @override
  ConsumerState<_SyncSettingsContent> createState() =>
      _SyncSettingsContentState();
}

class _SyncSettingsContentState extends ConsumerState<_SyncSettingsContent> {
  List<BackupSnapshotMeta> _snapshots = const [];

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

  Future<void> _loadSnapshots() async {
    final list = await ref.read(backupServiceProvider).listSnapshots();
    if (mounted) setState(() => _snapshots = list);
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncProvider);
    final syncNotifier = ref.read(syncProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        widget.isSheet ? 4 : 20,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Symbols.devices_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Связь, MCP и бэкапы',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (!widget.isSheet)
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Symbols.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (Platform.isWindows)
            ..._buildWindowsSection(context, syncState, syncNotifier, cs, tt)
          else
            ..._buildAndroidSection(context, syncState, syncNotifier, cs, tt),
          const Divider(height: 28),
          _buildBackupAndHygieneSection(context, cs, tt),
        ],
      ),
    );
  }

  List<Widget> _buildWindowsSection(
    BuildContext context,
    SyncUiState syncState,
    SyncNotifier notifier,
    ColorScheme cs,
    TextTheme tt,
  ) {
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Symbols.terminal_rounded, color: cs.primary),
        title: const Text('Локальный MCP-мост (127.0.0.1)'),
        subtitle: Text(
          syncState.mcpRunning
              ? 'Активен на порту ${syncState.mcpPort} · mcp_bridge.json обновлён'
              : 'Остановлен',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('LAN-синхронизация с телефоном'),
        subtitle: Text(
          syncState.lanRunning
              ? 'Порт TCP ${syncState.lanPort} · UDP beacon 47823'
              : 'Выключено по умолчанию для безопасности',
        ),
        value: syncState.config.lanEnabled,
        onChanged: notifier.setLanEnabled,
      ),
      if (syncState.lanRunning) ...[
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Подсказка: разрешите входящий TCP ${syncState.lanPort} и UDP 47823 '
            'в Брандмауэре Windows для профиля «Частная сеть». '
            'Локальные IP: ${syncState.localIps.join(", ")}',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: notifier.startPairingWindow,
          icon: const Icon(Symbols.qr_code_2_rounded),
          label: const Text('Показать QR и 6-значный код (2 мин)'),
        ),
        if (syncState.activeQrJson != null) ...[
          const SizedBox(height: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: QrImageView(
                data: jsonEncode(syncState.activeQrJson),
                size: 200,
                eyeStyle: QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: cs.onSurface,
                ),
                dataModuleStyle: QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: SelectableText(
              '6-значный код: ${syncState.activeSixDigitCode ?? "—"}',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ],
      const SizedBox(height: 12),
      Text(
        'Сопряжённые устройства (${syncState.pairedDevices.length})',
        style: tt.titleSmall,
      ),
      if (syncState.pairedDevices.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'Пока нет подключённых телефонов.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        )
      else
        for (final d in syncState.pairedDevices)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Symbols.smartphone_rounded),
            title: Text(d.name),
            subtitle: Text(
              'rev ${d.lastSyncedRev} · был(а): ${d.lastSeenAt.toLocal().toString().substring(0, 16)}',
            ),
            trailing: TextButton(
              onPressed: () => notifier.revokeDevice(d.deviceId),
              child: Text('Отозвать', style: TextStyle(color: cs.error)),
            ),
          ),
    ];
  }

  List<Widget> _buildAndroidSection(
    BuildContext context,
    SyncUiState syncState,
    SyncNotifier notifier,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final cfg = syncState.config;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          syncState.pcOnline
              ? Symbols.cloud_done_rounded
              : Symbols.cloud_off_rounded,
          color: syncState.pcOnline ? cs.primary : cs.onSurfaceVariant,
        ),
        title: Text(
          cfg.isPairedWithPc
              ? '${cfg.pairedServerName ?? "ПК"} (${syncState.pcOnline ? "в сети" : "офлайн"})'
              : 'ПК не привязан',
        ),
        subtitle: Text(
          cfg.isPairedWithPc
              ? '${cfg.pairedServerHost}:${cfg.pairedServerPort} · в очереди: ${syncState.pendingOutboxCount}'
              : 'Отсканируйте QR-код на ПК или введите 6-значный код',
        ),
      ),
      if (syncState.isSyncing) ...[
        LinearProgressIndicator(value: syncState.syncProgress),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: Text(syncState.syncStage, style: tt.bodySmall)),
            TextButton(
              onPressed: notifier.cancelSync,
              child: const Text('Отмена'),
            ),
          ],
        ),
      ],
      if (syncState.lastError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            syncState.lastError!,
            style: tt.bodySmall?.copyWith(color: cs.error),
          ),
        ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => _openQrScanner(context, notifier),
            icon: const Icon(Symbols.qr_code_scanner_rounded, size: 18),
            label: const Text('Сканировать QR'),
          ),
          OutlinedButton.icon(
            onPressed: () => _openManualCodePairing(context, notifier),
            icon: const Icon(Symbols.pin_rounded, size: 18),
            label: const Text('По коду / IP'),
          ),
          if (cfg.isPairedWithPc)
            FilledButton.tonalIcon(
              onPressed: syncState.isSyncing ? null : notifier.syncNow,
              icon: const Icon(Symbols.sync_rounded, size: 18),
              label: const Text('Синхронизировать'),
            ),
        ],
      ),
      if (syncState.conflicts.isNotEmpty) ...[
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => const ConflictResolutionSheet(),
            );
          },
          icon: const Icon(Symbols.warning_rounded),
          label: Text('Разрешить конфликты (${syncState.conflicts.length})'),
        ),
      ],
      if (cfg.isPairedWithPc) ...[
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Автосинхронизация при запуске'),
          subtitle: const Text('По умолчанию выключена'),
          value: cfg.autoSyncOnStart,
          onChanged: notifier.setAutoSyncOnStart,
        ),
        OutlinedButton.icon(
          onPressed: syncState.isSyncing ? null : notifier.fullResync,
          icon: const Icon(Symbols.restart_alt_rounded, size: 18),
          label: const Text('Полная пересинхронизация (без потери outbox)'),
        ),
      ],
    ];
  }

  Widget _buildBackupAndHygieneSection(
    BuildContext context,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final graphNotifier = ref.read(graphProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Локальные бэкапы (${_snapshots.length}/10)',
                style: tt.titleSmall,
              ),
            ),
            TextButton.icon(
              onPressed: () async {
                final g = ref.read(graphProvider);
                await ref.read(backupServiceProvider).createSnapshot(
                      boards: g.boards,
                      serverRev: g.serverRev,
                      reason: 'manual',
                    );
                await _loadSnapshots();
              },
              icon: const Icon(Symbols.save_rounded, size: 16),
              label: const Text('Создать снимок'),
            ),
          ],
        ),
        for (final s in _snapshots.take(5))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Symbols.history_rounded),
            title: Text(
              '${s.createdAt.toLocal().toString().substring(0, 16)} · ${s.reason}',
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              'Досок: ${s.boardCount} · ${(s.sizeBytes / 1024).toStringAsFixed(1)} КБ',
            ),
            trailing: TextButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await graphNotifier.restoreFromBackup(s.fileName);
                await _loadSnapshots();
                messenger.showSnackBar(
                  const SnackBar(content: Text('Состояние восстановлено из бэкапа')),
                );
              },
              child: const Text('Восстановить'),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final assets = ref.read(assetStorageProvider);
                final orphans =
                    await assets.findOrphanAssets(ref.read(graphProvider).boards);
                if (orphans.isEmpty) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Осиротевших файлов нет')),
                  );
                  return;
                }
                final count = await assets.deleteOrphanAssets(orphans);
                messenger.showSnackBar(
                  SnackBar(content: Text('Удалено осиротевших файлов: $count')),
                );
              },
              icon: const Icon(Symbols.cleaning_services_rounded, size: 16),
              label: const Text('Очистить осиротевшие файлы'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final removed = await graphNotifier
                    .purgeOldTombstones(const Duration(days: 90));
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Удалено старых tombstones (>90 дн): $removed'),
                  ),
                );
              },
              icon: const Icon(Symbols.delete_sweep_rounded, size: 16),
              label: const Text('Очистить tombstones > 90 дн'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openQrScanner(
    BuildContext context,
    SyncNotifier notifier,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const _QrScannerPage(),
      ),
    );
    if (scanned == null) return;
    try {
      final qr = jsonDecode(scanned) as Map<String, dynamic>;
      await notifier.pairWithQr(qr);
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(
        const SnackBar(content: Text('Телефон успешно подключён к ПК')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Ошибка спаривания: $e')),
      );
    }
  }

  Future<void> _openManualCodePairing(
    BuildContext context,
    SyncNotifier notifier,
  ) async {
    final hostCtrl = TextEditingController();
    final portCtrl = TextEditingController(text: '47822');
    final pubCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);

    // Пробуем найти ПК в подсети через UDP beacon
    final found = await LanDiscoveryService.discoverServers(
      timeout: const Duration(milliseconds: 1500),
    );
    if (found.isNotEmpty) {
      hostCtrl.text = found.first.host;
      portCtrl.text = found.first.port.toString();
    }

    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Подключение по 6-значному коду'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: hostCtrl,
                decoration: const InputDecoration(
                  labelText: 'IP-адрес ПК',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: portCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Порт (47822)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: pubCtrl,
                decoration: const InputDecoration(
                  labelText: 'Публичный ключ ПК (base64)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '6-значный код с ПК',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Подключить'),
          ),
        ],
      ),
    );

    if (ok == true) {
      try {
        final sas = await notifier.pairWithSixDigitCode(
          host: hostCtrl.text.trim(),
          port: int.tryParse(portCtrl.text.trim()) ?? 47822,
          serverPubB64: pubCtrl.text.trim(),
          code: codeCtrl.text.trim(),
        );
        messenger.showSnackBar(
          SnackBar(content: Text('Подключено (SAS: $sas)')),
        );
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }

    hostCtrl.dispose();
    portCtrl.dispose();
    pubCtrl.dispose();
    codeCtrl.dispose();
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканируйте QR на ПК')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          for (final barcode in capture.barcodes) {
            final raw = barcode.rawValue;
            if (raw != null && raw.startsWith('{')) {
              _handled = true;
              Navigator.of(context).pop(raw);
              return;
            }
          }
        },
      ),
    );
  }
}
