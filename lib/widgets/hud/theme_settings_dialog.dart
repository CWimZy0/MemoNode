import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/app_settings.dart';
import '../../providers/settings_provider.dart';

class ThemeSettingsDialog extends ConsumerWidget {
  const ThemeSettingsDialog({super.key});

  static const List<({String name, int value})> _seedPalette = [
    (name: 'Фиолетовый', value: 0xFF6750A4),
    (name: 'Синий', value: 0xFF1B6EF3),
    (name: 'Бирюзовый', value: 0xFF006A6A),
    (name: 'Изумрудный', value: 0xFF146C2E),
    (name: 'Янтарный', value: 0xFF8A5000),
    (name: 'Терракота', value: 0xFFB3261E),
    (name: 'Розовый', value: 0xFF984061),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final isNothing = settings.themePreset == ThemePreset.nothing;

    return AlertDialog(
      title: const Text('Тема и оформление'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Режим темы', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<AppThemeAppearance>(
                  showSelectedIcon: false,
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
                    notifier.setAppearance(set.first);
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text('Стиль палитры',
                  style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemePreset>(
                  segments: const [
                    ButtonSegment(
                      value: ThemePreset.material3,
                      label: Text('Material 3'),
                      icon: Icon(Symbols.palette_rounded),
                    ),
                    ButtonSegment(
                      value: ThemePreset.nothing,
                      label: Text('Nothing'),
                      icon: Icon(Symbols.contrast_rounded),
                    ),
                  ],
                  selected: {settings.themePreset},
                  onSelectionChanged: (set) {
                    notifier.setThemePreset(set.first);
                  },
                ),
              ),
              const SizedBox(height: 12),
              if (isNothing) ...[
                Text(
                  'Акцент Nothing',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<NothingAccent>(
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
                      notifier.setNothingAccent(set.first);
                    },
                  ),
                ),
              ] else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Системный акцент (Dynamic Color)'),
                  subtitle: const Text('Использовать палитру ОС при наличии'),
                  value: settings.useDynamicColor,
                  onChanged: notifier.setUseDynamicColor,
                ),
                const SizedBox(height: 8),
                Text(
                  'Базовый цвет (Seed Color)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final item in _seedPalette)
                      Tooltip(
                        message: item.name,
                        child: InkWell(
                          onTap: () => notifier.setSeedColor(item.value),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Color(item.value),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: settings.seedColorValue == item.value
                                    ? cs.onSurface
                                    : cs.outlineVariant,
                                width: settings.seedColorValue == item.value
                                    ? 3
                                    : 1,
                              ),
                            ),
                            child: settings.seedColorValue == item.value
                                ? Icon(
                                    Symbols.check_rounded,
                                    size: 20,
                                    color: cs.onPrimary,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Моноширинные теги и подписи'),
                subtitle: const Text('Оформление чипов через Roboto Mono'),
                value: settings.useMonoLabels,
                onChanged: notifier.setUseMonoLabels,
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Готово'),
        ),
      ],
    );
  }
}
