// lib/screens/voice_screen.dart — Central Dora Voice Tab
// ========================================================
// Shows:
//   • Voice state machine pill: IDLE -> AWAKE -> CAPTURE -> PROCESS -> REVIEW/QUESTION -> SAVE
//   • Large animated listening circle (>= 56 px tap target)
//   • Live transcript box
//   • Type command box + "Test wake word" box (for noisy-room demos)

import 'package:flutter/material.dart';
import 'main_shell.dart';

class VoiceScreen extends StatefulWidget {
  final VoiceFlowState voiceState;
  final bool handsFree;
  final bool speechAvailable;
  final bool busy;
  final String liveTranscript;
  final String? bannerMessage;
  final Map<String, dynamic>? offlinePreview;
  final VoidCallback onTapAndSpeak;
  final Future<void> Function(bool) onToggleHandsFree;
  final Future<void> Function(String) onSubmitCommand;
  final Future<void> Function(String) onTestWakeWord;

  const VoiceScreen({
    super.key,
    required this.voiceState,
    required this.handsFree,
    required this.speechAvailable,
    required this.busy,
    required this.liveTranscript,
    required this.bannerMessage,
    required this.offlinePreview,
    required this.onTapAndSpeak,
    required this.onToggleHandsFree,
    required this.onSubmitCommand,
    required this.onTestWakeWord,
  });

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen>
    with SingleTickerProviderStateMixin {
  final _cmdCtrl = TextEditingController();
  final _wakeCtrl = TextEditingController(
    text: 'Hey Dora, Ramesh ka kitna baaki hai',
  );
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _cmdCtrl.dispose();
    _wakeCtrl.dispose();
    super.dispose();
  }

  String _stateLabel(VoiceFlowState s) {
    switch (s) {
      case VoiceFlowState.idle:
        return 'IDLE';
      case VoiceFlowState.awake:
        return 'AWAKE';
      case VoiceFlowState.capture:
        return 'CAPTURE';
      case VoiceFlowState.process:
        return 'PROCESS';
      case VoiceFlowState.review:
        return 'REVIEW';
      case VoiceFlowState.question:
        return 'QUESTION';
      case VoiceFlowState.save:
        return 'SAVE';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = widget.handsFree || widget.voiceState != VoiceFlowState.idle;

    return Scaffold(
      appBar: AppBar(title: const Text('Dora — Voice Assistant')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.busy) const LinearProgressIndicator(),

          // State machine chip
          Center(
            child: Chip(
              avatar: Icon(
                active ? Icons.graphic_eq : Icons.pause_circle_outline,
                color: theme.colorScheme.primary,
              ),
              label: Text(
                'State: ${_stateLabel(widget.voiceState)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Large animated listening circle
          Center(
            child: AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (context, child) {
                final scale = active ? (1.0 + _pulseCtrl.value * 0.12) : 1.0;
                return Transform.scale(scale: scale, child: child);
              },
              child: Semantics(
                button: true,
                label: 'Tap to speak to Dora',
                child: InkWell(
                  onTap: widget.busy ? null : widget.onTapAndSpeak,
                  borderRadius: BorderRadius.circular(80),
                  child: Container(
                    width: 144,
                    height: 144,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active
                          ? theme.colorScheme.primary
                          : theme.colorScheme.primaryContainer,
                      border: Border.all(
                        color: theme.colorScheme.primary,
                        width: 4,
                      ),
                    ),
                    child: Icon(
                      active ? Icons.hearing : Icons.mic,
                      size: 64,
                      color: active
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.speechAvailable
                ? 'Tap the circle and speak'
                : 'Microphone unavailable here — type below instead',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),

          // Live transcript box
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Live Transcript', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    widget.liveTranscript.isEmpty
                        ? 'Say "Hey Dora, Ramesh ko 3 kilo rice diya, 240 rupaye, baaki hai"'
                        : widget.liveTranscript,
                    style: theme.textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ),

          if (widget.bannerMessage != null) ...[
            const SizedBox(height: 8),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  widget.bannerMessage!,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ],

          if (widget.offlinePreview != null) ...[
            const SizedBox(height: 8),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Offline preview: ${widget.offlinePreview!['intent_guess']} '
                  '(number: ${widget.offlinePreview!['number_found'] ?? '-'}) — '
                  '${widget.offlinePreview!['note']}',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Hands-free toggle
          Card(
            child: SwitchListTile(
              title: const Text('Hands-free ("Hey Dora")'),
              subtitle: const Text('Off by default; runs only while app is open'),
              value: widget.handsFree,
              onChanged: widget.onToggleHandsFree,
            ),
          ),

          const SizedBox(height: 16),
          Text('Type a command', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _cmdCtrl,
            decoration: const InputDecoration(
              labelText: 'e.g. Ramesh ko 3 kilo rice diya, 240 rupaye, baaki hai',
            ),
            onSubmitted: (val) {
              if (val.trim().isNotEmpty) {
                widget.onSubmitCommand(val.trim());
                _cmdCtrl.clear();
              }
            },
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: widget.busy
                ? null
                : () {
                    final val = _cmdCtrl.text.trim();
                    if (val.isNotEmpty) {
                      widget.onSubmitCommand(val);
                      _cmdCtrl.clear();
                    }
                  },
            icon: const Icon(Icons.send),
            label: const Text('Send to Dora'),
          ),

          const SizedBox(height: 24),
          Text('Test wake word (noisy room demo)',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _wakeCtrl,
            decoration: const InputDecoration(
              labelText: 'Type wake phrase + command',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: widget.busy
                ? null
                : () => widget.onTestWakeWord(_wakeCtrl.text),
            icon: const Icon(Icons.hearing),
            label: const Text('Test wake word'),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
