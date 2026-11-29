// lib/screens/more_screen.dart — More tab menu
// =============================================
// Links to:
//   • Reports
//   • Settings
//   • Voice commands (help)
//   • Profile
//   • Test speech
//   • Voice match (beta)
//   • Logout

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';
import 'profile_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'test_speech_screen.dart';
import 'voice_commands_screen.dart';
import 'voice_match_screen.dart';

class MoreScreen extends StatelessWidget {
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
  final void Function(String command) onTryCommand;
  final Future<void> Function(Map<String, dynamic> res) onTestWakeResult;
  final Future<void> Function() onAliasesChanged;
  final Future<void> Function() onLogout;

  const MoreScreen({
    super.key,
    required this.user,
    required this.voiceEnabled,
    required this.handsFree,
    required this.strictWake,
    required this.speechRate,
    required this.onUpdateVoiceSettings,
    required this.onTryCommand,
    required this.onTestWakeResult,
    required this.onAliasesChanged,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final lang = VoiceLedgerApp.of(context)?.language ?? 'en';
    final s = appStrings(lang);

    return Scaffold(
      appBar: AppBar(title: Text(s['more'] ?? 'More')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _MenuTile(
            icon: Icons.bar_chart,
            title: s['reports'] ?? 'Reports',
            subtitle: '7-day sales chart, top items & pending balances',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ReportsScreen(onUnauthorized: onLogout),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.settings,
            title: s['settings'] ?? 'Settings',
            subtitle: 'Language, voice, theme, password & staff',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SettingsScreen(
                  user: user,
                  voiceEnabled: voiceEnabled,
                  handsFree: handsFree,
                  strictWake: strictWake,
                  speechRate: speechRate,
                  onUpdateVoiceSettings: onUpdateVoiceSettings,
                  onLogout: onLogout,
                ),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.help_outline,
            title: s['voice_commands'] ?? 'Voice Commands Help',
            subtitle: 'Tappable example sentences for Dora',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => VoiceCommandsScreen(
                  onTryCommand: (cmd) {
                    Navigator.pop(context);
                    onTryCommand(cmd);
                  },
                ),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.person_outline,
            title: s['profile'] ?? 'Profile',
            subtitle: '${user?['name'] ?? ''} (${user?['role'] ?? 'staff'})',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ProfileScreen(user: user)),
            ),
          ),
          _MenuTile(
            icon: Icons.record_voice_over_outlined,
            title: s['voice_match'] ?? 'Voice Match (beta – not secure auth)',
            subtitle: 'Enroll 3× wake phrase variants to help recognition',
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => VoiceMatchScreen(
                    currentUsername: user?['username']?.toString() ?? 'demo',
                  ),
                ),
              );
              await onAliasesChanged();
            },
          ),
          _MenuTile(
            icon: Icons.science_outlined,
            title: s['test_speech'] ?? 'Test Speech',
            subtitle: 'Sample sentences & typed wake-word test',
            onTap: () async {
              final res = await Navigator.push<Map<String, dynamic>?>(
                context,
                MaterialPageRoute(builder: (_) => const TestSpeechScreen()),
              );
              if (res != null) {
                await onTestWakeResult(res);
              }
            },
          ),
          const SizedBox(height: 16),
          Semantics(
            button: true,
            label: 'Log out',
            child: OutlinedButton.icon(
              onPressed: onLogout,
              icon: const Icon(Icons.logout),
              label: Text(s['logout'] ?? 'Logout'),
            ),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, size: 28),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
