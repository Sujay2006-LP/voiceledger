// lib/screens/register_screen.dart — Account registration screen
// ===============================================================
// What this screen does:
//   Allows the first user (shop owner) to create their account, OR
//   an already-logged-in owner to add a staff member.
//
//   The backend enforces the rule: only the first registration can proceed
//   without authentication; subsequent ones require an owner token.
//
// Uses setState only — no state management package.

import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import 'login_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl  = TextEditingController();
  final _userCtrl  = TextEditingController();
  final _passCtrl  = TextEditingController();
  final _pass2Ctrl = TextEditingController();

  bool   _obscure  = true;
  bool   _loading  = false;
  String _error    = '';
  String _success  = '';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _pass2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final name  = _nameCtrl.text.trim();
    final user  = _userCtrl.text.trim();
    final pass  = _passCtrl.text;
    final pass2 = _pass2Ctrl.text;

    // Client-side validation.
    if (name.isEmpty || user.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Please fill in all fields.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    if (pass != pass2) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() { _loading = true; _error = ''; _success = ''; });

    try {
      final token = await AuthService.getToken();
      await ApiService.register(
        username: user,
        name:     name,
        password: pass,
        token:    token,  // null for first registration
      );
      setState(() => _success = 'Account created! You can now sign in.');
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Error.
            if (_error.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(children: [
                  Icon(Icons.warning_amber_rounded,
                      color: theme.colorScheme.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error,
                      style: TextStyle(color: theme.colorScheme.onErrorContainer))),
                ]),
              ),
              const SizedBox(height: 16),
            ],

            // Success.
            if (_success.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFD1FAE5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_success,
                    style: const TextStyle(color: Color(0xFF065F46))),
              ),
              const SizedBox(height: 16),
            ],

            // Full name.
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText:  'Full name',
                prefixIcon: Icon(Icons.badge_outlined),
                border:     OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
              enabled:            !_loading,
            ),
            const SizedBox(height: 16),

            // Username.
            TextField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText:  'Username',
                prefixIcon: Icon(Icons.person_outline),
                border:     OutlineInputBorder(),
              ),
              autocorrect: false,
              enabled:     !_loading,
            ),
            const SizedBox(height: 16),

            // Password.
            TextField(
              controller:  _passCtrl,
              obscureText: _obscure,
              decoration:  InputDecoration(
                labelText:  'Password (min 6 characters)',
                prefixIcon: const Icon(Icons.lock_outline),
                border:     const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _obscure = !_obscure),
                  tooltip: _obscure ? 'Show password' : 'Hide password',
                ),
              ),
              enabled: !_loading,
            ),
            const SizedBox(height: 16),

            // Confirm password.
            TextField(
              controller:  _pass2Ctrl,
              obscureText: _obscure,
              decoration:  const InputDecoration(
                labelText:  'Confirm password',
                prefixIcon: Icon(Icons.lock_outline),
                border:     OutlineInputBorder(),
              ),
              onSubmitted: (_) => _register(),
              enabled:     !_loading,
            ),
            const SizedBox(height: 32),

            ElevatedButton(
              onPressed: _loading ? null : _register,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              child: _loading
                  ? const SizedBox(
                      height: 24, width: 24,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Create account', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }
}
