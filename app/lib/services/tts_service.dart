// lib/services/tts_service.dart — Text-to-speech wrapper (flutter_tts)
// =====================================================================
// Speaks prompts, answers, read-backs, and errors aloud, and awaits
// completion so the hands-free listener can pause while speaking.

import 'package:flutter_tts/flutter_tts.dart';

class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool isSpeaking = false;

  Future<void> _init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setLanguage('en-IN');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {
      // Ignore TTS setup failures on unsupported platforms.
    }
  }

  /// Speak [text] and wait until speaking completes.
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await _init();
    isSpeaking = true;
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {
      // Fallback silently if TTS is unavailable.
    } finally {
      isSpeaking = false;
    }
  }

  Future<void> stop() async {
    isSpeaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
