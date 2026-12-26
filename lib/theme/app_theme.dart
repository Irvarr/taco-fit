// lib/theme/app_theme.dart
//
// Every colour, radius and text style in the app, light and dark. Screens read
// Theme.of(context) and MacroColors; none of them contains a hex value.
//
// Macro colours were checked for colour-blind separation and for contrast
// against the card surface in both modes. They mark bars and dots only; text
// stays in the text colours, and every macro is also named in words.

import 'package:material_ui/material_ui.dart';

class AppTheme {
  const AppTheme._();

  static const Color _brand = Color(0xFFE8622A);

  static ThemeData light() => _build(
    ColorScheme.fromSeed(seedColor: _brand).copyWith(
      // Darker than the brand orange, so it is readable as text on every
      // surface it is used on, and white is readable on it.
      primary: const Color(0xFFA63A12),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFFFDBCF),
      onPrimaryContainer: const Color(0xFF7A2706),
      surface: const Color(0xFFF6F3F1),
      onSurface: const Color(0xFF1F1B19),
      onSurfaceVariant: const Color(0xFF5F5753),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFFCFAF9),
      surfaceContainerHigh: const Color(0xFFEFEAE7),
      surfaceContainerHighest: const Color(0xFFE8E2DF),
      outlineVariant: const Color(0xFFE2DBD7),
    ),
    const MacroColors(
      protein: Color(0xFF4454B8),
      carbs: Color(0xFFB26A00),
      fat: Color(0xFF008C7E),
    ),
  );

  static ThemeData dark() => _build(
    ColorScheme.fromSeed(
      seedColor: _brand,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFFF9B73),
      onPrimary: const Color(0xFF4A1500),
      primaryContainer: const Color(0xFF6B2A10),
      onPrimaryContainer: const Color(0xFFFFDBCF),
      surface: const Color(0xFF151312),
      onSurface: const Color(0xFFEFE8E5),
      onSurfaceVariant: const Color(0xFFBDB2AD),
      surfaceContainerLowest: const Color(0xFF211F1E),
      surfaceContainerLow: const Color(0xFF211F1E),
      surfaceContainer: const Color(0xFF1C1A19),
      surfaceContainerHigh: const Color(0xFF302C2A),
      surfaceContainerHighest: const Color(0xFF3B3634),
      outlineVariant: const Color(0xFF3D3836),
    ),
    const MacroColors(
      protein: Color(0xFF7C8CEE),
      carbs: Color(0xFFD08A1E),
      fat: Color(0xFF2FA99A),
    ),
  );

  static ThemeData _build(ColorScheme scheme, MacroColors macros) {
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[macros],
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        centerTitle: false,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLowest,
        clipBehavior: Clip.antiAlias,
        shape: shape,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 52)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.primaryContainer,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
    );
  }
}

/// Bar colours for the three macros. Always shown beside the macro's name.
class MacroColors extends ThemeExtension<MacroColors> {
  final Color protein;
  final Color carbs;
  final Color fat;

  const MacroColors({
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  static MacroColors of(BuildContext context) =>
      Theme.of(context).extension<MacroColors>()!;

  @override
  MacroColors copyWith({Color? protein, Color? carbs, Color? fat}) =>
      MacroColors(
        protein: protein ?? this.protein,
        carbs: carbs ?? this.carbs,
        fat: fat ?? this.fat,
      );

  @override
  MacroColors lerp(MacroColors? other, double t) => other == null
      ? this
      : MacroColors(
          protein: Color.lerp(protein, other.protein, t)!,
          carbs: Color.lerp(carbs, other.carbs, t)!,
          fat: Color.lerp(fat, other.fat, t)!,
        );
}
