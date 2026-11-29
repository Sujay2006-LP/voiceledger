// lib/screens/login_screen.dart — Login screen with "Continue as demo"
// ====================================================================
// What this screen does:
//   • Username + password fields with show/hide password toggle.
//   • "Remember me" checkbox — stores token persistently if checked.
//   • Large "Continue as demo" button for hackathon judges (one tap).
//   • Friendly error messages (wrong password, account locked, network).
//   • After login: navigates to MainShell.
//   • Link to RegisterScreen for new users (owner must create staff first).
//
// Uses setState only — no state management package.

import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import 'main_shell.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey      = GlobalKey<FormState>();
  final _userCtrl     = TextEditingController();
  final _passCtrl     = TextEditingController();

  bool   _obscure      = true;   // hide/show password
  bool   _rememberMe   = false;
  bool   _loading      = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _loadRememberMe();
  }

  Future<void> _loadRememberMe() async {
    final remembered = await AuthService.isRemembered();
    setState(() => _rememberMe = remembered);
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Core login action
  // ---------------------------------------------------------------------------

  Future<void> _login({String? username, String? password}) async {
    final u = username ?? _userCtrl.text.trim();
    final p = password ?? _passCtrl.text;

    if (u.isEmpty || p.isEmpty) {
      setState(() => _errorMessage = 'Please enter username and password.');
      return;
    }

    setState(() {
      _loading      = true;
      _errorMessage = '';
    });

    try {
      await AuthService.login(
        username:   u,
        password:   p,
        rememberMe: _rememberMe,
      );
      if (!mounted) return;
      // Navigate to main app — replace so the user can't go back to login.
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainShell()),
      );
    } catch (e) {
      // e is a String message thrown by ApiService.
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 32),

                // ---- Header ----
                Icon(Icons.mic, size: 72, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'VoiceLedger',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Sign in to your shop',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 40),

                // ---- Error message (shown when non-empty) ----
                if (_errorMessage.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: theme.colorScheme.error, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage,
                            style: TextStyle(color: theme.colorScheme.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // ---- Username ----
                TextFormField(
                  controller:  _userCtrl,
                  decoration:  const InputDecoration(
                    labelText:  'Username',
                    prefixIcon: Icon(Icons.person_outline),
                    border:     OutlineInputBorder(),
                  ),
                  textInputAction:   TextInputAction.next,
                  autocorrect:       false,
                  keyboardType:      TextInputType.text,
                  autofillHints:    const [AutofillHints.username],
                  enabled:           !_loading,
                ),
                const SizedBox(height: 16),

                // ---- Password ----
                TextFormField(
                  controller:   _passCtrl,
                  obscureText:  _obscure,
                  decoration:   InputDecoration(
                    labelText:  'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border:     const OutlineInputBorder(),
                    // Show/hide password toggle.
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _login(),
                  autofillHints:   const [AutofillHints.password],
                  enabled:          !_loading,
                ),
                const SizedBox(height: 8),

                // ---- Remember me ----
                CheckboxListTile(
                  value:    _rememberMe,
                  onChanged: _loading
                      ? null
                      : (v) => setState(() => _rememberMe = v ?? false),
                  title: const Text('Remember me'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: 24),

                // ---- Sign in button ----
                ElevatedButton(
                  onPressed: _loading ? null : () => _login(),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  child: _loading
                      ? const SizedBox(
                          height: 24,
                          width:  24,
                          child:  CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sign in', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(height: 16),

                // ---- Continue as demo (one tap for judges) ----
                OutlinedButton.icon(
                  onPressed: _loading
                      ? null
                      : () => _login(username: 'demo', password: 'demo1234'),
                  icon:  const Icon(Icons.play_circle_outline),
                  label: const Text('Continue as demo'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                ),
                const SizedBox(height: 32),

                // ---- Register link ----
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text("New shop? "),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const RegisterScreen(),
                          ),
                        );
                      },
                      child: const Text('Create account'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
