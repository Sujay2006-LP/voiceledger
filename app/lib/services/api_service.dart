// lib/services/api_service.dart — HTTP client for VoiceLedger backend
// =====================================================================
// What this file does:
//   Provides static methods for every backend endpoint.
//   Auth endpoints do not need a token; all others require one.
//   Throws a String error message on HTTP errors (the screens catch this).
//
//   The base URL points to the same origin as the web app (nginx proxies
//   /api/ to the FastAPI container), so no hardcoded port is needed.

import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

class UnauthorizedException implements Exception {
  final String message;
  UnauthorizedException([this.message = 'Session expired. Please sign in again.']);
  @override
  String toString() => message;
}

class ApiService {
  // ---------------------------------------------------------------------------
  // Base URL
  // ---------------------------------------------------------------------------

  // On web: same origin (nginx serves the app and proxies /api/).
  // On Android/iOS: localhost (for local development).
  static String get _base {
    if (kIsWeb) return '';          // relative URLs work on web
    return 'http://localhost:3000'; // Android emulator / device (via nginx)
  }

  // ---------------------------------------------------------------------------
  // HTTP helpers
  // ---------------------------------------------------------------------------

  static Map<String, String> _headers({String? token}) {
    final h = <String, String>{'Content-Type': 'application/json'};
    if (token != null) h['Authorization'] = 'Bearer $token';
    return h;
  }

  static dynamic _parse(http.Response resp) {
    final body = resp.body.isNotEmpty ? jsonDecode(resp.body) : {};
    if (resp.statusCode == 401) {
      final detail = body is Map ? (body['detail'] ?? 'Unauthorized') : 'Unauthorized';
      throw UnauthorizedException(detail.toString());
    }
    if (resp.statusCode >= 200 && resp.statusCode < 300) return body;
    // Extract detail field if present (FastAPI format).
    final detail = body is Map ? (body['detail'] ?? resp.body) : resp.body;
    throw detail is String ? detail : jsonEncode(detail);
  }

  /// Tiny offline preview parser — NEVER saves anything to the DB.
  static Map<String, dynamic> offlineParse(String text) {
    final lower = text.toLowerCase();
    final numMatch = RegExp(r'\b\d+(\.\d+)?\b').firstMatch(lower);
    final intent = lower.contains('baaki') || lower.contains('kitna')
        ? 'query_or_credit'
        : (lower.contains('diya') || lower.contains('paid')
            ? 'sale_or_payment'
            : 'unknown');
    return {
      'intent_guess': intent,
      'number_found': numMatch?.group(0),
      'note': 'Offline preview only — nothing saved.',
    };
  }

  // ---------------------------------------------------------------------------
  // Auth endpoints (no token required)
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/auth/login'),
      headers: _headers(),
      body:    jsonEncode({'username': username, 'password': password}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<void> logout({required String token}) async {
    await http.post(
      Uri.parse('$_base/api/auth/logout'),
      headers: _headers(token: token),
    );
  }

  static Future<Map<String, dynamic>> register({
    required String username,
    required String name,
    required String password,
    String? token, // null for first registration; owner token for adding staff
  }) async {
    final url   = token == null
        ? '$_base/api/auth/register'
        : '$_base/api/users';
    final resp  = await http.post(
      Uri.parse(url),
      headers: _headers(token: token),
      body:    jsonEncode({'username': username, 'name': name, 'password': password}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> me({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/auth/me'),
      headers: _headers(token: token),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<void> changePassword({
    required String token,
    required String oldPassword,
    required String newPassword,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/auth/change-password'),
      headers: _headers(token: token),
      body:    jsonEncode({'old_password': oldPassword, 'new_password': newPassword}),
    );
    _parse(resp);
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> getSettings({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/settings'),
      headers: _headers(token: token),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> updateSettings({
    required String token,
    required Map<String, dynamic> updates,
  }) async {
    final resp = await http.put(
      Uri.parse('$_base/api/settings'),
      headers: _headers(token: token),
      body:    jsonEncode(updates),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  // ---------------------------------------------------------------------------
  // Core NLU endpoints (all require token)
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> interpret({
    required String token,
    required String text,
    Map<String, dynamic>? draft,
    String? field,
  }) async {
    final body = <String, dynamic>{'text': text};
    if (draft != null) body['draft'] = draft;
    if (field != null) body['field'] = field;
    final resp = await http.post(
      Uri.parse('$_base/api/interpret'),
      headers: _headers(token: token),
      body:    jsonEncode(body),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> confirm({
    required String token,
    required Map<String, dynamic> draft,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/confirm'),
      headers: _headers(token: token),
      body:    jsonEncode({'draft': draft}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> getState({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/state'),
      headers: _headers(token: token),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<void> reset({required String token}) async {
    final resp = await http.post(
      Uri.parse('$_base/api/reset'),
      headers: _headers(token: token),
    );
    _parse(resp);
  }

  // ---------------------------------------------------------------------------
  // Customers
  // ---------------------------------------------------------------------------

  static Future<List<dynamic>> getCustomers({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/customers'),
      headers: _headers(token: token),
    );
    return _parse(resp) as List<dynamic>;
  }

  static Future<Map<String, dynamic>> createCustomer({
    required String token,
    required String name,
    double balance = 0,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/customers'),
      headers: _headers(token: token),
      body:    jsonEncode({'name': name, 'balance': balance}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> updateCustomer({
    required String token,
    required int id,
    required String name,
  }) async {
    final resp = await http.put(
      Uri.parse('$_base/api/customers/$id'),
      headers: _headers(token: token),
      body:    jsonEncode({'name': name}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<void> deleteCustomer({
    required String token,
    required int id,
  }) async {
    final resp = await http.delete(
      Uri.parse('$_base/api/customers/$id'),
      headers: _headers(token: token),
    );
    _parse(resp);
  }

  static Future<List<dynamic>> getCustomerTransactions({
    required String token,
    required int customerId,
  }) async {
    final resp = await http.get(
      Uri.parse('$_base/api/customers/$customerId/transactions'),
      headers: _headers(token: token),
    );
    return _parse(resp) as List<dynamic>;
  }

  // ---------------------------------------------------------------------------
  // Products
  // ---------------------------------------------------------------------------

  static Future<List<dynamic>> getProducts({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/products'),
      headers: _headers(token: token),
    );
    return _parse(resp) as List<dynamic>;
  }

  static Future<Map<String, dynamic>> createProduct({
    required String token,
    required String name,
    required String unit,
    required double price,
    required double stock,
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/products'),
      headers: _headers(token: token),
      body:    jsonEncode({'name': name, 'unit': unit, 'price': price, 'stock': stock}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> updateProduct({
    required String token,
    required int id,
    required Map<String, dynamic> updates,
  }) async {
    final resp = await http.put(
      Uri.parse('$_base/api/products/$id'),
      headers: _headers(token: token),
      body:    jsonEncode(updates),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  static Future<void> deleteProduct({
    required String token,
    required int id,
  }) async {
    final resp = await http.delete(
      Uri.parse('$_base/api/products/$id'),
      headers: _headers(token: token),
    );
    _parse(resp);
  }

  // ---------------------------------------------------------------------------
  // Reports
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> getReports({
    required String token,
    int days = 7,
  }) async {
    final resp = await http.get(
      Uri.parse('$_base/api/reports/summary?days=$days'),
      headers: _headers(token: token),
    );
    return _parse(resp) as Map<String, dynamic>;
  }

  // ---------------------------------------------------------------------------
  // Users (owner only)
  // ---------------------------------------------------------------------------

  static Future<List<dynamic>> getUsers({required String token}) async {
    final resp = await http.get(
      Uri.parse('$_base/api/users'),
      headers: _headers(token: token),
    );
    return _parse(resp) as List<dynamic>;
  }

  static Future<Map<String, dynamic>> createUser({
    required String token,
    required String username,
    required String name,
    required String password,
    String role = 'staff',
  }) async {
    final resp = await http.post(
      Uri.parse('$_base/api/users'),
      headers: _headers(token: token),
      body:    jsonEncode({'username': username, 'name': name,
                           'password': password, 'role': role}),
    );
    return _parse(resp) as Map<String, dynamic>;
  }
}
