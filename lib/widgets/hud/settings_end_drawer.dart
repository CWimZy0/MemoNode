import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/app_settings.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sync_provider.dart';
import '../../theme/mind_theme_extension.dart';

class SettingsEndDrawer extends ConsumerWidget {
  const SettingsEndDrawer({
    super.key,
    required this.onOpenThemeDialog,
    required this.onOpenSyncSettings,
    required this.onOpenConflicts,
    required this.onReplayOnboarding,
  });

  final VoidCallback onOpenThemeDialog;
  final VoidCallback onOpenSyncSettings;
  final VoidCallback onOpenConflicts;
  final VoidCallback onReplayOnboarding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final syncState = ref.watch(syncProvider);
    final syncNotifier = ref.read(syncProvider.notifier);

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final ext = theme.extension<MindThemeExtension>();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final drawerWidth = math.min(360.0, screenWidth * 0.88);
    final isNothing = settings.themePreset == ThemePreset.nothing;

    return Drawer(
      width: drawerWidth,
      backgroundColor: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Icon(Symbols.tune_rounded, color: cs.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Настройки и сервисы',
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть меню',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Symbols.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: [
                  _SectionHeader(
                    icon: Symbols.palette_rounded,
                    title: 'Внешний вид',
                    ext: ext,
                  ),
                  const SizedBox(height: 8),
                  _buildAppearanceSection(
                    context: context,
                    settings: settings,
                    notifier: settingsNotifier,
                    isNothing: isNothing,
                    cs: cs,
                    tt: tt,
                  ),
                  const Divider(height: 28),
                  _SectionHeader(
                    icon: Symbols.sync_rounded,
                    title: 'Синхронизация',
                    ext: ext,
                  ),
                  const SizedBox(height: 8),
                  _buildSyncSection(
                    context: context,
                    syncState: syncState,
                    notifier: syncNotifier,
                    cs: cs,
                    tt: tt,
                    ext: ext,
                  ),
                  const Divider(height: 28),
                  _SectionHeader(
                    icon: Symbols.terminal_rounded,
                    title: 'MCP',
                    ext: ext,
                  ),
                  const SizedBox(height: 8),
                  _buildMcpSection(
                    syncState: syncState,
                    cs: cs,
                    tt: tt,
                    ext: ext,
                  ),
                  const Divider(height: 28),
                  _SectionHeader(
                    icon: Symbols.help_outline_rounded,
                    title: 'Справка',
                    ext: ext,
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: cs.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: cs.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        Symbols.school_rounded,
                        color: cs.primary,
                      ),
                      title: const Text('Пройти гайд заново'),
                      subtitle: const Text(
                        'Интерактивный обзор интерфейса и горячих клавиш',
                      ),
                      trailing: const Icon(
                        Symbols.chevron_right_rounded,
                        size: 20,
                      ),
                      onTap: onReplayOnboarding,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppearanceSection({
    required BuildContext context,
    required AppSettings settings,
    required SettingsNotifier notifier,
    required bool isNothing,
    required ColorScheme cs,
    required TextTheme tt,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Режим темы',
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        SegmentedButton<AppThemeAppearance>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6),
            ),
          ),
          segments: const [
            ButtonSegment(
              value: AppThemeAppearance.system,
              label: Text('Авто'),
            ),
            ButtonSegment(
              value: AppThemeAppearance.light,
              label: Text('Светлая'),
            ),
            ButtonSegment(
              value: AppThemeAppearance.dark,
              label: Text('Тёмная'),
            ),
            ButtonSegment(
              value: AppThemeAppearance.amoled,
              label: Text('Amoled'),
            ),
          ],
          selected: {settings.appearance},
          onSelectionChanged: (set) {
            HapticFeedback.selectionClick();
            notifier.setAppearance(set.first);
          },
        ),
        const SizedBox(height: 12),
        Text(
          'Стиль палитры',
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        SegmentedButton<ThemePreset>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: const [
            ButtonSegment(
              value: ThemePreset.material3,
              label: Text('Material 3'),
              icon: Icon(Symbols.palette_rounded, size: 16),
            ),
            ButtonSegment(
              value: ThemePreset.nothing,
              label: Text('Nothing'),
              icon: Icon(Symbols.contrast_rounded, size: 16),
            ),
          ],
          selected: {settings.themePreset},
          onSelectionChanged: (set) {
            HapticFeedback.selectionClick();
            notifier.setThemePreset(set.first);
          },
        ),
        if (isNothing) ...[
          const SizedBox(height: 12),
          Text(
            'Акцент Nothing',
            style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          SegmentedButton<NothingAccent>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: const [
              ButtonSegment(
                value: NothingAccent.monochrome,
                label: Text('Монохром'),
              ),
              ButtonSegment(
                value: NothingAccent.signalRed,
                label: Text('Красный'),
              ),
            ],
            selected: {settings.nothingAccent},
            onSelectionChanged: (set) {
              HapticFeedback.selectionClick();
              notifier.setNothingAccent(set.first);
            },
          ),
        ] else ...[
          const SizedBox(height: 4),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Системный акцент'),
            subtitle: const Text('Dynamic Color из ОС'),
            value: settings.useDynamicColor,
            onChanged: notifier.setUseDynamicColor,
          ),
        ],
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Моноширинные подписи'),
          subtitle: const Text('Шрифт Roboto Mono для тегов'),
          value: settings.useMonoLabels,
          onChanged: notifier.setUseMonoLabels,
        ),
        if (Platform.isWindows)
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Сворачивать в трей при закрытии'),
            subtitle: const Text('Оставляет MCP и LAN-синхронизацию в фоне'),
            value: settings.minimizeToTrayOnClose,
            onChanged: notifier.setMinimizeToTrayOnClose,
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: onOpenThemeDialog,
          icon: const Icon(Symbols.color_lens_rounded, size: 18),
          label: const Text('Палитра и выбор цвета'),
        ),
      ],
    );
  }

  Widget _buildSyncSection({
    required BuildContext context,
    required SyncUiState syncState,
    required SyncNotifier notifier,
    required ColorScheme cs,
    required TextTheme tt,
    required MindThemeExtension? ext,
  }) {
    final cfg = syncState.config;
    final hasConflicts = syncState.conflicts.isNotEmpty;
    final hasOutbox = syncState.pendingOutboxCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (Platform.isWindows) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      syncState.lanRunning
                          ? Symbols.wifi_tethering_rounded
                          : Symbols.wifi_tethering_off_rounded,
                      size: 18,
                      color:
                          syncState.lanRunning ? cs.primary : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        syncState.lanRunning
                            ? 'LAN-сервер активен (порт ${syncState.lanPort ?? cfg.lanPort})'
                            : 'LAN-синхронизация выключена',
                        style: tt.labelLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Устройств: ${syncState.pairedDevices.length}'
                  '${hasOutbox ? ' · Outbox: ${syncState.pendingOutboxCount}' : ''}',
                  style: ext?.applyTagTypography(
                        tt.bodySmall?.copyWith(color: cs.onSurfaceVariant) ??
                            const TextStyle(),
                      ) ??
                      tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('LAN-синхронизация с телефоном'),
            subtitle: Text(
              syncState.lanRunning
                  ? 'TCP ${syncState.lanPort ?? cfg.lanPort} · UDP beacon 47823'
                  : 'Выключено по умолчанию',
            ),
            value: cfg.lanEnabled,
            onChanged: notifier.setLanEnabled,
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      syncState.pcOnline
                          ? Symbols.cloud_done_rounded
                          : Symbols.cloud_off_rounded,
                      size: 18,
                      color:
                          syncState.pcOnline ? cs.primary : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        cfg.isPairedWithPc
                            ? '${cfg.pairedServerName ?? "ПК"} · ${syncState.pcOnline ? "в сети" : "офлайн"}'
                            : 'ПК не привязан',
                        style: tt.labelLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (cfg.isPairedWithPc)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Проверить связь с ПК',
                        onPressed: syncState.isSyncing
                            ? null
                            : () => notifier.checkPcPresence(),
                        icon: const Icon(Symbols.refresh_rounded, size: 18),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  cfg.isPairedWithPc
                      ? 'В очереди (outbox): ${syncState.pendingOutboxCount}'
                      : 'Привяжите ПК по QR или 6-значному коду',
                  style: ext?.applyTagTypography(
                        tt.bodySmall?.copyWith(
                              color: hasOutbox
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ) ??
                            const TextStyle(),
                      ) ??
                      tt.bodySmall?.copyWith(
                        color: hasOutbox ? cs.primary : cs.onSurfaceVariant,
                      ),
                ),
                if (syncState.isSyncing) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: syncState.syncProgress),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          syncState.syncStage,
                          style: tt.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: notifier.cancelSync,
                        child: const Text('Отмена'),
                      ),
                    ],
                  ),
                ],
                if (syncState.lastError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    syncState.lastError!,
                    style: tt.bodySmall?.copyWith(color: cs.error),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (cfg.isPairedWithPc)
            FilledButton.icon(
              onPressed: syncState.isSyncing ? null : notifier.syncNow,
              icon: const Icon(Symbols.sync_rounded, size: 18),
              label: const Text('Синхронизировать'),
            ),
        ],
        if (hasConflicts) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: cs.errorContainer,
              foregroundColor: cs.onErrorContainer,
            ),
            onPressed: onOpenConflicts,
            icon: const Icon(Symbols.warning_rounded, size: 18),
            label: Text('Конфликты (${syncState.conflicts.length})'),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: onOpenSyncSettings,
          icon: const Icon(Symbols.qr_code_2_rounded, size: 18),
          label: const Text('Спаривание (QR / 6-значный код)'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onOpenSyncSettings,
          icon: const Icon(Symbols.history_rounded, size: 18),
          label: const Text('Бэкапы и обслуживание'),
        ),
      ],
    );
  }

  Widget _buildMcpSection({
    required SyncUiState syncState,
    required ColorScheme cs,
    required TextTheme tt,
    required MindThemeExtension? ext,
  }) {
    if (!Platform.isWindows) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(
              Symbols.desktop_windows_rounded,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Работает на ПК',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: syncState.mcpRunning ? cs.primary : cs.outline,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      syncState.mcpRunning
                          ? 'Локальный мост активен'
                          : 'Мост остановлен',
                      style: tt.labelLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                syncState.mcpRunning
                    ? '127.0.0.1:${syncState.mcpPort ?? syncState.config.mcpPort} · mcp_bridge.json'
                    : 'Запускается автоматически на Windows',
                style: ext?.applyTagTypography(
                      tt.bodySmall?.copyWith(color: cs.onSurfaceVariant) ??
                          const TextStyle(),
                    ) ??
                    tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onOpenSyncSettings,
          icon: const Icon(Symbols.settings_ethernet_rounded, size: 18),
          label: const Text('Настройки моста и устройств'),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.ext,
  });

  final IconData icon;
  final String title;
  final MindThemeExtension? ext;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final baseStyle = tt.labelLarge?.copyWith(
          color: cs.primary,
          fontWeight: FontWeight.w600,
        ) ??
        TextStyle(color: cs.primary, fontWeight: FontWeight.w600);

    return Row(
      children: [
        Icon(icon, size: 18, color: cs.primary),
        const SizedBox(width: 8),
        Text(title, style: ext?.applyTagTypography(baseStyle) ?? baseStyle),
      ],
    );
  }
}
