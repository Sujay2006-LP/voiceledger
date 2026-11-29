// lib/screens/home_screen.dart — Main VoiceLedger Home Screen
// ==============================================================
// Contains:
//   • Large "Tap and speak" mic button (>= 56 px)
//   • Type-instead text box + Send button
//   • Hands-free "Munimji" wake-word switch (off by default) with
//     "Listening for Munimji" indicator and one-tap off switch
//   • Three summary cards: Today's sales, Pending payments, Low stock
//   • Navigation buttons to Ledger and Test Speech screens

import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../services/wake_word.dart';
import 'ledger_screen.dart';
import 'listening_screen.dart';
import 'question_screen.dart';
import 'review_screen.dart';
import 'test_speech_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final SpeechService _speech = SpeechService();
  final TtsService _tts = TtsService();
  final TextEditingController _textCtrl = TextEditingController();

  Map<String, dynamic>? _state;
  bool _loadingState = true;
  bool _busy = false;
  bool _speechAvailable = true;
  bool _handsFree = false;
  bool _wakeLoopActive = false;

  String? _statusMessage;
  Map<String, dynamic>? _offlinePreview;

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  Future<void> _initAll() async {
    final avail = await _speech.initialize();
    if (mounted) {
      setState(() => _speechAvailable = avail);
    }
    await _loadState();
  }

  Future<void> _loadState() async {
    setState(() => _loadingState = true);
    try {
      final data = await ApiService.getState();
      if (mounted) {
        setState(() {
          _state = data;
          _loadingState = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingState = false;
          _statusMessage ??= 'Cannot reach server. Offline mode active.';
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Hands-free wake-word loop ("Munimji")
  // ---------------------------------------------------------------------------

  Future<void> _toggleHandsFree(bool enabled) async {
    if (enabled && !_speechAvailable) {
      setState(() {
        _handsFree = false;
        _statusMessage = 'Voice is not available here, type instead';
      });
      return;
    }

    setState(() {
      _handsFree = enabled;
      _wakeLoopActive = enabled;
    });

    if (!enabled) {
      await _speech.stopListening();
      return;
    }

    _runWakeLoop();
  }

  Future<void> _runWakeLoop() async {
    while (mounted && _handsFree && _wakeLoopActive) {
      if (_tts.isSpeaking || _busy) {
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }

      final heard = await _listenOnce(listenFor: const Duration(seconds: 6));
      if (!mounted || !_handsFree) break;

      if (heard != null && heard.trim().isNotEmpty) {
        final command = stripWake(heard);
        if (command != null) {
          await _handleWakeCommand(command);
        }
      }

      // Listen again ~300 ms after each session.
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<String?> _listenOnce({
    Duration listenFor = const Duration(seconds: 8),
  }) async {
    final completer = Completer<String?>();
    String latest = '';

    final ok = await _speech.startListening(
      listenFor: listenFor,
      pauseFor: const Duration(seconds: 2),
      onResult: (text, isFinal) {
        latest = text;
        if (isFinal && !completer.isCompleted) {
          completer.complete(text);
        }
      },
    );

    if (!ok) {
      if (!completer.isCompleted) completer.complete(null);
      return null;
    }

    // Safety timeout in case finalResult does not fire.
    Future.delayed(listenFor + const Duration(seconds: 1), () {
      if (!completer.isCompleted) {
        _speech.stopListening();
        completer.complete(latest);
      }
    });

    return completer.future;
  }

  Future<void> _handleWakeCommand(String command) async {
    await _speech.stopListening();
    if (command.isEmpty) {
      // Name only -> say "Haan ji?" and capture the next sentence.
      await _tts.speak('Haan ji?');
      if (!mounted) return;
      final nextSentence = await Navigator.push<String?>(
        context,
        MaterialPageRoute(
          builder: (_) => ListeningScreen(
            speech: _speech,
            prompt: 'Haan ji? Speak your entry...',
          ),
        ),
      );
      if (nextSentence != null && nextSentence.trim().isNotEmpty) {
        await _processText(nextSentence.trim());
      }
    } else {
      await _processText(command);
    }
  }

  // ---------------------------------------------------------------------------
  // Tap-and-speak + text submission + interpret/question/review flow
  // ---------------------------------------------------------------------------

  Future<void> _tapAndSpeak() async {
    final wasHandsFree = _handsFree;
    if (wasHandsFree) {
      setState(() => _wakeLoopActive = false);
      await _speech.stopListening();
    }

    if (!_speechAvailable) {
      setState(() {
        _statusMessage = 'Voice is not available here, type instead';
      });
      return;
    }

    final heard = await Navigator.push<String?>(
      context,
      MaterialPageRoute(
        builder: (_) => ListeningScreen(speech: _speech),
      ),
    );

    if (heard != null && heard.trim().isNotEmpty) {
      await _processText(heard.trim());
    }

    if (wasHandsFree && mounted && _handsFree) {
      setState(() => _wakeLoopActive = true);
      Future.delayed(const Duration(milliseconds: 300), _runWakeLoop);
    }
  }

  Future<void> _submitTyped() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    _textCtrl.clear();
    await _processText(text);
  }

  Future<void> _processText(
    String text, {
    Map<String, dynamic>? draft,
    String? field,
  }) async {
    setState(() {
      _busy = true;
      _offlinePreview = null;
      _statusMessage = null;
    });

    try {
      final res = await ApiService.interpret(text, draft: draft, field: field);
      if (!mounted) return;
      setState(() => _busy = false);

      final kind = res['kind'];

      if (kind == 'error') {
        final code = res['code']?.toString() ?? 'unclear';
        final msg = _errorText(code);
        setState(() => _statusMessage = msg);
        await _tts.speak(msg);
        return;
      }

      if (kind == 'query') {
        final answer = res['answer']?.toString() ?? '';
        setState(() => _statusMessage = answer);
        await _tts.speak(answer);
        return;
      }

      if (kind == 'draft') {
        final nextDraft = Map<String, dynamic>.from(res['draft'] as Map);
        final issue = res['issue'] as Map<String, dynamic>?;

        if (issue != null) {
          final answer = await Navigator.push<String?>(
            context,
            MaterialPageRoute(
              builder: (_) => QuestionScreen(
                draft: nextDraft,
                issue: issue,
                tts: _tts,
                speech: _speech,
              ),
            ),
          );
          if (answer != null && answer.trim().isNotEmpty && mounted) {
            await _processText(
              answer.trim(),
              draft: nextDraft,
              field: issue['field']?.toString(),
            );
          }
          return;
        }

        // No issue -> show Review screen.
        final reviewResult = await Navigator.push<Map<String, dynamic>?>(
          context,
          MaterialPageRoute(
            builder: (_) => ReviewScreen(
              draft: nextDraft,
              tts: _tts,
              speech: _speech,
            ),
          ),
        );

        if (reviewResult != null &&
            reviewResult['action'] == 'confirm' &&
            mounted) {
          final confirmedDraft =
              Map<String, dynamic>.from(reviewResult['draft'] as Map);
          await _confirmDraft(confirmedDraft);
        } else if (mounted) {
          setState(() => _statusMessage = 'Cancelled. Nothing was saved.');
        }
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMessage = 'Error: ${e.message}';
      });
      await _tts.speak('Sorry, there was an error.');
    } catch (_) {
      // API unreachable -> friendly message + tiny offline parser (never saves).
      if (!mounted) return;
      final preview = ApiService.offlineParse(text);
      setState(() {
        _busy = false;
        _statusMessage =
            'Server is unreachable right now. Showing offline preview (nothing saved).';
        _offlinePreview = preview;
      });
      await _tts.speak('Cannot reach server. Nothing was saved.');
    }
  }

  Future<void> _confirmDraft(Map<String, dynamic> draft) async {
    setState(() => _busy = true);
    try {
      final res = await ApiService.confirm(draft);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _state = res['state'] as Map<String, dynamic>?;
        _statusMessage = 'Done! Entry saved.';
      });
      await _tts.speak('Done');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMessage = 'Could not save entry. Server unreachable.';
      });
      await _tts.speak('Could not save entry.');
    }
  }

  String _errorText(String code) {
    switch (code) {
      case 'nospeech':
        return 'I did not hear anything. Please try again.';
      case 'cancelled':
        return 'Cancelled.';
      default:
        return 'Sorry, I did not understand that. Please try again.';
    }
  }

  @override
  void dispose() {
    _handsFree = false;
    _wakeLoopActive = false;
    _speech.cancel();
    _tts.stop();
    _textCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // UI helpers
  // ---------------------------------------------------------------------------

  Widget _summaryCard(String title, String value, Color accent) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayTotal = (_state?['today_total'] as num?)?.toStringAsFixed(0) ?? '0';
    final pendingTotal =
        (_state?['pending_total'] as num?)?.toStringAsFixed(0) ?? '0';
    final lowStock = (_state?['low_stock'] as List?) ?? [];
    final lowStockLabel = lowStock.isEmpty
        ? 'All OK'
        : lowStock.map((p) => '${p['name']} (${p['stock']})').join(', ');

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'VoiceLedger',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy || _loadingState) const LinearProgressIndicator(),

          // Hands-free indicator banner with one-tap off switch
          if (_handsFree)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.green.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.shade800, width: 2),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hearing, color: Colors.green, size: 28),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Listening for Munimji',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 56,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade700,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => _toggleHandsFree(false),
                      child: const Text('Turn Off', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),

          // Hands-free toggle row
          Card(
            child: SwitchListTile(
              title: const Text(
                'Hands-free ("Munimji")',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              subtitle: const Text('Off by default'),
              value: _handsFree,
              onChanged: _toggleHandsFree,
            ),
          ),
          const SizedBox(height: 12),

          // Large "Tap and speak" mic button (>= 56 px)
          SizedBox(
            height: 72,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE65100),
                foregroundColor: Colors.white,
              ),
              onPressed: _busy ? null : _tapAndSpeak,
              icon: const Icon(Icons.mic, size: 32),
              label: const Text(
                'Tap and speak',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          if (!_speechAvailable)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Voice is not available here, type instead',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.red,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          const SizedBox(height: 16),

          // Type-instead text box
          TextField(
            controller: _textCtrl,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(
              labelText: 'Type instead (e.g. Ramesh ko 2 kg rice diya baaki)',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submitTyped(),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: _busy ? null : _submitTyped,
              icon: const Icon(Icons.send),
              label: const Text('Send', style: TextStyle(fontSize: 18)),
            ),
          ),

          // Status / answer / error display
          if (_statusMessage != null) ...[
            const SizedBox(height: 14),
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _statusMessage!,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],

          // Offline parser preview (only shown if API unreachable)
          if (_offlinePreview != null) ...[
            const SizedBox(height: 8),
            Card(
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Offline guess: ${_offlinePreview!['intent_guess']} '
                  '(number: ${_offlinePreview!['number_found'] ?? '-'}) — '
                  '${_offlinePreview!['note']}',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          // Three dashboard cards: today's sales, pending payments, low stock
          _summaryCard("Today's Sales", '₹$todayTotal', Colors.green.shade800),
          _summaryCard(
              'Pending Payments', '₹$pendingTotal', Colors.red.shade800),
          _summaryCard('Low Stock', lowStockLabel, Colors.orange.shade900),

          const SizedBox(height: 20),

          // Navigation to Ledger and Test Speech
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LedgerScreen(initialState: _state),
                  ),
                );
                _loadState();
              },
              icon: const Icon(Icons.book),
              label: const Text('Open Ledger', style: TextStyle(fontSize: 18)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              onPressed: () async {
                final res = await Navigator.push<Map<String, dynamic>?>(
                  context,
                  MaterialPageRoute(builder: (_) => const TestSpeechScreen()),
                );
                if (res != null && mounted) {
                  final text = res['text']?.toString() ?? '';
                  if (res['type'] == 'wake') {
                    final cmd = stripWake(text);
                    if (cmd != null) {
                      await _handleWakeCommand(cmd);
                    } else {
                      setState(() {
                        _statusMessage = 'No wake word found in "$text"';
                      });
                    }
                  } else if (text.isNotEmpty) {
                    await _processText(text);
                  }
                }
              },
              icon: const Icon(Icons.science),
              label: const Text('Test Speech', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    );
  }
}
