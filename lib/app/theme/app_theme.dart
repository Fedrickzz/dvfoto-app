import 'package:flutter/material.dart';

ThemeData buildAppTheme() {
  const lensBlue = Color(0xFF166CA8);
  const waterBlue = Color(0xFF5CB3E6);
  const terrainGreen = Color(0xFF7D9163);
  const lensBlack = Color(0xFF101417);
  const paperWhite = Color(0xFFF6F7F5);
  const paperLine = Color(0xFFDDE3DF);

  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: lensBlue,
      brightness: Brightness.light,
    ).copyWith(
      primary: lensBlue,
      onPrimary: Colors.white,
      secondary: terrainGreen,
      tertiary: waterBlue,
      surface: Colors.white,
      onSurface: lensBlack,
      outline: paperLine,
    ),
    scaffoldBackgroundColor: paperWhite,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: lensBlack,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: lensBlack,
        fontSize: 22,
        fontWeight: FontWeight.w800,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shadowColor: lensBlack.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: paperLine),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: paperLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: paperLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: lensBlue, width: 1.6),
      ),
      prefixIconColor: terrainGreen,
      labelStyle: const TextStyle(fontSize: 17),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(64),
        backgroundColor: lensBlue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: paperLine,
        disabledForegroundColor: lensBlack.withValues(alpha: 0.45),
        elevation: 1,
        shadowColor: lensBlue.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: lensBlue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: paperLine,
        disabledForegroundColor: lensBlack.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: lensBlue,
        side: const BorderSide(color: paperLine),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.selected) ? lensBlue : Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.selected)
            ? waterBlue.withValues(alpha: 0.45)
            : paperLine;
      }),
    ),
    iconTheme: const IconThemeData(color: lensBlue),
    dividerTheme: const DividerThemeData(color: paperLine),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      titleMedium: TextStyle(fontSize: 18),
      bodyLarge: TextStyle(fontSize: 17),
    ),
    useMaterial3: true,
  );
}
