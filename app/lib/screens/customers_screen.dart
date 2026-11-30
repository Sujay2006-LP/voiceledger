// lib/screens/customers_screen.dart — Searchable customer list + detail
// =====================================================================
// Features:
//   • Searchable list with balances
//   • Add & Edit customer dialogs
//   • Customer detail view with transaction history + "Take payment" button
//   • Owner can delete a customer (staff cannot)

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class CustomersScreen extends StatefulWidget {
  final Map<String, dynamic>? user;
  final void Function(String customerName) onTakePayment;
  final Future<void> Function() onUnauthorized;

  const CustomersScreen({
    super.key,
    required this.user,
    required this.onTakePayment,
    required this.onUnauthorized,
  });

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  List<dynamic> _customers = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = await AuthService.getToken();
    if (token == null) {
      await widget.onUnauthorized();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ApiService.getCustomers(token: token);
      if (mounted) {
        setState(() {
          _customers = list;
          _loading = false;
        });
      }
    } on UnauthorizedException {
      await widget.onUnauthorized();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _showAddDialog() async {
    final nameCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Customer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Customer Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: balCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Opening Balance (₹)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.createCustomer(
        token: token,
        name: nameCtrl.text.trim(),
        balance: double.tryParse(balCtrl.text.trim()) ?? 0,
      );
      await _load();
    } on UnauthorizedException {
      await widget.onUnauthorized();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = VoiceLedgerApp.of(context)?.language ?? 'en';
    final s = appStrings(lang);
    final theme = Theme.of(context);
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = _customers.where((c) {
      final name = (c['name'] ?? '').toString().toLowerCase();
      return query.isEmpty || name.contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(s['customers'] ?? 'Customers'),
        actions: [
          Semantics(
            button: true,
            label: 'Add customer',
            child: IconButton(
              icon: const Icon(Icons.person_add),
              onPressed: _showAddDialog,
              tooltip: 'Add Customer',
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                labelText: s['search'] ?? 'Search',
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Error: $_error',
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          Expanded(
            child: filtered.isEmpty && !_loading
                ? Center(child: Text(s['empty_list'] ?? 'No customers found.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final c = filtered[i] as Map<String, dynamic>;
                        final bal = (c['balance'] as num?)?.toDouble() ?? 0.0;
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                (c['name'] ?? '?')
                                    .toString()
                                    .substring(0, 1)
                                    .toUpperCase(),
                              ),
                            ),
                            title: Text(
                              c['name']?.toString() ?? '',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              bal > 0 ? 'Owes ₹${bal.toStringAsFixed(0)}' : 'Settled',
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: bal > 0
                                    ? theme.colorScheme.primaryContainer
                                    : theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: bal > 0
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.outline,
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    bal > 0
                                        ? Icons.warning_amber_rounded
                                        : Icons.check_circle_outline,
                                    color: bal > 0
                                        ? theme.colorScheme.onPrimaryContainer
                                        : theme.colorScheme.onSurface,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '₹${bal.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: bal > 0
                                          ? theme.colorScheme.onPrimaryContainer
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CustomerDetailScreen(
                                    customer: c,
                                    isOwner: widget.user?['role'] == 'owner',
                                    onTakePayment: () {
                                      Navigator.pop(context);
                                      widget.onTakePayment(
                                          c['name']?.toString() ?? '');
                                    },
                                    onUnauthorized: widget.onUnauthorized,
                                  ),
                                ),
                              );
                              _load();
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class CustomerDetailScreen extends StatefulWidget {
  final Map<String, dynamic> customer;
  final bool isOwner;
  final VoidCallback onTakePayment;
  final Future<void> Function() onUnauthorized;

  const CustomerDetailScreen({
    super.key,
    required this.customer,
    required this.isOwner,
    required this.onTakePayment,
    required this.onUnauthorized,
  });

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  late Map<String, dynamic> _customer;
  List<dynamic> _txns = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _customer = Map<String, dynamic>.from(widget.customer);
    _loadTxns();
  }

  Future<void> _loadTxns() async {
    final token = await AuthService.getToken();
    if (token == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ApiService.getCustomerTransactions(
        token: token,
        customerId: _customer['id'] as int,
      );
      if (mounted) {
        setState(() {
          _txns = list;
          _loading = false;
        });
      }
    } on UnauthorizedException {
      await widget.onUnauthorized();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: _customer['name']?.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Customer'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Customer Name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;

    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      final updated = await ApiService.updateCustomer(
        token: token,
        id: _customer['id'] as int,
        name: ctrl.text.trim(),
      );
      if (mounted) setState(() => _customer = updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _deleteCustomer() async {
    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.deleteCustomer(
          token: token, id: _customer['id'] as int);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bal = (_customer['balance'] as num?)?.toDouble() ?? 0.0;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_customer['name']?.toString() ?? 'Customer'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: _editName,
            tooltip: 'Edit',
          ),
          if (widget.isOwner)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: _deleteCustomer,
              tooltip: 'Delete (Owner only)',
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Current Balance', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    '₹${bal.toStringAsFixed(0)}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: bal > 0
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: widget.onTakePayment,
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Take Payment'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Transaction History', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) Text('Error: $_error'),
          if (_txns.isEmpty && !_loading)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No transactions yet.'),
              ),
            )
          else
            for (final t in _txns)
              Card(
                child: ListTile(
                  title: Text(
                    '${(t['kind'] ?? '').toString().toUpperCase()} '
                    '${t['product_name'] ?? ''} — ₹${t['amount'] ?? 0}',
                  ),
                  subtitle: Text(
                    'Status: ${t['status'] ?? '-'} • ${t['created_at'] ?? ''}',
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
