// lib/screens/voice_match_screen.dart — Phase 5: Voice Match (beta)
// ===================================================================
// Safe text-alias version:
//   • Asks the user to say (or type) the wake phrase 3 times.
//   • Stores ONLY the recognized text variants (how the phone's speech
//     recognizer hears that person's accent) as extra wake aliases.
//   • Shows a list of enrolled people & their aliases.
//   • Clearly labelled "Voice match (beta)" and warns that this helps
//     recognition — it is NOT secure authentication and does NOT prove
//     who is speaking.

import 'package:flutter/material.dart';
import '../services/speech_service.dart';
import '../services/voice_match_service.dart';
import 'listening_screen.dart';

class VoiceMatchScreen extends StatefulWidget {
  final String currentUsername;

  const VoiceMatchScreen({super.key, required this.currentUsername});

  @override
  State<VoiceMatchScreen> createState() => _VoiceMatchScreenState();
}

class _VoiceMatchScreenState extends State<VoiceMatchScreen> {
  final SpeechService _speech = SpeechService();
  final List<String> _captured = [];
  final _manualCtrl = TextEditingController();
  Map<String, List<String>> _enrollments = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final all = await VoiceMatchService.getAllEnrollments();
    if (mounted) {
      setState(() {
        _enrollments = all;
        _loading = false;
      });
    }
  }

  Future<void> _captureOne() async {
    final heard = await Navigator.push<String?>(
      context,
      MaterialPageRoute(
        builder: (_) => ListeningScreen(
          speech: _speech,
          prompt: 'Say "Hey Dora" (${_captured.length + 1} of 3)',
          listenFor: const Duration(seconds: 6),
          pauseFor: const Duration(milliseconds: 1500),
        ),
      ),
    );
    if (heard != null && heard.trim().isNotEmpty && mounted) {
      _addVariant(heard.trim());
    }
  }

  void _addVariant(String raw) {
    // Strip optional filler so we store the wake-name variant itself.
    final cleaned = raw
        .toLowerCase()
        .replaceAll(RegExp(r'^(hey|hi|hii|ok|okay|arre)\s+'), '')
        .trim();
    if (cleaned.isEmpty) return;
    setState(() => _captured.add(cleaned));
  }

  Future<void> _saveEnrollment() async {
    if (_captured.length < 3) return;
    await VoiceMatchService.saveForUser(widget.currentUsername, _captured);
    _captured.clear();
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice match aliases saved!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Voice Match (beta)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Honest security disclaimer
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline,
                      color: theme.colorScheme.onSecondaryContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Voice match (beta): This is NOT secure authentication — '
                      'a recording could fool it. It stores only the recognized '
                      'text variants of how your phone hears you say "Dora" to '
                      'help recognition. No audio or voice embeddings are stored.',
                      style: TextStyle(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Enroll "${widget.currentUsername}" (${_captured.length}/3):',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _captured.length >= 3 ? null : _captureOne,
            icon: const Icon(Icons.mic),
            label: Text('Speak "Hey Dora" (${_captured.length}/3)'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _manualCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Or type heard variant (e.g. hey doraa)',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  if (_manualCtrl.text.trim().isNotEmpty) {
                    _addVariant(_manualCtrl.text.trim());
                    _manualCtrl.clear();
                  }
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(80, 56),
                ),
                child: const Text('Add'),
              ),
            ],
          ),
          if (_captured.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final v in _captured) Chip(label: Text(v)),
              ],
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _captured.length >= 3 ? _saveEnrollment : null,
              child: const Text('Save 3 Variants'),
            ),
          ],
          const Divider(height: 32),
          Text('Enrolled People', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_enrollments.isEmpty && !_loading)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No voice match enrollments yet.'),
              ),
            )
          else
            for (final entry in _enrollments.entries)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.record_voice_over),
                  title: Text(entry.key),
                  subtitle: Text('Aliases: ${entry.value.join(", ")}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await VoiceMatchService.removeUser(entry.key);
                      await _load();
                    },
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
