import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/app_settings.dart';

@immutable
class MindThemeExtension extends ThemeExtension<MindThemeExtension> {
  const MindThemeExtension({
    required this.useMonoLabels,
    required this.gridDotAlpha,
    required this.isAmoled,
    required this.monoFontFamily,
  });

  final bool useMonoLabels;
  final double gridDotAlpha;
  final bool isAmoled;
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
    bool? isAmoled,
    String? monoFontFamily,
  }) {
    return MindThemeExtension(
      useMonoLabels: useMonoLabels ?? this.useMonoLabels,
      gridDotAlpha: gridDotAlpha ?? this.gridDotAlpha,
      isAmoled: isAmoled ?? this.isAmoled,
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
      isAmoled: t < 0.5 ? isAmoled : other.isAmoled,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
    );
  }
}

class MindThemeBuilder {
  static const Color amoledBlack = Color(0xFF000000);

  static ThemeData build({
    required AppSettings settings,
    required Color seedColor,
    required Brightness brightness,
  }) {
    final bool isNothing = settings.themePreset == ThemePreset.nothing;
    final bool isAmoled = brightness == Brightness.dark && settings.isAmoled;

    ColorScheme colorScheme;
    if (isNothing) {
      colorScheme = _buildNothingScheme(
        brightness: brightness,
        accent: settings.nothingAccent,
        isAmoled: isAmoled,
      );
    } else {
      colorScheme = ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
      );
      if (isAmoled) {
        colorScheme = _applyAmoledSurfaces(colorScheme);
      }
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

    final borderSide = BorderSide(color: colorScheme.outlineVariant);

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      brightness: brightness,
      scaffoldBackgroundColor: isAmoled ? amoledBlack : colorScheme.surface,
      fontFamily: bodyFont,
      fontFamilyFallback: const ['Roboto', 'sans-serif'],
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: isAmoled ? borderSide : BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        shape: isAmoled
            ? RoundedRectangleBorder(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                side: borderSide,
              )
            : null,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: borderSide,
        ),
      ),
      extensions: [
        MindThemeExtension(
          useMonoLabels: settings.useMonoLabels,
          gridDotAlpha: isAmoled ? 0.55 : 0.65,
          isAmoled: isAmoled,
          monoFontFamily: monoFont,
        ),
      ],
    );
  }

  static ColorScheme _applyAmoledSurfaces(ColorScheme base) {
    return base.copyWith(
      surface: amoledBlack,
      surfaceContainerLowest: amoledBlack,
      surfaceContainerLow: amoledBlack,
      surfaceContainer: const Color(0xFF070709),
      surfaceContainerHigh: amoledBlack,
      surfaceContainerHighest: const Color(0xFF141418),
      outline: const Color(0xFF5A5A66),
      outlineVariant: const Color(0xFF2E2E36),
    );
  }

  static ColorScheme _buildNothingScheme({
    required Brightness brightness,
    required NothingAccent accent,
    required bool isAmoled,
  }) {
    final isRed = accent == NothingAccent.signalRed;

    if (brightness == Brightness.dark) {
      final base = ColorScheme.fromSeed(
        seedColor: isRed ? const Color(0xFFD71921) : const Color(0xFF909096),
        brightness: Brightness.dark,
      );
      return base.copyWith(
        surface: isAmoled ? amoledBlack : const Color(0xFF141417),
        surfaceContainerLowest:
            isAmoled ? amoledBlack : const Color(0xFF0F0F12),
        surfaceContainerLow: isAmoled ? amoledBlack : const Color(0xFF1B1B1F),
        surfaceContainer:
            isAmoled ? const Color(0xFF070709) : const Color(0xFF212126),
        surfaceContainerHigh:
            isAmoled ? amoledBlack : const Color(0xFF292930),
        surfaceContainerHighest:
            isAmoled ? const Color(0xFF141418) : const Color(0xFF33333B),
        onSurface: const Color(0xFFF3F3F5),
        onSurfaceVariant: const Color(0xFFA7A7B2),
        outline: isAmoled ? const Color(0xFF5A5A66) : const Color(0xFF72727E),
        outlineVariant:
            isAmoled ? const Color(0xFF2E2E36) : const Color(0xFF3D3D47),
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
