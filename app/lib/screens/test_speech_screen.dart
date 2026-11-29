// lib/screens/test_speech_screen.dart — Sample sentences & wake-word tester
// =========================================================================
// Allows testing without a microphone via tappable sample sentences
// and a "Test wake word" input that exercises stripWake() for "Dora".

import 'package:flutter/material.dart';
import '../services/wake_word.dart';

class TestSpeechScreen extends StatefulWidget {
  const TestSpeechScreen({super.key});

  @override
  State<TestSpeechScreen> createState() => _TestSpeechScreenState();
}

class _TestSpeechScreenState extends State<TestSpeechScreen> {
  final TextEditingController _wakeCtrl = TextEditingController(
    text: 'Hey Dora, Ramesh ka kitna baaki hai',
  );
  String? _wakeOutput;

  static const List<String> _samples = [
    'Ramesh ko 3 kilo rice diya, 240 rupaye, baaki hai',
    'Suresh ne 200 rupees diya',
    'Ramesh ka kitna baaki hai',
    'Tea kitna hai',
    'Aaj ki bikri kitni hui',
    'Priya ko 1 kg sugar diya paid',
  ];

  @override
  void dispose() {
    _wakeCtrl.dispose();
    super.dispose();
  }

  void _runWakeTest() {
    final stripped = stripWake(_wakeCtrl.text);
    setState(() {
      if (stripped == null) {
        _wakeOutput = 'Result: null (no wake word detected)';
      } else if (stripped.isEmpty) {
        _wakeOutput = 'Result: "" (only name said -> Dora says "Haan ji?")';
      } else {
        _wakeOutput = 'Result: "$stripped"';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Test Speech & Wake Word')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Tap a sample sentence to run it:',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          for (final sample in _samples) ...[
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context, {'type': 'command', 'text': sample});
              },
              child: Text(
                sample,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 8),
          ],
          const Divider(height: 32),
          Text(
            'Test Wake Word ("Hey Dora")',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _wakeCtrl,
            decoration: const InputDecoration(
              labelText: 'Type what was heard',
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _runWakeTest,
            icon: const Icon(Icons.hearing),
            label: const Text('Test wake word'),
          ),
          if (_wakeOutput != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _wakeOutput!,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () {
                Navigator.pop(context, {
                  'type': 'wake',
                  'text': _wakeCtrl.text,
                });
              },
              child: const Text('Simulate Wake Word with Dora'),
            ),
          ],
        ],
      ),
    );
  }
}
