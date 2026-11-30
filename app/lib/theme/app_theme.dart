// lib/theme/app_theme.dart — Strict B&W design system for VoiceLedger
// ===========================================================================
// Palette (strict 4-colour B&W, all pairs verified >= 4.5:1 in tools/contrast_check.py):
//   • #FFFFFF (white)
//   • #000000 (black)
//   • #595959 (mid-dark grey — 7.00:1 on #FFFFFF)
//   • #E6E6E6 (light grey    — 16.86:1 with #000000)
//
// Exact inverse dark mode:
//   • Light: bg #FFFFFF, surface #FFFFFF, card/subtle #E6E6E6, text #000000, muted #595959
//   • Dark:  bg #000000, surface #000000, card/subtle #595959, text #FFFFFF, muted #E6E6E6
//
// Accessibility rules:
//   • Tap targets: minimum 56 × 56 dp (enforced on all button themes)
//   • Text size:   minimum 16 sp (enforced in _textTheme)
//   • Status:      never colour alone — always pair Icon + Text + Border

import 'package:flutter/material.dart';

const Color kBwWhite = Color(0xFFFFFFFF);
const Color kBwBlack = Color(0xFF000000);
const Color kBwDarkGrey = Color(0xFF595959);
const Color kBwLightGrey = Color(0xFFE6E6E6);

ButtonStyle _elevatedStyle(Color fg, Color bg, Color border) =>
    ElevatedButton.styleFrom(
      foregroundColor: fg,
      backgroundColor: bg,
      minimumSize: const Size(56, 56),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      side: BorderSide(color: border, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );

ButtonStyle _outlinedStyle(Color fg, Color border) =>
    OutlinedButton.styleFrom(
      foregroundColor: fg,
      minimumSize: const Size(56, 56),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      side: BorderSide(color: border, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );

ButtonStyle _textBtnStyle(Color fg) => TextButton.styleFrom(
      foregroundColor: fg,
      minimumSize: const Size(56, 56),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    );

IconButtonThemeData _iconBtnTheme(Color fg) => IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: fg,
        minimumSize: const Size(56, 56),
      ),
    );

TextTheme _textTheme(Color base, Color muted) => TextTheme(
      bodyLarge: TextStyle(fontSize: 16, color: base),
      bodyMedium: TextStyle(fontSize: 16, color: base),
      bodySmall: TextStyle(fontSize: 16, color: muted),
      labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: base),
      labelMedium: TextStyle(fontSize: 16, color: muted),
      titleSmall: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: base),
      titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: base),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: base),
      headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: base),
      headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: base),
    );

// ---------------------------------------------------------------------------
// Light theme (#FFFFFF background, #000000 primary/text, #595959, #E6E6E6)
// ---------------------------------------------------------------------------

final ThemeData lightTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.light,
  colorScheme: const ColorScheme(
    brightness: Brightness.light,
    primary: kBwBlack,
    onPrimary: kBwWhite,
    primaryContainer: kBwLightGrey,
    onPrimaryContainer: kBwBlack,
    secondary: kBwDarkGrey,
    onSecondary: kBwWhite,
    secondaryContainer: kBwLightGrey,
    onSecondaryContainer: kBwBlack,
    tertiary: kBwDarkGrey,
    onTertiary: kBwWhite,
    error: kBwBlack,
    onError: kBwWhite,
    errorContainer: kBwLightGrey,
    onErrorContainer: kBwBlack,
    surface: kBwWhite,
    onSurface: kBwBlack,
    onSurfaceVariant: kBwDarkGrey,
    outline: kBwDarkGrey,
    outlineVariant: kBwLightGrey,
  ),
  scaffoldBackgroundColor: kBwWhite,
  dividerColor: kBwDarkGrey,
  textTheme: _textTheme(kBwBlack, kBwDarkGrey),
  appBarTheme: const AppBarTheme(
    backgroundColor: kBwWhite,
    foregroundColor: kBwBlack,
    elevation: 0,
    centerTitle: true,
    iconTheme: IconThemeData(color: kBwBlack, size: 28),
    titleTextStyle: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.bold,
      color: kBwBlack,
    ),
    shape: Border(bottom: BorderSide(color: kBwDarkGrey, width: 1.5)),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: _elevatedStyle(kBwWhite, kBwBlack, kBwBlack),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: _outlinedStyle(kBwBlack, kBwBlack),
  ),
  textButtonTheme: TextButtonThemeData(
    style: _textBtnStyle(kBwBlack),
  ),
  iconButtonTheme: _iconBtnTheme(kBwBlack),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: kBwWhite,
    border: OutlineInputBorder(
      borderSide: BorderSide(color: kBwDarkGrey, width: 1.5),
    ),
    enabledBorder: OutlineInputBorder(
      borderSide: BorderSide(color: kBwDarkGrey, width: 1.5),
    ),
    focusedBorder: OutlineInputBorder(
      borderSide: BorderSide(color: kBwBlack, width: 2.5),
    ),
    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    labelStyle: TextStyle(fontSize: 16, color: kBwDarkGrey),
  ),
  cardTheme: CardThemeData(
    color: kBwWhite,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: kBwDarkGrey, width: 1.5),
    ),
    margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: kBwWhite,
    indicatorColor: kBwLightGrey,
    iconTheme: WidgetStateProperty.all(const IconThemeData(color: kBwBlack, size: 26)),
    labelTextStyle: WidgetStateProperty.all(
      const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kBwBlack),
    ),
  ),
);

// ---------------------------------------------------------------------------
// Dark theme (exact inverse: #000000 background, #FFFFFF primary/text)
// ---------------------------------------------------------------------------

final ThemeData darkTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  colorScheme: const ColorScheme(
    brightness: Brightness.dark,
    primary: kBwWhite,
    onPrimary: kBwBlack,
    primaryContainer: kBwDarkGrey,
    onPrimaryContainer: kBwWhite,
    secondary: kBwLightGrey,
    onSecondary: kBwBlack,
    secondaryContainer: kBwDarkGrey,
    onSecondaryContainer: kBwWhite,
    tertiary: kBwLightGrey,
    onTertiary: kBwBlack,
    error: kBwWhite,
    onError: kBwBlack,
    errorContainer: kBwDarkGrey,
    onErrorContainer: kBwWhite,
    surface: kBwBlack,
    onSurface: kBwWhite,
    onSurfaceVariant: kBwLightGrey,
    outline: kBwLightGrey,
    outlineVariant: kBwDarkGrey,
  ),
  scaffoldBackgroundColor: kBwBlack,
  dividerColor: kBwLightGrey,
  textTheme: _textTheme(kBwWhite, kBwLightGrey),
  appBarTheme: const AppBarTheme(
    backgroundColor: kBwBlack,
    foregroundColor: kBwWhite,
    elevation: 0,
    centerTitle: true,
    iconTheme: IconThemeData(color: kBwWhite, size: 28),
    titleTextStyle: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.bold,
      color: kBwWhite,
    ),
    shape: Border(bottom: BorderSide(color: kBwLightGrey, width: 1.5)),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: _elevatedStyle(kBwBlack, kBwWhite, kBwWhite),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: _outlinedStyle(kBwWhite, kBwWhite),
  ),
  textButtonTheme: TextButtonThemeData(
    style: _textBtnStyle(kBwWhite),
  ),
  iconButtonTheme: _iconBtnTheme(kBwWhite),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: kBwBlack,
    border: OutlineInputBorder(
      borderSide: BorderSide(color: kBwLightGrey, width: 1.5),
    ),
    enabledBorder: OutlineInputBorder(
      borderSide: BorderSide(color: kBwLightGrey, width: 1.5),
    ),
    focusedBorder: OutlineInputBorder(
      borderSide: BorderSide(color: kBwWhite, width: 2.5),
    ),
    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    labelStyle: TextStyle(fontSize: 16, color: kBwLightGrey),
  ),
  cardTheme: CardThemeData(
    color: kBwBlack,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: kBwLightGrey, width: 1.5),
    ),
    margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: kBwBlack,
    indicatorColor: kBwDarkGrey,
    iconTheme: WidgetStateProperty.all(const IconThemeData(color: kBwWhite, size: 26)),
    labelTextStyle: WidgetStateProperty.all(
      const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kBwWhite),
    ),
  ),
);

// ---------------------------------------------------------------------------
// High-contrast theme (strict B&W inverse with thicker borders)
// ---------------------------------------------------------------------------

final ThemeData highContrastTheme = darkTheme.copyWith(
  cardTheme: CardThemeData(
    color: kBwBlack,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: const BorderSide(color: kBwWhite, width: 2.5),
    ),
    margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
  ),
);
