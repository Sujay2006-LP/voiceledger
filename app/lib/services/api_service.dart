// lib/services/api_service.dart — HTTP client for the VoiceLedger backend
// =========================================================================
// Uses API_BASE from --dart-define=API_BASE=... (defaults to '' so relative
// /api/... URLs work automatically behind the nginx reverse proxy).

import 'dart:convert';
import 'package:http/http.dart' as http;

const apiBase = String.fromEnvironment('API_BASE', defaultValue: '');

class ApiException implements Exception {
  final int statusCode;
  final String message;
  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ApiService {
  static const Duration _timeout = Duration(seconds: 8);

  static Map<String, dynamic> _decode(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return json.decode(res.body) as Map<String, dynamic>;
    }
    String msg = res.body;
    try {
      final body = json.decode(res.body);
      if (body is Map && body['detail'] != null) {
        msg = body['detail'].toString();
      }
    } catch (_) {}
    throw ApiException(res.statusCode, msg);
  }

  /// POST /api/interpret {text, draft?, field?}
  /// Returns {kind: 'draft', draft, issue} or {kind: 'query', answer}
  /// or {kind: 'error', code}.
  static Future<Map<String, dynamic>> interpret(
    String text, {
    Map<String, dynamic>? draft,
    String? field,
  }) async {
    final body = <String, dynamic>{'text': text};
    if (draft != null) body['draft'] = draft;
    if (field != null) body['field'] = field;

    final res = await http
        .post(
          Uri.parse('$apiBase/api/interpret'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode(body),
        )
        .timeout(_timeout);
    return _decode(res);
  }

  /// POST /api/confirm {draft} -> {kind: 'saved', state}.
  static Future<Map<String, dynamic>> confirm(
    Map<String, dynamic> draft,
  ) async {
    final res = await http
        .post(
          Uri.parse('$apiBase/api/confirm'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode({'draft': draft}),
        )
        .timeout(_timeout);
    return _decode(res);
  }

  /// GET /api/state
  static Future<Map<String, dynamic>> getState() async {
    final res = await http
        .get(Uri.parse('$apiBase/api/state'))
        .timeout(_timeout);
    return _decode(res);
  }

  /// POST /api/reset
  static Future<Map<String, dynamic>> reset() async {
    final res = await http
        .post(Uri.parse('$apiBase/api/reset'))
        .timeout(_timeout);
    return _decode(res);
  }

  /// Tiny offline parser fallback used ONLY when the API is unreachable.
  /// Never saves anything to the server or local storage.
  static Map<String, dynamic> offlineParse(String text) {
    final lower = text.toLowerCase().trim();
    final numMatch = RegExp(r'\b(\d+(?:\.\d+)?)\b').firstMatch(lower);
    final number = numMatch != null ? numMatch.group(1) : null;

    String guessIntent = 'unknown';
    if (lower.contains('baaki') ||
        lower.contains('balance') ||
        lower.contains('hisaab')) {
      guessIntent = lower.contains('diya') || lower.contains('liya')
          ? 'sale (baaki)'
          : 'balance_query';
    } else if (lower.contains('stock') || lower.contains('kitna hai')) {
      guessIntent = 'stock_query';
    } else if (lower.contains('pay') ||
        lower.contains('payment') ||
        lower.contains('rupees') ||
        lower.contains('rupaye')) {
      guessIntent = 'payment';
    } else if (lower.contains('diya') || lower.contains('liya')) {
      guessIntent = 'sale';
    }

    return {
      'raw': text,
      'intent_guess': guessIntent,
      'number_found': number,
      'note': 'Offline preview only — nothing was saved.',
    };
  }
}
