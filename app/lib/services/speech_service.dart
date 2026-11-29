// lib/services/speech_service.dart — Microphone speech-to-text wrapper
// =====================================================================
// Wraps `speech_to_text` with simple methods for one-shot listening and
// hands-free wake-word listening. Does not store any audio.

import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

class SpeechService {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  bool _available = false;

  bool get isAvailable => _available;
  bool get isListening => _speech.isListening;

  /// Initialise speech recognition once. Returns true if speech recognition
  /// is supported and permitted on this device/browser.
  Future<bool> initialize() async {
    if (_initialized) return _available;
    try {
      _available = await _speech.initialize(
        onError: (_) {},
        onStatus: (_) {},
      );
    } catch (_) {
      _available = false;
    }
    _initialized = true;
    return _available;
  }

  /// Start listening and invoke [onResult] with recognized text and whether
  /// it is the final result. Optionally invoke [onDone] if recognition stops.
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    String localeId = 'hi-IN',
    Duration listenFor = const Duration(seconds: 12),
    Duration pauseFor = const Duration(seconds: 2),
  }) async {
    final ok = await initialize();
    if (!ok) return false;

    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        onResult(result.recognizedWords, result.finalResult);
      },
      localeId: localeId,
      listenFor: listenFor,
      pauseFor: pauseFor,
      listenMode: stt.ListenMode.confirmation,
      cancelOnError: false,
      partialResults: true,
    );
    return true;
  }

  Future<void> stopListening() async {
    if (_speech.isListening) {
      await _speech.stop();
    }
  }

  Future<void> cancel() async {
    if (_speech.isListening) {
      await _speech.cancel();
    }
  }
}
