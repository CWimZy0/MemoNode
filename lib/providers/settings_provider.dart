import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/app_settings.dart';
import 'storage_provider.dart';

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final storage = ref.read(hiveStorageProvider);
    return storage.loadSettings();
  }

  Future<void> setAppearance(AppThemeAppearance appearance) async {
    state = state.copyWith(appearance: appearance);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setSeedColor(int colorValue) async {
    state = state.copyWith(seedColorValue: colorValue);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setUseDynamicColor(bool value) async {
    state = state.copyWith(useDynamicColor: value);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setThemePreset(ThemePreset preset) async {
    state = state.copyWith(themePreset: preset);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setNothingAccent(NothingAccent accent) async {
    state = state.copyWith(nothingAccent: accent);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setUseMonoLabels(bool value) async {
    state = state.copyWith(useMonoLabels: value);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setMinimizeToTrayOnClose(bool value) async {
    state = state.copyWith(minimizeToTrayOnClose: value);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }

  Future<void> setOnboardingCompletedV1(bool value) async {
    if (state.onboardingCompletedV1 == value) return;
    state = state.copyWith(onboardingCompletedV1: value);
    await ref.read(hiveStorageProvider).saveSettings(state);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
