// lib/services/tts_service.dart — Text-to-speech wrapper (flutter_tts)
// =====================================================================
// Speaks prompts, answers, read-backs, and errors aloud, and awaits
// completion so the hands-free listener can pause while speaking.
// Respects Settings: voiceEnabled and speechRate.

import 'package:flutter_tts/flutter_tts.dart';

class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool isSpeaking = false;
  bool enabled = true;
  double _speechRate = 0.5;

  Future<void> _init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setLanguage('en-IN');
      await _tts.setSpeechRate(_speechRate);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {
      // Ignore TTS setup failures on unsupported platforms.
    }
  }

  /// Update speech rate from Settings (0.5..1.5 UI scale mapped to TTS 0.25..0.85).
  Future<void> setSpeechRate(double uiRate) async {
    _speechRate = (uiRate * 0.5).clamp(0.25, 0.9);
    try {
      await _tts.setSpeechRate(_speechRate);
    } catch (_) {}
  }

  /// Speak [text] and wait until speaking completes.
  Future<void> speak(String text) async {
    if (!enabled || text.trim().isEmpty) return;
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
