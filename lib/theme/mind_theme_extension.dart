import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/app_settings.dart';

@immutable
class MindThemeExtension extends ThemeExtension<MindThemeExtension> {
  const MindThemeExtension({
    required this.useMonoLabels,
    required this.gridDotAlpha,
    required this.isOledPreset,
    required this.monoFontFamily,
  });

  final bool useMonoLabels;
  final double gridDotAlpha;
  final bool isOledPreset;
  final String? monoFontFamily;

  TextStyle applyTagTypography(TextStyle base) {
    if (!useMonoLabels) return base;
    return base.copyWith(
      fontFamily: monoFontFamily,
      fontFamilyFallback: const ['Roboto Mono', 'monospace'],
      letterSpacing: 0.4,
    );
  }

  @override
  MindThemeExtension copyWith({
    bool? useMonoLabels,
    double? gridDotAlpha,
    bool? isOledPreset,
    String? monoFontFamily,
  }) {
    return MindThemeExtension(
      useMonoLabels: useMonoLabels ?? this.useMonoLabels,
      gridDotAlpha: gridDotAlpha ?? this.gridDotAlpha,
      isOledPreset: isOledPreset ?? this.isOledPreset,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
    );
  }

  @override
  MindThemeExtension lerp(
    covariant ThemeExtension<MindThemeExtension>? other,
    double t,
  ) {
    if (other is! MindThemeExtension) return this;
    return MindThemeExtension(
      useMonoLabels: t < 0.5 ? useMonoLabels : other.useMonoLabels,
      gridDotAlpha: gridDotAlpha + (other.gridDotAlpha - gridDotAlpha) * t,
      isOledPreset: t < 0.5 ? isOledPreset : other.isOledPreset,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
    );
  }
}

class MindThemeBuilder {
  static ThemeData build({
    required AppSettings settings,
    required Color seedColor,
    required Brightness brightness,
  }) {
    final ColorScheme colorScheme;
    final bool isOled = settings.themePreset == ThemePreset.nothingOled;

    if (isOled) {
      colorScheme = _buildNothingOledScheme(
        brightness: brightness,
        accent: settings.nothingAccent,
      );
    } else {
      colorScheme = ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
      );
    }

    String? bodyFont;
    String? monoFont;
    try {
      bodyFont = GoogleFonts.roboto().fontFamily;
      monoFont = GoogleFonts.robotoMono().fontFamily;
    } catch (_) {
      bodyFont = null;
      monoFont = null;
    }

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      brightness: brightness,
      fontFamily: bodyFont,
      fontFamilyFallback: const ['Roboto', 'sans-serif'],
      extensions: [
        MindThemeExtension(
          useMonoLabels: settings.useMonoLabels,
          gridDotAlpha: isOled ? 0.85 : 0.65,
          isOledPreset: isOled,
          monoFontFamily: monoFont,
        ),
      ],
    );

    return base;
  }

  static ColorScheme _buildNothingOledScheme({
    required Brightness brightness,
    required NothingAccent accent,
  }) {
    final isRed = accent == NothingAccent.signalRed;

    if (brightness == Brightness.dark) {
      final base = ColorScheme.fromSeed(
        seedColor: isRed ? const Color(0xFFD71921) : const Color(0xFF909096),
        brightness: Brightness.dark,
      );
      return base.copyWith(
        surface: const Color(0xFF000000),
        surfaceContainerLowest: const Color(0xFF000000),
        surfaceContainerLow: const Color(0xFF0E0E11),
        surfaceContainer: const Color(0xFF151519),
        surfaceContainerHigh: const Color(0xFF1C1C21),
        surfaceContainerHighest: const Color(0xFF27272E),
        onSurface: const Color(0xFFF3F3F5),
        onSurfaceVariant: const Color(0xFFA7A7B2),
        outline: const Color(0xFF6B6B76),
        outlineVariant: const Color(0xFF31313A),
        primary: isRed ? const Color(0xFFFF3B30) : const Color(0xFFF3F3F5),
        onPrimary: isRed ? const Color(0xFFFFFFFF) : const Color(0xFF0A0A0C),
        primaryContainer:
            isRed ? const Color(0xFF4A1014) : const Color(0xFF2A2A32),
        onPrimaryContainer:
            isRed ? const Color(0xFFFFDAD6) : const Color(0xFFF3F3F5),
        secondaryContainer: const Color(0xFF202026),
        onSecondaryContainer: const Color(0xFFE4E4EA),
        tertiaryContainer:
            isRed ? const Color(0xFF38191B) : const Color(0xFF2A2A32),
        onTertiaryContainer: const Color(0xFFF0F0F4),
      );
    }

    final base = ColorScheme.fromSeed(
      seedColor: isRed ? const Color(0xFFD71921) : const Color(0xFF52525B),
      brightness: Brightness.light,
    );
    return base.copyWith(
      surface: const Color(0xFFF6F6F8),
      surfaceContainerLow: const Color(0xFFFFFFFF),
      surfaceContainer: const Color(0xFFF0F0F3),
      surfaceContainerHigh: const Color(0xFFE9E9EE),
      surfaceContainerHighest: const Color(0xFFDFDFE6),
      onSurface: const Color(0xFF111114),
      onSurfaceVariant: const Color(0xFF52525C),
      outline: const Color(0xFF767682),
      outlineVariant: const Color(0xFFC8C8D2),
      primary: isRed ? const Color(0xFFD71921) : const Color(0xFF16161A),
      onPrimary: const Color(0xFFFFFFFF),
      primaryContainer:
          isRed ? const Color(0xFFFFDAD6) : const Color(0xFFE2E2E8),
      onPrimaryContainer:
          isRed ? const Color(0xFF410002) : const Color(0xFF111114),
      secondaryContainer: const Color(0xFFE8E8EE),
      onSecondaryContainer: const Color(0xFF1A1A20),
      tertiaryContainer:
          isRed ? const Color(0xFFFFE5E3) : const Color(0xFFE0E0E8),
      onTertiaryContainer: const Color(0xFF1A1A20),
    );
  }
}
