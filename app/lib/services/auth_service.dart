// lib/services/auth_service.dart — Token storage and session management
// ========================================================================
// What this file does:
//   • Stores the session token securely using flutter_secure_storage.
//   • Stores "remember me" preference using shared_preferences.
//   • Provides login(), logout(), getToken(), getUser() helpers that
//     all screens in the app call.
//   • Tokens are NEVER printed to the console or logs.
//
// No state management package — the app uses setState() only.

import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

// Key names used in secure storage and shared prefs.
const _kToken    = 'vl_token';       // stored in flutter_secure_storage
const _kUser     = 'vl_user';        // stored in shared_preferences (non-sensitive)
const _kRemember = 'vl_remember_me'; // bool in shared_preferences

class AuthService {
  // flutter_secure_storage encrypts data on-device (Keystore / Keychain / web).
  static const _storage = FlutterSecureStorage();

  // ---------------------------------------------------------------------------
  // Login
  // ---------------------------------------------------------------------------

  /// Call the API, store the token and user info, return the user map.
  /// Throws a String error message on failure.
  static Future<Map<String, dynamic>> login({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    final data = await ApiService.login(username: username, password: password);

    // Store token securely — never log it.
    await _storage.write(key: _kToken, value: data['token'] as String);

    // Store user info (non-sensitive) so we can show name without an API call.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUser, jsonEncode(data['user']));
    await prefs.setBool(_kRemember, rememberMe);

    return data['user'] as Map<String, dynamic>;
  }

  // ---------------------------------------------------------------------------
  // Logout
  // ---------------------------------------------------------------------------

  /// Call the API logout endpoint, then clear all local state.
  static Future<void> logout() async {
    final token = await getToken();
    if (token != null) {
      try {
        await ApiService.logout(token: token);
      } catch (_) {
        // Even if the server call fails, clear local state.
      }
    }
    await _storage.delete(key: _kToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUser);
    // Keep rememberMe preference so the checkbox stays set next time.
  }

  // ---------------------------------------------------------------------------
  // Token access
  // ---------------------------------------------------------------------------

  /// Returns the stored token, or null if not logged in.
  static Future<String?> getToken() async {
    return await _storage.read(key: _kToken);
  }

  // ---------------------------------------------------------------------------
  // User info (cached from last login)
  // ---------------------------------------------------------------------------

  /// Returns the cached user map (id, username, name, role), or null.
  static Future<Map<String, dynamic>?> getCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_kUser);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  /// Returns true if the user chose "remember me" last time.
  static Future<bool> isRemembered() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kRemember) ?? false;
  }

  /// Returns true if a token exists in secure storage.
  static Future<bool> isLoggedIn() async {
    final token = await _storage.read(key: _kToken);
    return token != null && token.isNotEmpty;
  }
}
