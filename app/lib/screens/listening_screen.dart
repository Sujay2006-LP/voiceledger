// lib/screens/listening_screen.dart — "I'm listening..." screen
// =================================================================
// One task: capture a single spoken sentence from the microphone and
// return the transcript string (or null if cancelled).

import 'package:flutter/material.dart';
import '../services/speech_service.dart';

class ListeningScreen extends StatefulWidget {
  final SpeechService speech;
  final String prompt;
  final Duration listenFor;
  final Duration pauseFor;

  const ListeningScreen({
    super.key,
    required this.speech,
    this.prompt = "I'm listening...",
    this.listenFor = const Duration(seconds: 8),
    this.pauseFor = const Duration(milliseconds: 1800),
  });

  @override
  State<ListeningScreen> createState() => _ListeningScreenState();
}

class _ListeningScreenState extends State<ListeningScreen> {
  String _heard = '';
  bool _unavailable = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final started = await widget.speech.startListening(
      listenFor: widget.listenFor,
      pauseFor: widget.pauseFor,
      onResult: (text, isFinal) {
        if (!mounted || _finished) return;
        setState(() {
          _heard = text;
        });
        if (isFinal && text.trim().isNotEmpty) {
          _finish(text.trim());
        }
      },
    );

    if (!started && mounted) {
      setState(() {
        _unavailable = true;
      });
    }
  }

  Future<void> _finish(String? result) async {
    if (_finished) return;
    _finished = true;
    await widget.speech.stopListening();
    if (mounted) {
      Navigator.pop(context, result);
    }
  }

  @override
  void dispose() {
    widget.speech.stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Listening')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_unavailable) ...[
              const Icon(Icons.mic_off, size: 72, color: Colors.red),
              const SizedBox(height: 16),
              const Text(
                'Voice is not available here, type instead',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, null),
                  child: const Text('Back', style: TextStyle(fontSize: 18)),
                ),
              ),
            ] else ...[
              const Center(
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: CircularProgressIndicator(strokeWidth: 6),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                widget.prompt,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.black54),
                ),
                child: Text(
                  _heard.isEmpty ? 'Speak now...' : _heard,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, color: Colors.black),
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _heard.trim().isEmpty
                      ? null
                      : () => _finish(_heard.trim()),
                  icon: const Icon(Icons.check),
                  label: const Text('Use This', style: TextStyle(fontSize: 18)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  onPressed: () => _finish(null),
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
