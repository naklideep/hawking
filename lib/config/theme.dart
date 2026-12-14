
import 'package:flutter/material.dart';

class ThemeConfig {
  ThemeConfig._();

  static const Color primary = Color(0xFF5577D9);
  static const Color secondary = Color(0xFF8A9FE8);
  static const Color background = Color(0xFFF5F7FC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF202B42);
  static const Color textSecondary = Color(0xFF78849A);

  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFE5ECFF),
    onPrimaryContainer: Color(0xFF263F86),
    secondary: secondary,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFEDF0FF),
    onSecondaryContainer: Color(0xFF35477D),
    tertiary: Color(0xFF43A99A),
    onTertiary: Colors.white,
    tertiaryContainer: Color(0xFFDDF5F0),
    onTertiaryContainer: Color(0xFF145B51),
    error: Color(0xFFBA1A1A),
    onError: Colors.white,
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: background,
    onSurface: textPrimary,
    surfaceContainerHighest: Color(0xFFE9EDF5),
    onSurfaceVariant: textSecondary,
    outline: Color(0xFFB8C2D5),
    outlineVariant: Color(0xFFE1E6F0),
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: Color(0xFF303747),
    onInverseSurface: Colors.white,
    inversePrimary: Color(0xFFB8C8FF),
  );

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFB8C8FF),
    onPrimary: Color(0xFF172D69),
    primaryContainer: Color(0xFF354D91),
    onPrimaryContainer: Color(0xFFE1E8FF),
    secondary: Color(0xFFBBC6FF),
    onSecondary: Color(0xFF26366A),
    secondaryContainer: Color(0xFF3D4D83),
    onSecondaryContainer: Color(0xFFDEE3FF),
    tertiary: Color(0xFF80D8C8),
    onTertiary: Color(0xFF003731),
    tertiaryContainer: Color(0xFF005047),
    onTertiaryContainer: Color(0xFF9CF2E2),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF151B2A),
    onSurface: Color(0xFFE8ECF5),
    surfaceContainerHighest: Color(0xFF30394B),
    onSurfaceVariant: Color(0xFFBEC7D9),
    outline: Color(0xFF8994AA),
    outlineVariant: Color(0xFF424C60),
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: Color(0xFFE8ECF5),
    onInverseSurface: Color(0xFF303747),
    inversePrimary: primary,
  );

  static TextTheme _textTheme(ColorScheme scheme) {
    return TextTheme(
      headlineLarge: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        color: scheme.onSurface,
      ),
      headlineMedium: TextStyle(
        fontSize: 25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: scheme.onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        color: scheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        color: scheme.onSurfaceVariant,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  static ThemeData _buildTheme(ColorScheme scheme) {
    final isLight = scheme.brightness == Brightness.light;

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: _textTheme(scheme),

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w800,
          color: scheme.onSurface,
        ),
      ),

      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight
            ? const Color(0xFFEFF2F8)
            : scheme.surfaceContainerHighest,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: scheme.primary,
            width: 1.5,
          ),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        elevation: 5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),

      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  static ThemeData get lightTheme => _buildTheme(_lightScheme);
  static ThemeData get darkTheme => _buildTheme(_darkScheme);
}
