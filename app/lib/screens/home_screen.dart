// lib/screens/home_screen.dart — Home tab dashboard
// ====================================================
// Layout:
//   • AppBar: Hamburger left (Drawer), centered VoiceLedger logo, three-dots menu right
//     (Daily revenue, Items remaining, Udhar, Completed khatas, All khatas, Low stock, Reports)
//   • Middle: Big Dora mic button + live transcript card + Listening for Dora toggle
//   • Summary cards (Today's sales, Pending payments, Low stock) with icon + text + border
//   • Quick action buttons & Recent entries (responsive across 360 / 768 / 1280 px)

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';

class HomeScreen extends StatelessWidget {
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? shopState;
  final bool loading;
  final String? error;
  final bool handsFree;
  final bool busy;
  final bool speechAvailable;
  final String liveTranscript;
  final String? voiceBannerMessage;
  final Future<void> Function() onRefresh;
  final Future<void> Function(bool) onToggleHandsFree;
  final VoidCallback onTapMic;
  final void Function(String prompt) onQuickCommand;
  final Future<void> Function(String text) onTrySample;
  final void Function(int tabIndex) onGoToTab;
  final void Function(String action) onMenuAction;

  const HomeScreen({
    super.key,
    required this.user,
    required this.shopState,
    required this.loading,
    required this.error,
    required this.handsFree,
    required this.busy,
    required this.speechAvailable,
    required this.liveTranscript,
    required this.voiceBannerMessage,
    required this.onRefresh,
    required this.onToggleHandsFree,
    required this.onTapMic,
    required this.onQuickCommand,
    required this.onTrySample,
    required this.onGoToTab,
    required this.onMenuAction,
  });

  static const List<MapEntry<String, String>> _menuItems = [
    MapEntry('daily_revenue', 'Daily revenue'),
    MapEntry('items_remaining', 'Items remaining'),
    MapEntry('udhar', 'Udhar'),
    MapEntry('completed_khatas', 'Completed khatas'),
    MapEntry('all_khatas', 'All khatas'),
    MapEntry('low_stock', 'Low stock'),
    MapEntry('reports', 'Reports'),
  ];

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
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.menu_book_rounded,
                size: 20,
                color: theme.colorScheme.onPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Text(s['app_name'] ?? 'VoiceLedger'),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Quick views',
            onSelected: onMenuAction,
            itemBuilder: (ctx) => _menuItems
                .map(
                  (item) => PopupMenuItem<String>(
                    value: item.key,
                    height: 56,
                    child: Text(
                      item.value,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s['app_name'] ?? 'VoiceLedger',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$userName (${user?['role'] ?? 'staff'})',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const Divider(),
              _DrawerTile(
                icon: Icons.home_outlined,
                label: 'Home',
                onTap: () {
                  Navigator.pop(context);
                  onGoToTab(0);
                },
              ),
              _DrawerTile(
                icon: Icons.people_outline,
                label: s['customers'] ?? 'Customers / Khatas',
                onTap: () {
                  Navigator.pop(context);
                  onGoToTab(1);
                },
              ),
              _DrawerTile(
                icon: Icons.inventory_2_outlined,
                label: s['stock'] ?? 'Stock',
                onTap: () {
                  Navigator.pop(context);
                  onGoToTab(3);
                },
              ),
              _DrawerTile(
                icon: Icons.bar_chart,
                label: s['reports'] ?? 'Reports',
                onTap: () {
                  Navigator.pop(context);
                  onMenuAction('reports');
                },
              ),
              _DrawerTile(
                icon: Icons.help_outline,
                label: 'How it works',
                onTap: () {
                  Navigator.pop(context);
                  onMenuAction('how_it_works');
                },
              ),
              _DrawerTile(
                icon: Icons.settings_outlined,
                label: s['more'] ?? 'More & Settings',
                onTap: () {
                  Navigator.pop(context);
                  onGoToTab(4);
                },
              ),
              const Divider(),
              _DrawerTile(
                icon: Icons.refresh,
                label: 'Refresh Data',
                onTap: () {
                  Navigator.pop(context);
                  onRefresh();
                },
              ),
            ],
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 700;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(greeting, style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 12),

                    if (loading) const LinearProgressIndicator(),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      _StatusBanner(
                        icon: Icons.error_outline,
                        text: 'Could not load shop data: $error',
                      ),
                    ],
                    if (voiceBannerMessage != null) ...[
                      const SizedBox(height: 8),
                      _StatusBanner(
                        icon: Icons.info_outline,
                        text: voiceBannerMessage!,
                      ),
                    ],

                    const SizedBox(height: 12),

                    // ---- Middle: Big Mic + Live Transcript ----
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Semantics(
                              button: true,
                              label: 'Tap to speak to Dora',
                              child: InkWell(
                                onTap: busy ? null : onTapMic,
                                borderRadius: BorderRadius.circular(72),
                                child: Container(
                                  width: 128,
                                  height: 128,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: handsFree
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.primaryContainer,
                                    border: Border.all(
                                      color: theme.colorScheme.primary,
                                      width: 3,
                                    ),
                                  ),
                                  child: Icon(
                                    handsFree ? Icons.hearing : Icons.mic,
                                    size: 56,
                                    color: handsFree
                                        ? theme.colorScheme.onPrimary
                                        : theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              speechAvailable
                                  ? 'Tap mic & speak (e.g. "Ramesh ko 3 kilo rice diya, 240 rupaye, baaki")'
                                  : 'Microphone unavailable here — use Dora tab to type',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge,
                            ),
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: theme.colorScheme.outline,
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Live Transcript',
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    liveTranscript.isEmpty
                                        ? 'Say "Hey Dora, Ramesh ko 3 kilo rice diya, 240 rupaye, baaki"'
                                        : liveTranscript,
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                s['wake_listening'] ?? 'Listening for Dora',
                                style: theme.textTheme.titleMedium,
                              ),
                              subtitle: Text(
                                handsFree
                                    ? 'Active while app is open'
                                    : (s['wake_off'] ?? 'Hands-free off (default)'),
                              ),
                              secondary: Icon(
                                handsFree ? Icons.hearing : Icons.mic_off,
                              ),
                              value: handsFree,
                              onChanged: onToggleHandsFree,
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ---- Summary cards ----
                    _SummaryCard(
                      icon: Icons.currency_rupee,
                      title: s['today_sales'] ?? "Today's Sales",
                      value: '₹$todayTotal',
                      statusLabel: 'Revenue',
                    ),
                    _SummaryCard(
                      icon: Icons.account_balance_wallet_outlined,
                      title: s['pending_payments'] ?? 'Pending Payments',
                      value: '₹$pendingTotal',
                      statusLabel: 'Udhar',
                    ),
                    _SummaryCard(
                      icon: lowStock.isEmpty
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      title: s['low_stock'] ?? 'Low Stock',
                      value: lowStock.isEmpty
                          ? 'All stocked'
                          : '${lowStock.length} low (${lowStock.map((p) => p['name']).join(', ')})',
                      statusLabel: lowStock.isEmpty ? 'OK' : 'Low',
                    ),

                    const SizedBox(height: 16),

                    // ---- Quick action buttons ----
                    Text('Quick Actions', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    GridView.count(
                      crossAxisCount: isWide ? 4 : 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: isWide ? 2.6 : 2.3,
                      children: [
                        _QuickBtn(
                          icon: Icons.add_shopping_cart,
                          label: s['new_sale'] ?? 'New Sale',
                          onTap: () => onQuickCommand(
                              'Speak sale entry (e.g. Ramesh ko 2 kg rice diya)'),
                        ),
                        _QuickBtn(
                          icon: Icons.payments_outlined,
                          label: s['take_payment'] ?? 'Take Payment',
                          onTap: () => onQuickCommand(
                              'Speak payment (e.g. Ramesh ne 200 rupaye diye)'),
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
                            ),
                            title: Text(
                              '${(txn['kind'] ?? 'sale').toString().toUpperCase()} — ₹${txn['amount'] ?? 0}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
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
          },
        ),
      ),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _DrawerTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minVerticalPadding: 14,
      leading: Icon(icon),
      title: Text(label, style: const TextStyle(fontSize: 16)),
      onTap: onTap,
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final String text;

  const _StatusBanner({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.primary, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String statusLabel;

  const _SummaryCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.statusLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, size: 28, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.colorScheme.outline, width: 1.5),
              ),
              child: Text(
                '$statusLabel: $value',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onPrimaryContainer,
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
