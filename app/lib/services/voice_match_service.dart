// lib/services/voice_match_service.dart — Safe beta voice alias enrollment
// =========================================================================
// Voice Match (beta — NOT secure authentication):
//   Asks the user to say the wake phrase 3 times and stores ONLY the
//   recognized text variants (how the phone's recognizer hears that person's
//   accent) as extra wake aliases for that user.
//   Never stores audio or voice embeddings, and never used as the only lock.

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

const _kVoiceMatchMap = 'vl_voice_match_aliases_v1';

class VoiceMatchService {
  /// Returns a map of username -> list of enrolled text variants.
  static Future<Map<String, List<String>>> getAllEnrollments() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kVoiceMatchMap);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return decoded.map(
      (k, v) => MapEntry(k, (v as List).map((e) => e.toString()).toList()),
    );
  }

  /// Returns all extra aliases across all enrolled users for stripWake().
  static Future<List<String>> getAllExtraAliases() async {
    final all = await getAllEnrollments();
    final result = <String>{};
    for (final variants in all.values) {
      result.addAll(variants);
    }
    return result.toList();
  }

  /// Saves recognized wake-word text variants for [username].
  static Future<void> saveForUser(String username, List<String> variants) async {
    final all = await getAllEnrollments();
    final cleaned = variants
        .map((v) => v.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), ' ').trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    all[username] = cleaned;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kVoiceMatchMap, jsonEncode(all));
  }

  /// Removes enrolled variants for [username].
  static Future<void> removeUser(String username) async {
    final all = await getAllEnrollments();
    all.remove(username);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kVoiceMatchMap, jsonEncode(all));
  }
}
