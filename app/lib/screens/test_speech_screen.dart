// lib/screens/test_speech_screen.dart — Sample sentences & wake-word tester
// =========================================================================
// One task: allow testing without a microphone via tappable sample sentences
// and a "Test wake word" input that exercises stripWake().

import 'package:flutter/material.dart';
import '../services/wake_word.dart';

class TestSpeechScreen extends StatefulWidget {
  const TestSpeechScreen({super.key});

  @override
  State<TestSpeechScreen> createState() => _TestSpeechScreenState();
}

class _TestSpeechScreenState extends State<TestSpeechScreen> {
  final TextEditingController _wakeCtrl = TextEditingController(
    text: 'Hey Munimji Ramesh ko 2 kg rice diya baaki',
  );
  String? _wakeOutput;

  static const List<String> _samples = [
    'Ramesh ko 2 kg rice diya baaki',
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
        _wakeOutput = 'Result: "" (only name said -> app says "Haan ji?")';
      } else {
        _wakeOutput = 'Result: "$stripped"';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Test Speech & Wake Word')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Tap a sample sentence to run it:',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          for (final sample in _samples) ...[
            SizedBox(
              height: 56,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context, {'type': 'command', 'text': sample});
                },
                child: Text(
                  sample,
                  style: const TextStyle(fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          const Divider(height: 32),
          const Text(
            'Test Wake Word ("Munimji")',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _wakeCtrl,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(
              labelText: 'Type what was heard',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: _runWakeTest,
              icon: const Icon(Icons.hearing),
              label: const Text(
                'Test wake word',
                style: TextStyle(fontSize: 18),
              ),
            ),
          ),
          if (_wakeOutput != null) ...[
            const SizedBox(height: 12),
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _wakeOutput!,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 56,
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pop(context, {
                    'type': 'wake',
                    'text': _wakeCtrl.text,
                  });
                },
                child: const Text(
                  'Simulate Wake Word in Home',
                  style: TextStyle(fontSize: 18),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
