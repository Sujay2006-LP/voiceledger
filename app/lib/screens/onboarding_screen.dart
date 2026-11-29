// lib/screens/onboarding_screen.dart — 3-slide onboarding shown once
// ====================================================================
// What this screen does:
//   Shows 3 short slides the first time the app is opened.
//   After the user taps "Get started", we set a flag in SharedPreferences
//   so the slides never show again, then navigate to LoginScreen.
//
// Uses setState only — no state management package.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';

const _kOnboardingDone = 'vl_onboarding_done';

// Data for each slide: icon, title, description.
const _slides = [
  _Slide(
    icon: Icons.mic,
    title: 'Talk to Dora',
    body: 'Just say "Hey Dora" and tell her what happened:\n'
        '"Ramesh ko 3 kg rice diya, baaki hai."',
  ),
  _Slide(
    icon: Icons.check_circle_outline,
    title: 'Review before saving',
    body: 'Dora reads back every entry.\n'
        'Confirm with a tap or say "Haan" — nothing is saved without your approval.',
  ),
  _Slide(
    icon: Icons.bar_chart,
    title: 'Your shop at a glance',
    body: 'See today\'s sales, pending payments and low stock —\n'
        'all in one screen, no internet needed.',
  ),
];

class _Slide {
  final IconData icon;
  final String   title;
  final String   body;
  const _Slide({required this.icon, required this.title, required this.body});
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _currentPage  = 0;

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDone, true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLast = _currentPage == _slides.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Slides take up most of the screen.
            Expanded(
              child: PageView.builder(
                controller:   _controller,
                itemCount:    _slides.length,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (context, i) {
                  final slide = _slides[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(slide.icon, size: 100,
                            color: theme.colorScheme.primary),
                        const SizedBox(height: 32),
                        Text(
                          slide.title,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          slide.body,
                          style: theme.textTheme.bodyLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Dot indicators.
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slides.length, (i) {
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
                  width:  _currentPage == i ? 20 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _currentPage == i
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),

            // Navigation buttons.
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Skip — goes straight to login.
                  TextButton(
                    onPressed: _finish,
                    child: const Text('Skip'),
                  ),
                  // Next / Get started.
                  ElevatedButton(
                    onPressed: isLast
                        ? _finish
                        : () => _controller.nextPage(
                              duration: const Duration(milliseconds: 300),
                              curve:    Curves.easeInOut,
                            ),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(140, 56),
                    ),
                    child: Text(isLast ? 'Get started' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
