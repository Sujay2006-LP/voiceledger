// lib/screens/home_screen.dart — Home tab dashboard
// ====================================================
// Shows:
//   • Greeting with the user's name
//   • Cards for Today's sales, Pending payments, Low stock (with warning icon)
//   • Quick buttons: New sale, Take payment, Check balance, Check stock
//   • Recent entries list (loading, empty, and error states)

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';

class HomeScreen extends StatelessWidget {
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? shopState;
  final bool loading;
  final String? error;
  final bool handsFree;
  final String? voiceBannerMessage;
  final Future<void> Function() onRefresh;
  final Future<void> Function(bool) onToggleHandsFree;
  final void Function(String prompt) onQuickCommand;
  final Future<void> Function(String text) onTrySample;
  final void Function(int tabIndex) onGoToTab;

  const HomeScreen({
    super.key,
    required this.user,
    required this.shopState,
    required this.loading,
    required this.error,
    required this.handsFree,
    required this.voiceBannerMessage,
    required this.onRefresh,
    required this.onToggleHandsFree,
    required this.onQuickCommand,
    required this.onTrySample,
    required this.onGoToTab,
  });

  @override
  Widget build(BuildContext context) {
    final lang = VoiceLedgerApp.of(context)?.language ?? 'en';
    final s = appStrings(lang);
    final theme = Theme.of(context);
    final userName = user?['name']?.toString() ?? 'Shopkeeper';
    final greeting = (s['home_greeting'] ?? 'Good day, {name}!')
        .replaceAll('{name}', userName);

    final todayTotal =
        (shopState?['today_total'] as num?)?.toStringAsFixed(0) ?? '0';
    final pendingTotal =
        (shopState?['pending_total'] as num?)?.toStringAsFixed(0) ?? '0';
    final lowStock = (shopState?['low_stock'] as List?) ?? [];
    final recentTxns = (shopState?['recent_txns'] as List?) ?? [];

    return Scaffold(
      appBar: AppBar(
        title: Text(s['app_name'] ?? 'VoiceLedger'),
        actions: [
          Semantics(
            button: true,
            label: 'Refresh dashboard',
            child: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: onRefresh,
              tooltip: 'Refresh',
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(greeting, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Card(
              child: SwitchListTile(
                title: Text(
                  s['wake_listening'] ?? 'Listening for Dora',
                  style: theme.textTheme.titleMedium,
                ),
                subtitle: Text(
                  handsFree
                      ? 'Mic active while app is open'
                      : (s['wake_off'] ?? 'Hands-free off (default)'),
                ),
                secondary: Icon(
                  handsFree ? Icons.hearing : Icons.mic_off,
                  color: handsFree
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                value: handsFree,
                onChanged: onToggleHandsFree,
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            if (error != null) ...[
              const SizedBox(height: 8),
              Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: theme.colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Could not load shop data: $error',
                          style: TextStyle(
                              color: theme.colorScheme.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (voiceBannerMessage != null) ...[
              const SizedBox(height: 8),
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline,
                          color: theme.colorScheme.onSecondaryContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          voiceBannerMessage!,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),

            // ---- Summary cards ----
            _SummaryCard(
              icon: Icons.currency_rupee,
              title: s['today_sales'] ?? "Today's Sales",
              value: '₹$todayTotal',
              color: theme.colorScheme.primary,
            ),
            _SummaryCard(
              icon: Icons.account_balance_wallet_outlined,
              title: s['pending_payments'] ?? 'Pending Payments',
              value: '₹$pendingTotal',
              color: theme.colorScheme.error,
            ),
            _SummaryCard(
              icon: lowStock.isEmpty
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_rounded,
              title: s['low_stock'] ?? 'Low Stock',
              value: lowStock.isEmpty
                  ? 'All stocked'
                  : '${lowStock.length} low (${lowStock.map((p) => p['name']).join(', ')})',
              color: lowStock.isEmpty
                  ? theme.colorScheme.primary
                  : theme.colorScheme.tertiary,
            ),

            const SizedBox(height: 16),

            // ---- Quick action buttons ----
            Text('Quick Actions', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.4,
              children: [
                _QuickBtn(
                  icon: Icons.add_shopping_cart,
                  label: s['new_sale'] ?? 'New Sale',
                  onTap: () => onQuickCommand('Speak sale entry (e.g. Ramesh ko 2 kg rice diya)'),
                ),
                _QuickBtn(
                  icon: Icons.payments_outlined,
                  label: s['take_payment'] ?? 'Take Payment',
                  onTap: () => onQuickCommand('Speak payment (e.g. Ramesh ne 200 rupaye diye)'),
                ),
                _QuickBtn(
                  icon: Icons.person_search,
                  label: s['check_balance'] ?? 'Check Balance',
                  onTap: () => onTrySample('Sabka kitna baaki hai?'),
                ),
                _QuickBtn(
                  icon: Icons.inventory_2_outlined,
                  label: s['check_stock'] ?? 'Check Stock',
                  onTap: () => onGoToTab(3),
                ),
              ],
            ),

            const SizedBox(height: 24),
            Text(s['recent_entries'] ?? 'Recent Entries',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (recentTxns.isEmpty && !loading)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(s['empty_list'] ?? 'No entries yet.'),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final txn in recentTxns)
                Card(
                  child: ListTile(
                    leading: Icon(
                      txn['kind'] == 'payment'
                          ? Icons.arrow_downward
                          : Icons.shopping_bag_outlined,
                      color: txn['kind'] == 'payment'
                          ? theme.colorScheme.primary
                          : theme.colorScheme.tertiary,
                    ),
                    title: Text(
                      '${(txn['kind'] ?? 'sale').toString().toUpperCase()} — ₹${txn['amount'] ?? 0}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Status: ${txn['status'] ?? 'paid'} • ${txn['created_at'] ?? ''}',
                    ),
                  ),
                ),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final Color color;

  const _SummaryCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, size: 28, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        label: Text(label, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
