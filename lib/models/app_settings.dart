import 'package:flutter/material.dart';

enum AppThemeAppearance {
  system('Авто'),
  light('Светлая'),
  dark('Тёмная'),
  amoled('Amoled');

  const AppThemeAppearance(this.label);
  final String label;

  static AppThemeAppearance fromName(String? name) {
    final normalized = name?.trim().toLowerCase();
    if (normalized == 'oled') return AppThemeAppearance.amoled;
    return AppThemeAppearance.values.firstWhere(
      (e) => e.name.toLowerCase() == normalized,
      orElse: () => AppThemeAppearance.system,
    );
  }
}

enum ThemePreset {
  material3('Material 3'),
  nothing('Nothing');

  const ThemePreset(this.label);
  final String label;

  static ThemePreset fromName(String? name) {
    if (name == 'nothingOled') return ThemePreset.nothing;
    return ThemePreset.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ThemePreset.material3,
    );
  }
}

enum NothingAccent {
  monochrome('Монохром'),
  signalRed('Сигнальный красный');

  const NothingAccent(this.label);
  final String label;

  static NothingAccent fromName(String? name) {
    return NothingAccent.values.firstWhere(
      (e) => e.name == name,
      orElse: () => NothingAccent.monochrome,
    );
  }
}

@immutable
class AppSettings {
  const AppSettings({
    this.appearance = AppThemeAppearance.system,
    this.seedColorValue = 0xFF6750A4,
    this.useDynamicColor = true,
    this.themePreset = ThemePreset.material3,
    this.nothingAccent = NothingAccent.monochrome,
    this.useMonoLabels = false,
    this.minimizeToTrayOnClose = true,
    this.onboardingCompletedV1 = false,
  });

  final AppThemeAppearance appearance;
  final int seedColorValue;
  final bool useDynamicColor;
  final ThemePreset themePreset;
  final NothingAccent nothingAccent;
  final bool useMonoLabels;
  final bool minimizeToTrayOnClose;
  final bool onboardingCompletedV1;

  ThemeMode get themeMode => switch (appearance) {
        AppThemeAppearance.system => ThemeMode.system,
        AppThemeAppearance.light => ThemeMode.light,
        AppThemeAppearance.dark || AppThemeAppearance.amoled => ThemeMode.dark,
      };

  bool get isAmoled => appearance == AppThemeAppearance.amoled;

  Color get seedColor => Color(seedColorValue);

  AppSettings copyWith({
    AppThemeAppearance? appearance,
    int? seedColorValue,
    bool? useDynamicColor,
    ThemePreset? themePreset,
    NothingAccent? nothingAccent,
    bool? useMonoLabels,
    bool? minimizeToTrayOnClose,
    bool? onboardingCompletedV1,
  }) {
    return AppSettings(
      appearance: appearance ?? this.appearance,
      seedColorValue: seedColorValue ?? this.seedColorValue,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      themePreset: themePreset ?? this.themePreset,
      nothingAccent: nothingAccent ?? this.nothingAccent,
      useMonoLabels: useMonoLabels ?? this.useMonoLabels,
      minimizeToTrayOnClose:
          minimizeToTrayOnClose ?? this.minimizeToTrayOnClose,
      onboardingCompletedV1:
          onboardingCompletedV1 ?? this.onboardingCompletedV1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'appearance': appearance.name,
      'themeMode': themeMode.name,
      'seedColorValue': seedColorValue,
      'useDynamicColor': useDynamicColor,
      'themePreset': themePreset.name,
      'nothingAccent': nothingAccent.name,
      'useMonoLabels': useMonoLabels,
      'minimizeToTrayOnClose': minimizeToTrayOnClose,
      'onboardingCompletedV1': onboardingCompletedV1,
    };
  }

  factory AppSettings.fromJson(Map<dynamic, dynamic> json) {
    final rawPreset = json['themePreset']?.toString();
    final rawAppearance = json['appearance']?.toString();
    final AppThemeAppearance appearance;
    if (rawAppearance != null && rawAppearance.isNotEmpty) {
      appearance = AppThemeAppearance.fromName(rawAppearance);
    } else {
      final modeName = json['themeMode']?.toString();
      if (modeName == ThemeMode.light.name) {
        appearance = AppThemeAppearance.light;
      } else if (modeName == ThemeMode.dark.name) {
        appearance = rawPreset == 'nothingOled'
            ? AppThemeAppearance.amoled
            : AppThemeAppearance.dark;
      } else {
        appearance = AppThemeAppearance.system;
      }
    }

    return AppSettings(
      appearance: appearance,
      seedColorValue: (json['seedColorValue'] as num?)?.toInt() ?? 0xFF6750A4,
      useDynamicColor: json['useDynamicColor'] as bool? ?? true,
      themePreset: ThemePreset.fromName(rawPreset),
      nothingAccent: NothingAccent.fromName(json['nothingAccent']?.toString()),
      useMonoLabels: json['useMonoLabels'] as bool? ?? false,
      minimizeToTrayOnClose: json['minimizeToTrayOnClose'] as bool? ?? true,
      onboardingCompletedV1: json['onboardingCompletedV1'] as bool? ?? false,
    );
  }
}
