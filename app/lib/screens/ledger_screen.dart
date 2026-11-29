// lib/screens/ledger_screen.dart — Customers, Stock, and Recent Entries
// =========================================================================
// One task: display the shop's customers with balances, product stock list,
// and recent transactions from GET /api/state.

import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class LedgerScreen extends StatefulWidget {
  final Map<String, dynamic>? initialState;

  const LedgerScreen({super.key, this.initialState});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  Map<String, dynamic>? _state;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await AuthService.getToken();
      if (token == null) return;
      final data = await ApiService.getState(token: token);
      if (mounted) {
        setState(() {
          _state = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Cannot reach server. Showing last known data.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _resetData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reset Demo Data?'),
        content: const Text(
          'This will clear all transactions and restore the initial customers and stock.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final token = await AuthService.getToken();
      if (token == null) return;
      await ApiService.reset(token: token);
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Failed to reset: server unreachable.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = (_state?['customers'] as List?) ?? [];
    final products = (_state?['products'] as List?) ?? [];
    final txns = (_state?['recent_txns'] as List?) ?? [];

    final customerNames = <dynamic, String>{
      for (final c in customers) c['id']: c['name'].toString(),
    };
    final productNames = <dynamic, String>{
      for (final p in products) p['id']: p['name'].toString(),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Ledger')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 16),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Refresh', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: OutlinedButton.icon(
                      onPressed: _resetData,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Customers',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (customers.isEmpty)
              const Text('No customers yet.')
            else
              for (final c in customers)
                Card(
                  child: ListTile(
                    title: Text(
                      '${c['name']}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    trailing: Text(
                      '₹${(c['balance'] as num).toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: (c['balance'] as num) > 0
                            ? Colors.red.shade800
                            : Colors.green.shade800,
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 24),
            const Text(
              'Stock',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (products.isEmpty)
              const Text('No products yet.')
            else
              for (final p in products)
                Card(
                  child: ListTile(
                    title: Text(
                      '${p['name']}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text('₹${p['price']}/${p['unit']}'),
                    trailing: Text(
                      '${p['stock']} ${p['unit']}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: (p['stock'] as num) < 10
                            ? Colors.red.shade800
                            : Colors.black,
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 24),
            const Text(
              'Recent Entries',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (txns.isEmpty)
              const Text('No recent entries.')
            else
              for (final t in txns)
                Card(
                  child: ListTile(
                    title: Text(
                      '${customerNames[t['customer_id']] ?? 'Customer'} — ${t['kind']}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      t['product_id'] != null
                          ? '${productNames[t['product_id']] ?? 'item'} (${t['qty'] ?? '-'}) • ${t['status']}'
                          : '${t['status']}',
                    ),
                    trailing: Text(
                      '₹${(t['amount'] as num?)?.toStringAsFixed(0) ?? '0'}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
