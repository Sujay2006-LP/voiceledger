// lib/screens/voice_commands_screen.dart — Tappable example voice commands
// =========================================================================

import 'package:flutter/material.dart';

class VoiceCommandsScreen extends StatelessWidget {
  final void Function(String command) onTryCommand;

  const VoiceCommandsScreen({super.key, required this.onTryCommand});

  static const _examples = [
    (
      'Record a Sale (Credit / Baaki)',
      'Ramesh ko 3 kilo rice diya, 240 rupaye, baaki hai',
      Icons.add_shopping_cart,
    ),
    (
      'Record a Payment',
      'Ramesh ne 200 rupaye diye',
      Icons.payments_outlined,
    ),
    (
      'Check Customer Balance',
      'Ramesh ka kitna baaki hai',
      Icons.account_balance_wallet_outlined,
    ),
    (
      'Check Product Stock',
      'Tea kitna hai',
      Icons.inventory_2_outlined,
    ),
    (
      "Check Today's Sales",
      'Aaj ki bikri kitni hui',
      Icons.bar_chart,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Voice Commands Help')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Tap any example below to run it with Dora:',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          for (final ex in _examples)
            Card(
              child: ListTile(
                leading: Icon(ex.$3, color: theme.colorScheme.primary),
                title: Text(ex.$1,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('"${ex.$2}"'),
                trailing: const Icon(Icons.play_arrow),
                onTap: () => onTryCommand(ex.$2),
              ),
            ),
        ],
      ),
    );
  }
}
