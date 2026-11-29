// lib/screens/splash_screen.dart — Splash / startup screen
// ===========================================================
// What this screen does:
//   Shows the VoiceLedger logo for about 1.5 seconds while checking
//   whether the user is already logged in (token in secure storage).
//
//   • If logged in: navigates to MainShell (the bottom-nav app).
//   • If not:       navigates to OnboardingScreen (first run) or LoginScreen.
//
// Uses setState only — no state management package.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import 'onboarding_screen.dart';
import 'login_screen.dart';
import 'main_shell.dart';

// Key used to remember whether the user has seen the onboarding slides.
const _kOnboardingDone = 'vl_onboarding_done';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    // Wait a moment so the splash logo is visible.
    await Future.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;

    final loggedIn = await AuthService.isLoggedIn();

    if (loggedIn) {
      // Already have a token — go straight to the main app.
      _go(const MainShell());
      return;
    }

    // Check if onboarding has been shown before.
    final prefs        = await SharedPreferences.getInstance();
    final seenBoarding = prefs.getBool(_kOnboardingDone) ?? false;

    if (seenBoarding) {
      _go(const LoginScreen());
    } else {
      _go(const OnboardingScreen());
    }
  }

  void _go(Widget screen) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.primary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // App logo — microphone icon in a large white circle.
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(60),
              ),
              child: Icon(
                Icons.mic,
                size: 64,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'VoiceLedger',
              style: theme.textTheme.headlineLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Dora — your shop assistant',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 48),
            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
