import 'package:material_ui/material_ui.dart';

/// Brand palette sampled directly from the official innerFrench website & podcast artwork.
class InnerFrenchColors {
  InnerFrenchColors._();

  static const Color cobalt = Color(0xFF093493);
  static const Color cobaltBright = Color(0xFF285AD6);
  static const Color cobaltDeep = Color(0xFF072163);
  static const Color periwinkle = Color(0xFF8498CA);

  static const Color cream = Color(0xFFF6F5F0);
  static const Color creamElevated = Color(0xFFEBE8DF);
  static const Color paperWhite = Color(0xFFFFFFFF);

  static const Color rose = Color(0xFFCE808D);
  static const Color mint = Color(0xFF6DCBA9);
  static const Color amber = Color(0xFFE0A458);

  // Spotify-inspired deep midnight editorial surfaces tinted with innerFrench ink
  static const Color midnight = Color(0xFF0D1018);
  static const Color midnightCard = Color(0xFF151A28);
  static const Color midnightElevated = Color(0xFF1F263A);
  static const Color ink = Color(0xFF1A1C24);
}

class InnerFrenchTheme {
  InnerFrenchTheme._();

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: InnerFrenchColors.mint,
      onPrimary: InnerFrenchColors.midnight,
      primaryContainer: InnerFrenchColors.cobalt,
      onPrimaryContainer: InnerFrenchColors.cream,
      secondary: InnerFrenchColors.rose,
      onSecondary: InnerFrenchColors.midnight,
      secondaryContainer: InnerFrenchColors.midnightElevated,
      onSecondaryContainer: InnerFrenchColors.cream,
      tertiary: InnerFrenchColors.amber,
      surface: InnerFrenchColors.midnight,
      onSurface: InnerFrenchColors.cream,
      onSurfaceVariant: InnerFrenchColors.periwinkle,
      surfaceContainerLow: InnerFrenchColors.midnightCard,
      surfaceContainer: InnerFrenchColors.midnightCard,
      surfaceContainerHigh: InnerFrenchColors.midnightElevated,
      surfaceContainerHighest: Color(0xFF2A324B),
      outline: Color(0xFF313B57),
      outlineVariant: Color(0xFF232B40),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: InnerFrenchColors.midnight,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: InnerFrenchColors.cream,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: InnerFrenchColors.midnightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: InnerFrenchColors.mint,
        inactiveTrackColor: InnerFrenchColors.periwinkle.withValues(alpha: 0.25),
        thumbColor: InnerFrenchColors.cream,
        overlayColor: InnerFrenchColors.mint.withValues(alpha: 0.2),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: InnerFrenchColors.midnightElevated,
        selectedColor: InnerFrenchColors.cobalt,
        labelStyle: const TextStyle(
          color: InnerFrenchColors.cream,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: InnerFrenchColors.midnightElevated,
        contentTextStyle: const TextStyle(color: InnerFrenchColors.cream),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  static ThemeData get light {
    const scheme = ColorScheme.light(
      primary: InnerFrenchColors.cobalt,
      onPrimary: InnerFrenchColors.cream,
      primaryContainer: Color(0xFFDCE4FA),
      onPrimaryContainer: InnerFrenchColors.cobaltDeep,
      secondary: InnerFrenchColors.rose,
      onSecondary: InnerFrenchColors.paperWhite,
      secondaryContainer: InnerFrenchColors.creamElevated,
      onSecondaryContainer: InnerFrenchColors.ink,
      tertiary: InnerFrenchColors.mint,
      surface: InnerFrenchColors.cream,
      onSurface: InnerFrenchColors.ink,
      onSurfaceVariant: Color(0xFF56607A),
      surfaceContainerLow: InnerFrenchColors.paperWhite,
      surfaceContainer: InnerFrenchColors.paperWhite,
      surfaceContainerHigh: InnerFrenchColors.creamElevated,
      surfaceContainerHighest: Color(0xFFE0DCD0),
      outline: Color(0xFFC8C5BA),
      outlineVariant: Color(0xFFE4E1D6),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: InnerFrenchColors.cream,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: InnerFrenchColors.cobalt,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: InnerFrenchColors.paperWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE6E3D8)),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: InnerFrenchColors.cobalt,
        inactiveTrackColor: InnerFrenchColors.periwinkle.withValues(alpha: 0.3),
        thumbColor: InnerFrenchColors.cobalt,
        overlayColor: InnerFrenchColors.cobalt.withValues(alpha: 0.16),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: InnerFrenchColors.creamElevated,
        selectedColor: InnerFrenchColors.cobalt,
        labelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: InnerFrenchColors.cobaltDeep,
        contentTextStyle: const TextStyle(color: InnerFrenchColors.cream),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
