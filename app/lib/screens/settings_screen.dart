// lib/screens/settings_screen.dart — App & account settings
// ===========================================================
// Controls:
//   • Language (English, Hindi, Kannada, Tamil) — with machine-drafted note
//   • Voice replies on/off
//   • Hands-free ("Hey Dora") on/off
//   • Strict wake phrase on/off (filler + Dora vs Dora alone)
//   • Speech speed slider
//   • Theme (System, Light, Dark, High contrast)
//   • Change password
//   • Add staff member (owner only)
//   • Logout

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class SettingsScreen extends StatefulWidget {
  final Map<String, dynamic>? user;
  final bool voiceEnabled;
  final bool handsFree;
  final bool strictWake;
  final double speechRate;
  final Future<void> Function({
    bool? voiceEnabled,
    bool? handsFree,
    bool? strictWake,
    double? speechRate,
  }) onUpdateVoiceSettings;
  final Future<void> Function() onLogout;

  const SettingsScreen({
    super.key,
    required this.user,
    required this.voiceEnabled,
    required this.handsFree,
    required this.strictWake,
    required this.speechRate,
    required this.onUpdateVoiceSettings,
    required this.onLogout,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _voiceEnabled;
  late bool _handsFree;
  late bool _strictWake;
  late double _speechRate;

  @override
  void initState() {
    super.initState();
    _voiceEnabled = widget.voiceEnabled;
    _handsFree = widget.handsFree;
    _strictWake = widget.strictWake;
    _speechRate = widget.speechRate;
  }

  Future<void> _saveRemote(Map<String, dynamic> updates) async {
    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.updateSettings(token: token, updates: updates);
    } catch (_) {}
  }

  Future<void> _showChangePasswordDialog() async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: oldCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: newCtrl,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'New password (min 6 chars)'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Update')),
        ],
      ),
    );
    if (ok != true) return;
    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.changePassword(
        token: token,
        oldPassword: oldCtrl.text,
        newPassword: newCtrl.text,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password updated. Please sign in again.')),
        );
        await widget.onLogout();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _showAddStaffDialog() async {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Staff Member'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Password (min 6 chars)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.createUser(
        token: token,
        username: userCtrl.text.trim(),
        name: nameCtrl.text.trim(),
        password: passCtrl.text,
        role: 'staff',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Staff "${userCtrl.text.trim()}" created.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = VoiceLedgerApp.of(context);
    final lang = app?.language ?? 'en';
    final themeKey = app?.themeKey ?? 'system';
    final s = appStrings(lang);
    final isOwner = widget.user?['role'] == 'owner';

    return Scaffold(
      appBar: AppBar(title: Text(s['settings'] ?? 'Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Language
          Card(
            child: ListTile(
              leading: const Icon(Icons.language),
              title: Text(s['language'] ?? 'Language'),
              subtitle: const Text(
                  'hi, kn, ta strings are machine-drafted & need native review'),
              trailing: DropdownButton<String>(
                value: lang,
                items: const [
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'hi', child: Text('हिन्दी (Hindi)')),
                  DropdownMenuItem(value: 'kn', child: Text('ಕನ್ನಡ (Kannada)')),
                  DropdownMenuItem(value: 'ta', child: Text('தமிழ் (Tamil)')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  app?.setLanguage(v);
                  _saveRemote({'language': v});
                },
              ),
            ),
          ),

          // Theme
          Card(
            child: ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: Text(s['theme'] ?? 'Theme'),
              trailing: DropdownButton<String>(
                value: themeKey,
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('System')),
                  DropdownMenuItem(value: 'light', child: Text('Light')),
                  DropdownMenuItem(value: 'dark', child: Text('Dark')),
                  DropdownMenuItem(
                      value: 'high_contrast', child: Text('High Contrast')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  app?.setThemeKey(v);
                  _saveRemote({'theme': v});
                },
              ),
            ),
          ),

          // Voice on/off
          Card(
            child: SwitchListTile(
              title: const Text('Voice replies (TTS)'),
              subtitle: const Text('Speak read-backs, answers & errors aloud'),
              value: _voiceEnabled,
              onChanged: (v) async {
                setState(() => _voiceEnabled = v);
                await widget.onUpdateVoiceSettings(voiceEnabled: v);
              },
            ),
          ),

          // Hands-free on/off
          Card(
            child: SwitchListTile(
              title: Text(s['wake_listening'] ?? 'Listening for Dora'),
              subtitle: const Text('Hands-free while app is open (off by default)'),
              value: _handsFree,
              onChanged: (v) async {
                setState(() => _handsFree = v);
                await widget.onUpdateVoiceSettings(handsFree: v);
                _saveRemote({'wake_enabled': v});
              },
            ),
          ),

          // Strict wake phrase
          Card(
            child: SwitchListTile(
              title: Text(s['wake_strict'] ?? 'Strict wake phrase'),
              subtitle: const Text(
                  'On: requires "Hey/Hi/Ok/Arre Dora". Off: "Dora" alone works.'),
              value: _strictWake,
              onChanged: (v) async {
                setState(() => _strictWake = v);
                await widget.onUpdateVoiceSettings(strictWake: v);
                _saveRemote({'strict_wake': v});
              },
            ),
          ),

          // Speech speed
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${s['speech_rate'] ?? 'Speech speed'}: '
                      '${_speechRate.toStringAsFixed(1)}x'),
                  Slider(
                    value: _speechRate,
                    min: 0.5,
                    max: 1.5,
                    divisions: 4,
                    label: '${_speechRate.toStringAsFixed(1)}x',
                    onChanged: (v) async {
                      setState(() => _speechRate = v);
                      await widget.onUpdateVoiceSettings(speechRate: v);
                      _saveRemote({'speech_rate': v});
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _showChangePasswordDialog,
            icon: const Icon(Icons.lock_reset),
            label: Text(s['change_password'] ?? 'Change Password'),
          ),
          if (isOwner) ...[
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _showAddStaffDialog,
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(s['add_staff'] ?? 'Add Staff Member'),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
            label: Text(s['logout'] ?? 'Logout'),
          ),
        ],
      ),
    );
  }
}
