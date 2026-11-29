// lib/main.dart — VoiceLedger app entry point
// =============================================
// Uses setState only (no state management packages).
// Holds app-wide theme (system, light, dark, high_contrast) and language ('en','hi','kn','ta')
// and exposes VoiceLedgerApp.of(context) so SettingsScreen can update them live.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const VoiceLedgerApp());
}

class VoiceLedgerApp extends StatefulWidget {
  const VoiceLedgerApp({super.key});

  /// Simple Inherited/ancestor lookup — pure Flutter, no packages.
  static VoiceLedgerAppState? of(BuildContext context) {
    return context.findAncestorStateOfType<VoiceLedgerAppState>();
  }

  @override
  State<VoiceLedgerApp> createState() => VoiceLedgerAppState();
}

class VoiceLedgerAppState extends State<VoiceLedgerApp> {
  String _themeKey = 'system'; // 'system', 'light', 'dark', 'high_contrast'
  String _language = 'en';     // 'en', 'hi', 'kn', 'ta'

  String get themeKey => _themeKey;
  String get language => _language;

  @override
  void initState() {
    super.initState();
    _loadLocalPrefs();
  }

  Future<void> _loadLocalPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _themeKey = prefs.getString('vl_theme') ?? 'system';
      _language = prefs.getString('vl_language') ?? 'en';
    });
  }

  Future<void> setThemeKey(String key) async {
    setState(() => _themeKey = key);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vl_theme', key);
  }

  Future<void> setLanguage(String lang) async {
    setState(() => _language = lang);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vl_language', lang);
  }

  ThemeMode get _themeMode {
    switch (_themeKey) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
      case 'high_contrast':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeDark = _themeKey == 'high_contrast' ? highContrastTheme : darkTheme;
    final activeLight = _themeKey == 'high_contrast' ? highContrastTheme : lightTheme;

    return MaterialApp(
      title: 'VoiceLedger',
      debugShowCheckedModeBanner: false,
      theme: activeLight,
      darkTheme: activeDark,
      themeMode: _themeMode,
      home: const SplashScreen(),
    );
  }
}
