// lib/screens/onboarding_screen.dart — 4-slide "How it works" onboarding
// ========================================================================
// Shown once to new users (flagged in SharedPreferences).
// Demonstrates the full Dora flow with the exact sample:
//   1. Speak: "Hey Dora, Ramesh ko 3 kilo rice diya, 240 rupaye, baaki"
//   2. Review the confirmation card
//   3. Say "haan" or tap Confirm
//   4. Hear Dora's spoken reply & see your ledger updated
//
// Uses setState only — no state management package.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';

const _kOnboardingDone = 'vl_onboarding_done';

const _slides = [
  _Slide(
    step: 'Step 1 of 4 • How it works',
    icon: Icons.mic,
    title: 'Speak naturally to Dora',
    body: 'Say the wake phrase and your shop entry:\n'
        '"Hey Dora, Ramesh ko 3 kilo rice diya, 240 rupaye, baaki"',
    highlight: 'Hey Dora, Ramesh ko 3 kilo rice diya, 240 rupaye, baaki',
  ),
  _Slide(
    step: 'Step 2 of 4 • How it works',
    icon: Icons.fact_check_outlined,
    title: 'Check the confirmation card',
    body: 'Dora shows a clear card with Customer, Item, Quantity, Amount, and Paid or Baaki.\n'
        'You can edit any field before saving.',
    highlight: 'Customer: Ramesh • Item: rice • Qty: 3 kg • ₹240 • Baaki',
  ),
  _Slide(
    step: 'Step 3 of 4 • How it works',
    icon: Icons.check_circle_outline,
    title: 'Say "Haan" or tap Confirm',
    body: 'Dora reads the entry aloud and listens for 8 seconds.\n'
        'Say "Haan" or tap Confirm. Nothing is ever saved without your approval.',
    highlight: 'Say "Haan" to save  •  Say "Nahi" to cancel',
  ),
  _Slide(
    step: 'Step 4 of 4 • How it works',
    icon: Icons.volume_up_outlined,
    title: 'Spoken reply & instant ledger',
    body: 'Dora confirms aloud ("Done") and updates today\'s revenue, Ramesh\'s udhar, and your remaining stock automatically.',
    highlight: 'Spoken reply: "Done" • Ledger & stock updated',
  ),
];

class _Slide {
  final String step;
  final IconData icon;
  final String title;
  final String body;
  final String highlight;

  const _Slide({
    required this.step,
    required this.icon,
    required this.title,
    required this.body,
    required this.highlight,
  });
}

class OnboardingScreen extends StatefulWidget {
  final bool fromMenu;

  const OnboardingScreen({super.key, this.fromMenu = false});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _currentPage = 0;

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDone, true);
    if (!mounted) return;
    if (widget.fromMenu) {
      Navigator.of(context).pop();
      return;
    }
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
      appBar: AppBar(
        title: const Text('How it works'),
        automaticallyImplyLeading: widget.fromMenu,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: _slides.length,
                    onPageChanged: (i) => setState(() => _currentPage = i),
                    itemBuilder: (context, i) {
                      final slide = _slides[i];
                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: theme.colorScheme.outline,
                                    width: 1.5),
                              ),
                              child: Text(
                                slide.step,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            Container(
                              width: 112,
                              height: 112,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: theme.colorScheme.primaryContainer,
                                border: Border.all(
                                    color: theme.colorScheme.primary, width: 3),
                              ),
                              child: Icon(
                                slide.icon,
                                size: 56,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              slide.title,
                              style: theme.textTheme.headlineSmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              slide.body,
                              style: theme.textTheme.bodyLarge,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    Icon(Icons.format_quote,
                                        color: theme.colorScheme.primary),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        slide.highlight,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // Dot indicators
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(_slides.length, (i) {
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 16),
                      width: _currentPage == i ? 24 : 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: _currentPage == i
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                        border: Border.all(color: theme.colorScheme.outline),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    );
                  }),
                ),

                // Navigation buttons (>= 56px height)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: _finish,
                        child: Text(widget.fromMenu ? 'Close' : 'Skip'),
                      ),
                      ElevatedButton(
                        onPressed: isLast
                            ? _finish
                            : () => _controller.nextPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                ),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(156, 56),
                        ),
                        child: Text(
                          isLast
                              ? (widget.fromMenu ? 'Done' : 'Get started')
                              : 'Next',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
