// lib/screens/main_shell.dart — 5-tab navigation shell + central Dora mic
// =========================================================================
// Bottom navigation with 5 tabs plus a large central "Dora" mic button:
//   0: Home
//   1: Customers
//   2: Dora (Voice)
//   3: Stock
//   4: More
//
// Also manages:
//   • Shared SpeechService & TtsService
//   • Hands-free "Listening for Dora" loop (off by default, 300ms pause,
//     pauses while TTS speaks, 8s capture / 1.8s silence after "Haan ji?")
//   • Loading user profile & settings from backend

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/strings.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../services/voice_match_service.dart';
import '../services/wake_word.dart';
import 'customers_screen.dart';
import 'home_screen.dart';
import 'listening_screen.dart';
import 'login_screen.dart';
import 'more_screen.dart';
import 'question_screen.dart';
import 'review_screen.dart';
import 'stock_screen.dart';
import 'voice_screen.dart';

enum VoiceFlowState { idle, awake, capture, process, review, question, save }

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final SpeechService _speech = SpeechService();
  final TtsService _tts = TtsService();

  int _tabIndex = 0;
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _shopState;
  bool _loadingState = true;
  String? _stateError;

  // Voice & Settings state
  bool _speechAvailable = true;
  bool _handsFree = false;
  bool _strictWake = true;
  bool _voiceEnabled = true;
  double _speechRate = 1.0;
  List<String> _extraAliases = [];

  VoiceFlowState _voiceState = VoiceFlowState.idle;
  String _liveTranscript = '';
  String? _voiceBannerMessage;
  Map<String, dynamic>? _offlinePreview;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final avail = await _speech.initialize();
    final cachedUser = await AuthService.getCachedUser();
    final aliases = await VoiceMatchService.getAllExtraAliases();

    if (mounted) {
      setState(() {
        _speechAvailable = avail;
        _user = cachedUser;
        _extraAliases = aliases;
      });
    }

    await _loadSettingsAndState();
  }

  Future<void> _handleUnauthorized() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<void> _loadSettingsAndState() async {
    final token = await AuthService.getToken();
    if (token == null) {
      await _handleUnauthorized();
      return;
    }

    setState(() {
      _loadingState = true;
      _stateError = null;
    });

    try {
      final results = await Future.wait([
        ApiService.me(token: token),
        ApiService.getSettings(token: token),
        ApiService.getState(token: token),
      ]);

      if (!mounted) return;
      final me = results[0];
      final settings = results[1];
      final shopState = results[2];

      final lang = settings['language']?.toString() ?? 'en';
      final theme = settings['theme']?.toString() ?? 'system';
      final strict = (settings['strict_wake'] ?? 1) == 1;
      final rate = (settings['speech_rate'] as num?)?.toDouble() ?? 1.0;
      await _tts.setSpeechRate(rate);

      if (mounted) {
        VoiceLedgerApp.of(context)?.setLanguage(lang);
        VoiceLedgerApp.of(context)?.setThemeKey(theme);
        setState(() {
          _user = me;
          _strictWake = strict;
          _speechRate = rate;
          _shopState = shopState;
          _loadingState = false;
        });
      }
    } on UnauthorizedException {
      await _handleUnauthorized();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingState = false;
        _stateError = e.toString();
      });
    }
  }

  Future<void> refreshState() async {
    final token = await AuthService.getToken();
    if (token == null) {
      await _handleUnauthorized();
      return;
    }
    try {
      final data = await ApiService.getState(token: token);
      if (mounted) {
        setState(() {
          _shopState = data;
          _stateError = null;
        });
      }
    } on UnauthorizedException {
      await _handleUnauthorized();
    } catch (e) {
      if (mounted) setState(() => _stateError = e.toString());
    }
  }

  Future<void> reloadAliases() async {
    final aliases = await VoiceMatchService.getAllExtraAliases();
    if (mounted) setState(() => _extraAliases = aliases);
  }

  // ---------------------------------------------------------------------------
  // Settings callbacks (called from SettingsScreen)
  // ---------------------------------------------------------------------------

  Future<void> updateVoiceSettings({
    bool? voiceEnabled,
    bool? handsFree,
    bool? strictWake,
    double? speechRate,
  }) async {
    if (voiceEnabled != null) {
      _tts.enabled = voiceEnabled;
      setState(() => _voiceEnabled = voiceEnabled);
    }
    if (strictWake != null) {
      setState(() => _strictWake = strictWake);
    }
    if (speechRate != null) {
      await _tts.setSpeechRate(speechRate);
      setState(() => _speechRate = speechRate);
    }
    if (handsFree != null) {
      await _toggleHandsFree(handsFree);
    }
  }

  // ---------------------------------------------------------------------------
  // Hands-free wake-word loop ("Hey Dora")
  // ---------------------------------------------------------------------------

  Future<void> _toggleHandsFree(bool enabled) async {
    if (enabled && !_speechAvailable) {
      setState(() {
        _handsFree = false;
        _voiceBannerMessage = 'Voice is not available here, type instead.';
      });
      return;
    }

    setState(() {
      _handsFree = enabled;
      if (!enabled) {
        _voiceState = VoiceFlowState.idle;
      }
    });

    if (!enabled) {
      await _speech.stopListening();
      return;
    }

    _runWakeLoop();
  }

  Future<void> _runWakeLoop() async {
    while (mounted && _handsFree) {
      if (_tts.isSpeaking || _busy) {
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }

      final heard = await _listenOnce(
        listenFor: const Duration(seconds: 6),
        pauseFor: const Duration(milliseconds: 1800),
      );
      if (!mounted || !_handsFree) break;

      if (heard != null && heard.trim().isNotEmpty) {
        if (mounted) setState(() => _liveTranscript = heard);
        final cmd = stripWake(
          heard,
          strictMode: _strictWake,
          extraAliases: _extraAliases,
        );
        if (cmd != null) {
          await _handleWakeCommand(cmd);
        }
      }

      // Listen again ~300 ms after each session.
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<String?> _listenOnce({
    Duration listenFor = const Duration(seconds: 8),
    Duration pauseFor = const Duration(milliseconds: 1800),
  }) async {
    final completer = Completer<String?>();
    String latest = '';

    final ok = await _speech.startListening(
      listenFor: listenFor,
      pauseFor: pauseFor,
      onResult: (text, isFinal) {
        latest = text;
        if (mounted) setState(() => _liveTranscript = text);
        if (isFinal && !completer.isCompleted) {
          completer.complete(text);
        }
      },
    );

    if (!ok) {
      if (!completer.isCompleted) completer.complete(null);
      return null;
    }

    Future.delayed(listenFor + const Duration(milliseconds: 500), () {
      if (!completer.isCompleted) {
        _speech.stopListening();
        completer.complete(latest);
      }
    });

    return completer.future;
  }

  Future<void> _handleWakeCommand(String command) async {
    await _speech.stopListening();
    if (mounted) setState(() => _voiceState = VoiceFlowState.awake);

    if (command.isEmpty) {
      // Name only -> play a chime, say "Haan ji?", capture next sentence (8s max, 1.8s silence).
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {}
      await _tts.speak('Haan ji?');
      if (!mounted) return;

      setState(() => _voiceState = VoiceFlowState.capture);
      final nextSentence = await Navigator.push<String?>(
        context,
        MaterialPageRoute(
          builder: (_) => ListeningScreen(
            speech: _speech,
            prompt: 'Haan ji? Speak your entry...',
            listenFor: const Duration(seconds: 8),
            pauseFor: const Duration(milliseconds: 1800),
          ),
        ),
      );
      if (nextSentence != null && nextSentence.trim().isNotEmpty) {
        await processVoiceOrText(nextSentence.trim());
      } else if (mounted) {
        setState(() => _voiceState = VoiceFlowState.idle);
      }
    } else {
      await processVoiceOrText(command);
    }
  }

  // ---------------------------------------------------------------------------
  // Public voice/text pipeline (IDLE -> CAPTURE -> PROCESS -> REVIEW/QUESTION -> SAVE -> IDLE)
  // ---------------------------------------------------------------------------

  Future<void> tapAndSpeak({String? prefillPrompt}) async {
    final wasHandsFree = _handsFree;
    if (wasHandsFree) {
      await _speech.stopListening();
    }

    if (!_speechAvailable) {
      setState(() {
        _voiceBannerMessage = 'Voice is not available here, type instead.';
        _tabIndex = 2;
      });
      return;
    }

    setState(() => _voiceState = VoiceFlowState.capture);
    final heard = await Navigator.push<String?>(
      context,
      MaterialPageRoute(
        builder: (_) => ListeningScreen(
          speech: _speech,
          prompt: prefillPrompt ?? "I'm listening...",
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(milliseconds: 1800),
        ),
      ),
    );

    if (heard != null && heard.trim().isNotEmpty) {
      await processVoiceOrText(heard.trim());
    } else if (mounted) {
      setState(() => _voiceState = VoiceFlowState.idle);
    }

    if (wasHandsFree && mounted && _handsFree) {
      Future.delayed(const Duration(milliseconds: 300), _runWakeLoop);
    }
  }

  Future<void> processWakeInput(String text) async {
    final cmd = stripWake(
      text,
      strictMode: _strictWake,
      extraAliases: _extraAliases,
    );
    if (cmd == null) {
      setState(() {
        _voiceBannerMessage = 'No wake word found in "$text".';
      });
      return;
    }
    await _handleWakeCommand(cmd);
  }

  Future<void> processVoiceOrText(
    String text, {
    Map<String, dynamic>? draft,
    String? field,
  }) async {
    final token = await AuthService.getToken();
    if (token == null) {
      await _handleUnauthorized();
      return;
    }

    setState(() {
      _busy = true;
      _voiceState = VoiceFlowState.process;
      _liveTranscript = text;
      _offlinePreview = null;
      _voiceBannerMessage = null;
    });

    try {
      final res = await ApiService.interpret(
        token: token,
        text: text,
        draft: draft,
        field: field,
      );
      if (!mounted) return;
      setState(() => _busy = false);

      final kind = res['kind'];
      if (kind == 'error') {
        final code = res['code']?.toString() ?? 'unclear';
        final msg = _errorText(code);
        setState(() {
          _voiceBannerMessage = msg;
          _voiceState = VoiceFlowState.idle;
        });
        await _tts.speak(msg);
        return;
      }

      if (kind == 'query') {
        final answer = res['answer']?.toString() ?? '';
        setState(() {
          _voiceBannerMessage = answer;
          _voiceState = VoiceFlowState.idle;
        });
        await _tts.speak(answer);
        return;
      }

      if (kind == 'draft') {
        final nextDraft = Map<String, dynamic>.from(res['draft'] as Map);
        final issue = res['issue'] as Map<String, dynamic>?;

        if (issue != null) {
          setState(() => _voiceState = VoiceFlowState.question);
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
            await processVoiceOrText(
              answer.trim(),
              draft: nextDraft,
              field: issue['field']?.toString(),
            );
          } else if (mounted) {
            setState(() => _voiceState = VoiceFlowState.idle);
          }
          return;
        }

        // No issue -> Review card
        setState(() => _voiceState = VoiceFlowState.review);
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
          await _confirmDraft(token, confirmedDraft);
        } else if (mounted) {
          setState(() {
            _voiceBannerMessage = 'Cancelled. Nothing was saved.';
            _voiceState = VoiceFlowState.idle;
          });
        }
      }
    } on UnauthorizedException {
      await _handleUnauthorized();
    } catch (e) {
      if (!mounted) return;
      final preview = ApiService.offlineParse(text);
      setState(() {
        _busy = false;
        _voiceState = VoiceFlowState.idle;
        _voiceBannerMessage =
            'Server unreachable or error: $e. Showing offline preview (nothing saved).';
        _offlinePreview = preview;
      });
      await _tts.speak('Could not reach server. Nothing was saved.');
    }
  }

  Future<void> _confirmDraft(String token, Map<String, dynamic> draft) async {
    setState(() {
      _busy = true;
      _voiceState = VoiceFlowState.save;
    });
    try {
      final res = await ApiService.confirm(token: token, draft: draft);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _shopState = res['state'] as Map<String, dynamic>?;
        _voiceBannerMessage = 'Done! Entry saved.';
        _voiceState = VoiceFlowState.idle;
      });
      await _tts.speak('Done');
    } on UnauthorizedException {
      await _handleUnauthorized();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _voiceState = VoiceFlowState.idle;
        _voiceBannerMessage = 'Could not save entry: $e';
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
    _speech.cancel();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = VoiceLedgerApp.of(context)?.language ?? 'en';
    final s = appStrings(lang);
    final theme = Theme.of(context);

    final pages = [
      HomeScreen(
        user: _user,
        shopState: _shopState,
        loading: _loadingState,
        error: _stateError,
        handsFree: _handsFree,
        voiceBannerMessage: _voiceBannerMessage,
        onRefresh: refreshState,
        onToggleHandsFree: _toggleHandsFree,
        onQuickCommand: (prompt) => tapAndSpeak(prefillPrompt: prompt),
        onTrySample: processVoiceOrText,
        onGoToTab: (i) => setState(() => _tabIndex = i),
      ),
      CustomersScreen(
        user: _user,
        onTakePayment: (customerName) {
          setState(() => _tabIndex = 2);
          processVoiceOrText('$customerName ne payment diya');
        },
        onUnauthorized: _handleUnauthorized,
      ),
      VoiceScreen(
        voiceState: _voiceState,
        handsFree: _handsFree,
        speechAvailable: _speechAvailable,
        busy: _busy,
        liveTranscript: _liveTranscript,
        bannerMessage: _voiceBannerMessage,
        offlinePreview: _offlinePreview,
        onTapAndSpeak: () => tapAndSpeak(),
        onToggleHandsFree: _toggleHandsFree,
        onSubmitCommand: processVoiceOrText,
        onTestWakeWord: processWakeInput,
      ),
      StockScreen(
        user: _user,
        onUnauthorized: _handleUnauthorized,
      ),
      MoreScreen(
        user: _user,
        voiceEnabled: _voiceEnabled,
        handsFree: _handsFree,
        strictWake: _strictWake,
        speechRate: _speechRate,
        onUpdateVoiceSettings: updateVoiceSettings,
        onTryCommand: (cmd) {
          setState(() => _tabIndex = 2);
          processVoiceOrText(cmd);
        },
        onTestWakeResult: (res) async {
          setState(() => _tabIndex = 2);
          final text = res['text']?.toString() ?? '';
          if (res['type'] == 'wake') {
            await processWakeInput(text);
          } else if (text.isNotEmpty) {
            await processVoiceOrText(text);
          }
        },
        onAliasesChanged: reloadAliases,
        onLogout: _handleUnauthorized,
      ),
    ];

    return Scaffold(
      body: Column(
        children: [
          // Live "Listening for Dora" bar with one-tap off switch
          if (_handsFree)
            Material(
              color: theme.colorScheme.primaryContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.hearing,
                          color: theme.colorScheme.onPrimaryContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s['wake_listening'] ?? 'Listening for Dora',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Turn off hands-free Dora listening',
                        child: TextButton.icon(
                          onPressed: () => _toggleHandsFree(false),
                          icon: const Icon(Icons.mic_off),
                          label: const Text('Off'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: pages[_tabIndex]),
        ],
      ),
      // Central prominent Dora mic button + 5-tab navigation
      floatingActionButton: Semantics(
        button: true,
        label: 'Talk to Dora',
        child: SizedBox(
          width: 64,
          height: 64,
          child: FloatingActionButton(
            heroTag: 'dora_fab',
            onPressed: () {
              if (_tabIndex == 2) {
                tapAndSpeak();
              } else {
                setState(() => _tabIndex = 2);
              }
            },
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            tooltip: 'Dora',
            child: Icon(_handsFree ? Icons.hearing : Icons.mic, size: 32),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline),
            selectedIcon: const Icon(Icons.people),
            label: s['customers'] ?? 'Customers',
          ),
          NavigationDestination(
            icon: const Icon(Icons.mic_none),
            selectedIcon: const Icon(Icons.mic),
            label: 'Dora',
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            selectedIcon: const Icon(Icons.inventory_2),
            label: s['stock'] ?? 'Stock',
          ),
          NavigationDestination(
            icon: const Icon(Icons.more_horiz),
            selectedIcon: const Icon(Icons.menu),
            label: s['more'] ?? 'More',
          ),
        ],
      ),
    );
  }
}
