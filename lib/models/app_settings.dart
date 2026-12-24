import 'package:flutter/material.dart';

enum ThemePreset {
  material3('Material 3'),
  nothingOled('OLED / Nothing');

  const ThemePreset(this.label);
  final String label;

  static ThemePreset fromName(String? name) {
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
    this.themeMode = ThemeMode.system,
    this.seedColorValue = 0xFF6750A4,
    this.useDynamicColor = true,
    this.themePreset = ThemePreset.material3,
    this.nothingAccent = NothingAccent.monochrome,
    this.useMonoLabels = false,
    this.minimizeToTrayOnClose = true,
  });

  final ThemeMode themeMode;
  final int seedColorValue;
  final bool useDynamicColor;
  final ThemePreset themePreset;
  final NothingAccent nothingAccent;
  final bool useMonoLabels;
  final bool minimizeToTrayOnClose;

  Color get seedColor => Color(seedColorValue);

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? seedColorValue,
    bool? useDynamicColor,
    ThemePreset? themePreset,
    NothingAccent? nothingAccent,
    bool? useMonoLabels,
    bool? minimizeToTrayOnClose,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      seedColorValue: seedColorValue ?? this.seedColorValue,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      themePreset: themePreset ?? this.themePreset,
      nothingAccent: nothingAccent ?? this.nothingAccent,
      useMonoLabels: useMonoLabels ?? this.useMonoLabels,
      minimizeToTrayOnClose:
          minimizeToTrayOnClose ?? this.minimizeToTrayOnClose,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'themeMode': themeMode.name,
      'seedColorValue': seedColorValue,
      'useDynamicColor': useDynamicColor,
      'themePreset': themePreset.name,
      'nothingAccent': nothingAccent.name,
      'useMonoLabels': useMonoLabels,
      'minimizeToTrayOnClose': minimizeToTrayOnClose,
    };
  }

  factory AppSettings.fromJson(Map<dynamic, dynamic> json) {
    final modeName = json['themeMode']?.toString();
    final mode = ThemeMode.values.firstWhere(
      (e) => e.name == modeName,
      orElse: () => ThemeMode.system,
    );
    return AppSettings(
      themeMode: mode,
      seedColorValue: (json['seedColorValue'] as num?)?.toInt() ?? 0xFF6750A4,
      useDynamicColor: json['useDynamicColor'] as bool? ?? true,
      themePreset: ThemePreset.fromName(json['themePreset']?.toString()),
      nothingAccent: NothingAccent.fromName(json['nothingAccent']?.toString()),
      useMonoLabels: json['useMonoLabels'] as bool? ?? false,
      minimizeToTrayOnClose: json['minimizeToTrayOnClose'] as bool? ?? true,
    );
  }
}
