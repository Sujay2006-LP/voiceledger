// lib/screens/stock_screen.dart — Product inventory list + Add/Edit/Delete
// =========================================================================
// Features:
//   • Product list with unit, price, and stock
//   • Red "Low stock" badge with warning icon (never colour alone)
//   • Add and Edit product dialogs
//   • Owner can delete products

import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class StockScreen extends StatefulWidget {
  final Map<String, dynamic>? user;
  final Future<void> Function() onUnauthorized;

  const StockScreen({
    super.key,
    required this.user,
    required this.onUnauthorized,
  });

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  List<dynamic> _products = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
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
      final list = await ApiService.getProducts(token: token);
      if (mounted) {
        setState(() {
          _products = list;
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

  Future<void> _showProductDialog({Map<String, dynamic>? existing}) async {
    final nameCtrl =
        TextEditingController(text: existing?['name']?.toString() ?? '');
    final unitCtrl =
        TextEditingController(text: existing?['unit']?.toString() ?? 'kg');
    final priceCtrl =
        TextEditingController(text: existing?['price']?.toString() ?? '0');
    final stockCtrl =
        TextEditingController(text: existing?['stock']?.toString() ?? '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Product' : 'Edit Product'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Product Name'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(labelText: 'Unit (kg, pkt…)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Price (₹)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: stockCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Stock'),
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
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
      final stock = double.tryParse(stockCtrl.text.trim()) ?? 0;
      if (existing == null) {
        await ApiService.createProduct(
          token: token,
          name: nameCtrl.text.trim(),
          unit: unitCtrl.text.trim(),
          price: price,
          stock: stock,
        );
      } else {
        await ApiService.updateProduct(
          token: token,
          id: existing['id'] as int,
          updates: {
            'name': nameCtrl.text.trim(),
            'unit': unitCtrl.text.trim(),
            'price': price,
            'stock': stock,
          },
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _deleteProduct(int id) async {
    final token = await AuthService.getToken();
    if (token == null) return;
    try {
      await ApiService.deleteProduct(token: token, id: id);
      await _load();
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
    final isOwner = widget.user?['role'] == 'owner';

    return Scaffold(
      appBar: AppBar(
        title: Text(s['stock'] ?? 'Stock'),
        actions: [
          Semantics(
            button: true,
            label: 'Add product',
            child: IconButton(
              icon: const Icon(Icons.add_box_outlined),
              onPressed: () => _showProductDialog(),
              tooltip: 'Add Product',
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Error: $_error',
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          Expanded(
            child: _products.isEmpty && !_loading
                ? Center(child: Text(s['empty_list'] ?? 'No products yet.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                      itemCount: _products.length,
                      itemBuilder: (ctx, i) {
                        final p = _products[i] as Map<String, dynamic>;
                        final stock = (p['stock'] as num?)?.toDouble() ?? 0.0;
                        final isLow = stock < 10.0;
                        return Card(
                          child: ListTile(
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${p['name']} (${p['unit']})',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                                if (isLow)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: theme.colorScheme.primary,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.warning_amber_rounded,
                                            size: 18,
                                            color: theme
                                                .colorScheme.onPrimaryContainer),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Low stock',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: theme
                                                .colorScheme.onPrimaryContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '₹${p['price']} / ${p['unit']} • Stock: $stock ${p['unit']}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () =>
                                      _showProductDialog(existing: p),
                                  tooltip: 'Edit',
                                ),
                                if (isOwner)
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () =>
                                        _deleteProduct(p['id'] as int),
                                    tooltip: 'Delete (Owner)',
                                  ),
                              ],
                            ),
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
