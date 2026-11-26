import 'package:flutter/material.dart';

enum DangoTheme { taro, sakura, mochi }

extension DangoThemeX on DangoTheme {
  static const ids = {
    DangoTheme.taro: 'iris',
    DangoTheme.sakura: 'sakura',
    DangoTheme.mochi: 'mochi',
  };
  static const labels = {
    DangoTheme.taro: 'Taro (default)',
    DangoTheme.sakura: 'Sakura',
    DangoTheme.mochi: 'Mochi',
  };
  static const blurbs = {
    DangoTheme.taro: 'Deep purple',
    DangoTheme.sakura: 'Soft pink',
    DangoTheme.mochi: 'Monochrome pearl',
  };
  static const swatches = {
    DangoTheme.taro: Color(0xFF7D6DF0),
    DangoTheme.sakura: Color(0xFFE0B0E0),
    DangoTheme.mochi: Color(0xFFF0F0F0),
  };

  String get id => ids[this]!;
  String get label => labels[this]!;
  String get blurb => blurbs[this]!;
  Color get swatch => swatches[this]!;

  ThemeData build() {
    final scheme = switch (this) {
      DangoTheme.taro => const ColorScheme.dark(
        primary: Color(0xFF897CFF),
        onPrimary: Color(0xFFFFFFFF),
        primaryContainer: Color(0xFF5646DB),
        onPrimaryContainer: Color(0xFFFFFFFF),
        secondary: Color(0xFFB3A8FF),
        secondaryContainer: Color(0xFF202433),
        onSecondaryContainer: Color(0xFFFFFFFF),
        tertiaryContainer: Color(0xFF191C27),
        onTertiaryContainer: Color(0xFFFFFFFF),
        surface: Color(0xFF0C0D12),
        onSurface: Color(0xFFFFFFFF),
        onSurfaceVariant: Color(0xFFB4B4BD),
        surfaceContainerHighest: Color(0xFF202433),
        surfaceContainerHigh: Color(0xFF1B1E29),
        surfaceContainer: Color(0xFF191C27),
        surfaceContainerLow: Color(0xFF13151D),
        outline: Color(0x1FFFFFFF),
        error: Color(0xFFEF4444),
        errorContainer: Color(0xFF5C1A1A),
        onErrorContainer: Color(0xFFFFDAD6),
      ),
      DangoTheme.sakura => const ColorScheme.dark(
        primary: Color(0xFFD9A3D9),
        onPrimary: Color(0xFFFFFFFF),
        primaryContainer: Color(0xFFA978A9),
        onPrimaryContainer: Color(0xFFFFFFFF),
        secondary: Color(0xFFECCBEC),
        secondaryContainer: Color(0xFF2E262F),
        onSecondaryContainer: Color(0xFFF3EAF3),
        tertiaryContainer: Color(0xFF241E26),
        onTertiaryContainer: Color(0xFFF3EAF3),
        surface: Color(0xFF141116),
        onSurface: Color(0xFFF3EAF3),
        onSurfaceVariant: Color(0xFFB3A3B5),
        surfaceContainerHighest: Color(0xFF2E262F),
        surfaceContainerHigh: Color(0xFF262029),
        surfaceContainer: Color(0xFF241E26),
        surfaceContainerLow: Color(0xFF1C171E),
        outline: Color(0x1FFFFFFF),
        error: Color(0xFFEF4444),
        errorContainer: Color(0xFF5C1A1A),
        onErrorContainer: Color(0xFFFFDAD6),
      ),
      DangoTheme.mochi => const ColorScheme.dark(
        primary: Color(0xFFE3E1EE),
        onPrimary: Color(0xFF17171C),
        primaryContainer: Color(0xFFE3E1EE),
        onPrimaryContainer: Color(0xFF17171C),
        secondary: Color(0xFFF4F3FA),
        secondaryContainer: Color(0xFF2B2B32),
        onSecondaryContainer: Color(0xFFF2F2F5),
        tertiaryContainer: Color(0xFF232329),
        onTertiaryContainer: Color(0xFFF2F2F5),
        surface: Color(0xFF131316),
        onSurface: Color(0xFFF2F2F5),
        onSurfaceVariant: Color(0xFFA9A9B3),
        surfaceContainerHighest: Color(0xFF2B2B32),
        surfaceContainerHigh: Color(0xFF242429),
        surfaceContainer: Color(0xFF232329),
        surfaceContainerLow: Color(0xFF1B1B1F),
        outline: Color(0x1FFFFFFF),
        error: Color(0xFFEF4444),
        errorContainer: Color(0xFF5C1A1A),
        onErrorContainer: Color(0xFFFFDAD6),
      ),
    };
    return ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        scrolledUnderElevation: 4,
      ),
      dialogTheme: DialogThemeData(backgroundColor: scheme.surfaceContainerLow),
      cardTheme: CardThemeData(color: scheme.surfaceContainer),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.primary,
          selectedForegroundColor: scheme.onPrimary,
        ),
      ),
      chipTheme: ChipThemeData(
        selectedColor: scheme.primary,
        checkmarkColor: scheme.onPrimary,
      ),
    );
  }
}
