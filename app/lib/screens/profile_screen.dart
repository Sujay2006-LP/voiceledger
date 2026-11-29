// lib/screens/profile_screen.dart — User profile card
// ======================================================

import 'package:flutter/material.dart';

class ProfileScreen extends StatelessWidget {
  final Map<String, dynamic>? user;

  const ProfileScreen({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = user?['name']?.toString() ?? 'Unknown';
    final username = user?['username']?.toString() ?? '-';
    final role = user?['role']?.toString() ?? 'staff';

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: const TextStyle(
                        fontSize: 32, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 16),
                Text(name, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('@$username', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 12),
                Chip(
                  avatar: Icon(
                    role == 'owner' ? Icons.verified_user : Icons.badge,
                    size: 18,
                  ),
                  label: Text('Role: ${role.toUpperCase()}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
