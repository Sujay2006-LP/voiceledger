// lib/screens/review_screen.dart — Confirmation & Read-back screen
// ===================================================================
// One task: show the draft card (customer, item, qty, amount, status),
// read it aloud with flutter_tts, and accept Confirm/Edit/Cancel.
// Spoken "haan" or "nahi" is accepted ONLY in the 8 seconds after read-back.

import 'dart:async';
import 'package:flutter/material.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';

class ReviewScreen extends StatefulWidget {
  final Map<String, dynamic> draft;
  final TtsService tts;
  final SpeechService speech;

  const ReviewScreen({
    super.key,
    required this.draft,
    required this.tts,
    required this.speech,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late Map<String, dynamic> _draft;
  bool _editing = false;
  bool _listeningConfirm = false;
  Timer? _voiceWindowTimer;

  late TextEditingController _customerCtrl;
  late TextEditingController _itemCtrl;
  late TextEditingController _qtyCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _statusCtrl;

  @override
  void initState() {
    super.initState();
    _draft = Map<String, dynamic>.from(widget.draft);
    _customerCtrl = TextEditingController(text: '${_draft['customer'] ?? ''}');
    _itemCtrl = TextEditingController(text: '${_draft['item'] ?? ''}');
    _qtyCtrl = TextEditingController(text: '${_draft['qty'] ?? ''}');
    _amountCtrl = TextEditingController(text: '${_draft['amount'] ?? ''}');
    _statusCtrl = TextEditingController(text: '${_draft['status'] ?? 'paid'}');

    _readBackAndListen();
  }

  String _buildSummary() {
    final intent = _draft['intent'] ?? 'sale';
    final customer = _draft['customer'] ?? 'Customer';
    final amount = _draft['amount'] ?? 0;
    final status = _draft['status'] ?? 'paid';

    if (intent == 'payment') {
      return 'Payment from $customer, $amount rupees. Confirm?';
    }
    final qty = _draft['qty'] ?? '';
    final unit = _draft['unit'] ?? '';
    final item = _draft['item'] ?? 'item';
    return '$customer, $qty $unit $item, $amount rupees, $status. Confirm?';
  }

  Future<void> _readBackAndListen() async {
    await widget.tts.speak(_buildSummary());
    if (!mounted || _editing) return;

    // Open an 8-second window for spoken "haan" or "nahi".
    final ok = await widget.speech.startListening(
      listenFor: const Duration(seconds: 8),
      pauseFor: const Duration(seconds: 3),
      onResult: (text, isFinal) {
        if (!mounted || !_listeningConfirm) return;
        final lower = text.toLowerCase();
        if (_matchesYes(lower)) {
          _stopVoiceWindow();
          _confirm();
        } else if (_matchesNo(lower)) {
          _stopVoiceWindow();
          _cancel();
        }
      },
    );

    if (ok && mounted) {
      setState(() => _listeningConfirm = true);
      _voiceWindowTimer = Timer(const Duration(seconds: 8), () {
        _stopVoiceWindow();
      });
    }
  }

  bool _matchesYes(String text) {
    return RegExp(r'\b(haan|ha|han|yes|confirm|ok|theek)\b').hasMatch(text);
  }

  bool _matchesNo(String text) {
    return RegExp(r'\b(nahi|na|no|cancel|mat)\b').hasMatch(text);
  }

  void _stopVoiceWindow() {
    _voiceWindowTimer?.cancel();
    _voiceWindowTimer = null;
    widget.speech.stopListening();
    if (mounted) {
      setState(() => _listeningConfirm = false);
    }
  }

  void _confirm() {
    _stopVoiceWindow();
    widget.tts.stop();
    if (_editing) {
      _applyEdits();
    }
    Navigator.pop(context, {'action': 'confirm', 'draft': _draft});
  }

  void _cancel() {
    _stopVoiceWindow();
    widget.tts.stop();
    Navigator.pop(context, {'action': 'cancel'});
  }

  void _applyEdits() {
    _draft['customer'] = _customerCtrl.text.trim();
    if (_itemCtrl.text.trim().isNotEmpty) {
      _draft['item'] = _itemCtrl.text.trim().toLowerCase();
    }
    final parsedQty = double.tryParse(_qtyCtrl.text.trim());
    if (parsedQty != null) _draft['qty'] = parsedQty;
    final parsedAmt = double.tryParse(_amountCtrl.text.trim());
    if (parsedAmt != null) _draft['amount'] = parsedAmt;
    if (_statusCtrl.text.trim().isNotEmpty) {
      _draft['status'] = _statusCtrl.text.trim().toLowerCase();
    }
  }

  @override
  void dispose() {
    _voiceWindowTimer?.cancel();
    widget.speech.stopListening();
    widget.tts.stop();
    _customerCtrl.dispose();
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    _amountCtrl.dispose();
    _statusCtrl.dispose();
    super.dispose();
  }

  Widget _row(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isPayment = _draft['intent'] == 'payment';

    return Scaffold(
      appBar: AppBar(title: const Text('Review & Confirm')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_listeningConfirm)
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 2,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.hearing,
                        color: theme.colorScheme.onPrimaryContainer),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Listening (8s): Say "haan" to confirm or "nahi" to cancel',
                        textAlign: TextAlign.center,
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _editing
                    ? Column(
                        children: [
                          TextField(
                            controller: _customerCtrl,
                            decoration:
                                const InputDecoration(labelText: 'Customer'),
                          ),
                          const SizedBox(height: 12),
                          if (!isPayment) ...[
                            TextField(
                              controller: _itemCtrl,
                              decoration:
                                  const InputDecoration(labelText: 'Item'),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _qtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Qty'),
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                            controller: _amountCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'Amount (₹)'),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _statusCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Status (paid / baaki)'),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: theme.colorScheme.outline, width: 1.5),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isPayment
                                      ? Icons.payments_outlined
                                      : Icons.shopping_bag_outlined,
                                  size: 20,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isPayment ? 'PAYMENT' : 'SALE',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 24),
                          _row('Customer', '${_draft['customer'] ?? '-'}'),
                          _row('Item',
                              isPayment ? 'Payment' : '${_draft['item'] ?? '-'}'),
                          _row(
                            'Qty',
                            isPayment
                                ? '-'
                                : '${_draft['qty'] ?? '-'} ${_draft['unit'] ?? ''}'
                                    .trim(),
                          ),
                          _row('Amount', '₹${_draft['amount'] ?? '-'}'),
                          _row('Status', '${_draft['status'] ?? 'paid'}'),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 56,
              child: ElevatedButton.icon(
                onPressed: _confirm,
                icon: const Icon(Icons.check_circle),
                label: const Text(
                  'Confirm',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: () {
                  _stopVoiceWindow();
                  setState(() {
                    if (_editing) _applyEdits();
                    _editing = !_editing;
                  });
                },
                icon: Icon(_editing ? Icons.done : Icons.edit),
                label: Text(
                  _editing ? 'Apply Edits' : 'Edit',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: _cancel,
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancel', style: TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
