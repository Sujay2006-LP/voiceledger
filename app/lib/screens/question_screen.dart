// lib/screens/question_screen.dart — Follow-up question screen
// ===============================================================
// One task: display and speak the ONE follow-up question returned by
// /api/interpret, let the user tap a big option button (or type/speak),
// and return the chosen answer string.

import 'package:flutter/material.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import 'listening_screen.dart';

class QuestionScreen extends StatefulWidget {
  final Map<String, dynamic> draft;
  final Map<String, dynamic> issue;
  final TtsService tts;
  final SpeechService speech;

  const QuestionScreen({
    super.key,
    required this.draft,
    required this.issue,
    required this.tts,
    required this.speech,
  });

  @override
  State<QuestionScreen> createState() => _QuestionScreenState();
}

class _QuestionScreenState extends State<QuestionScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    final question = widget.issue['question']?.toString() ?? '';
    if (question.isNotEmpty) {
      widget.tts.speak(question);
    }
  }

  @override
  void dispose() {
    widget.tts.stop();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _speakAnswer() async {
    await widget.tts.stop();
    if (!mounted) return;
    final heard = await Navigator.push<String?>(
      context,
      MaterialPageRoute(
        builder: (_) => ListeningScreen(
          speech: widget.speech,
          prompt: 'Listening for your answer...',
        ),
      ),
    );
    if (heard != null && heard.trim().isNotEmpty && mounted) {
      Navigator.pop(context, heard.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.issue['question']?.toString() ?? 'Please clarify';
    final rawOptions = widget.issue['options'];
    final options = rawOptions is List
        ? rawOptions.map((e) => e.toString()).toList()
        : <String>[];

    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Clarify')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Icon(Icons.help_outline,
                        size: 28, color: theme.colorScheme.onPrimaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        question,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (options.isNotEmpty) ...[
              const Text(
                'Tap an option:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              for (final opt in options) ...[
                SizedBox(
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, opt),
                    child: Text(
                      opt,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],
            const Divider(height: 32),
            TextField(
              controller: _controller,
              style: const TextStyle(fontSize: 18),
              decoration: const InputDecoration(
                labelText: 'Or type your answer',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (val) {
                if (val.trim().isNotEmpty) {
                  Navigator.pop(context, val.trim());
                }
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: ElevatedButton.icon(
                onPressed: () {
                  final val = _controller.text.trim();
                  if (val.isNotEmpty) Navigator.pop(context, val);
                },
                icon: const Icon(Icons.send),
                label: const Text('Send Answer', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: _speakAnswer,
                icon: const Icon(Icons.mic),
                label: const Text('Speak Answer', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: TextButton.icon(
                onPressed: () => Navigator.pop(context, null),
                icon: const Icon(Icons.close),
                label: const Text('Cancel', style: TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
