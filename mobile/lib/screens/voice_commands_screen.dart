import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../theme.dart';
import '../voice_config.dart';
import '../widgets/custom_button.dart';
import '../widgets/voice_phrase_card.dart';

class VoiceCommandsScreen extends StatefulWidget {
  const VoiceCommandsScreen({super.key});

  @override
  State<VoiceCommandsScreen> createState() => _VoiceCommandsScreenState();
}

class _VoiceCommandsScreenState extends State<VoiceCommandsScreen> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final TextEditingController _distressPhraseController = TextEditingController(
    text: VoiceDefaults.triggerPhrase,
  );
  final TextEditingController _cancelPhraseController = TextEditingController(
    text: VoiceDefaults.cancelPhrase,
  );
  bool _testListening = false;
  bool _testAvailable = false;
  String _testStatus = 'Idle';
  String _heardText = '';
  String _matchResult = '-';

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _speech.stop();
    _distressPhraseController.dispose();
    _cancelPhraseController.dispose();
    super.dispose();
  }

  void _testVoiceRecognition() {
    if (_testListening) {
      _stopTestListening();
    } else {
      _startTestListening();
    }
  }

  Future<void> _startTestListening() async {
    try {
      if (!_testAvailable) {
        _testAvailable = await _speech.initialize(
          onStatus: (s) {
            if (!mounted) return;
            setState(() {
              _testStatus = s;
              _testListening = s.toLowerCase().contains('listening');
            });
          },
          onError: (e) {
            if (!mounted) return;
            setState(() {
              _testStatus = 'error: ${e.errorMsg}';
              _testListening = false;
            });
          },
          debugLogging: false,
        );
      }

      if (!_testAvailable) {
        if (!mounted) return;
        setState(() => _testStatus = 'Speech recognizer unavailable');
        return;
      }

      setState(() {
        _testListening = true;
        _testStatus = 'listening';
        _heardText = '';
        _matchResult = '-';
      });

      await _speech.listen(
        onResult: (r) {
          final heard = r.recognizedWords.trim();
          if (heard.isEmpty || !mounted) return;
          final trigger = _normalize(_distressPhraseController.text);
          final cancel = _normalize(_cancelPhraseController.text);
          final normHeard = _normalize(heard);

          String result = 'No match';
          if (_matches(normHeard, trigger)) result = 'Matched SOS trigger';
          if (_matches(normHeard, cancel)) result = 'Matched cancel phrase';

          setState(() {
            _heardText = heard;
            _matchResult = result;
          });
        },
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
          cancelOnError: false,
        ),
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _testListening = false;
        _testStatus = 'listen failed';
      });
    }
  }

  Future<void> _stopTestListening() async {
    try {
      await _speech.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _testListening = false;
      _testStatus = 'stopped';
    });
  }

  String _normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _matches(String heard, String phrase) {
    if (heard.isEmpty || phrase.isEmpty) return false;
    if (heard.contains(phrase)) return true;
    final phraseTokens = phrase.split(' ').where((t) => t.isNotEmpty).toList();
    if (phraseTokens.isEmpty) return false;
    return phraseTokens.every((token) => heard.contains(token));
  }

  Future<void> _editPhrase({
    required String title,
    required TextEditingController controller,
  }) async {
    final editController = TextEditingController(text: controller.text);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: editController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Enter your secret phrase',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(editController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || next == null || next.isEmpty) return;
    setState(() {
      controller.text = next;
    });
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final trigger = prefs.getString(VoiceConfigKeys.triggerPhrase);
    final cancel = prefs.getString(VoiceConfigKeys.cancelPhrase);
    if (!mounted) return;
    setState(() {
      if (trigger != null && trigger.isNotEmpty) {
        _distressPhraseController.text = trigger;
      }
      if (cancel != null && cancel.isNotEmpty) {
        _cancelPhraseController.text = cancel;
      }
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      VoiceConfigKeys.triggerPhrase,
      _distressPhraseController.text.trim(),
    );
    await prefs.setString(
      VoiceConfigKeys.cancelPhrase,
      _cancelPhraseController.text.trim(),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Voice settings saved'),
        backgroundColor: AppTheme.successGreen,
      ),
    );
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacementNamed('/home');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.all(AppTheme.spacingM),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back,
                        color: AppTheme.textPrimary,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Text('Voice Commands', style: AppTheme.heading3),
                    const Spacer(),
                    TextButton(
                      onPressed: () {},
                      child: Text(
                        'Help',
                        style: AppTheme.bodyMedium.copyWith(
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTheme.spacingL),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Secure your safety', style: AppTheme.heading1),
                      const SizedBox(height: AppTheme.spacingM),
                      Text(
                        'Set your secret distress and cancel phrases. Choose phrases you can say naturally under pressure without drawing attention.',
                        style: AppTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppTheme.spacingXL),
                      // Distress Phrase Card
                      VoicePhraseCard(
                        title: 'SOS Trigger',
                        subtitle: 'Distress Phrase',
                        phraseText: _distressPhraseController.text,
                        isActive: true,
                        accentColor: AppTheme.primaryBlue,
                        onTest: _testVoiceRecognition,
                        onEdit: () {
                          _editPhrase(
                            title: 'Edit SOS Trigger Phrase',
                            controller: _distressPhraseController,
                          );
                        },
                      ),
                      const SizedBox(height: AppTheme.spacingL),
                      // Cancel Phrase Card
                      VoicePhraseCard(
                        title: 'Security Override',
                        subtitle: 'Cancel Phrase',
                        phraseText: _cancelPhraseController.text,
                        isActive: true,
                        accentColor: AppTheme.textSecondary,
                        onTest: _testVoiceRecognition,
                        onEdit: () {
                          _editPhrase(
                            title: 'Edit Cancel Phrase',
                            controller: _cancelPhraseController,
                          );
                        },
                      ),
                      const SizedBox(height: AppTheme.spacingL),
                      GestureDetector(
                        onTap: _testVoiceRecognition,
                        child: _DashedCard(
                          child: Row(
                            children: [
                              Icon(
                                _testListening ? Icons.stop_circle : Icons.mic,
                                color: AppTheme.textSecondary,
                                size: 20,
                              ),
                              const SizedBox(width: AppTheme.spacingM),
                              Expanded(
                                child: Text(
                                  _testListening
                                      ? 'Tap to Stop Voice Test'
                                      : 'Tap to Test Voice Recognition',
                                  style: AppTheme.bodyMedium.copyWith(
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingM),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppTheme.spacingM),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBackground.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(AppTheme.radiusM),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.06),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Test Status: $_testStatus', style: AppTheme.bodySmall),
                            const SizedBox(height: AppTheme.spacingXS),
                            Text(
                              _heardText.isEmpty ? 'Heard: -' : 'Heard: $_heardText',
                              style: AppTheme.bodySmall,
                            ),
                            const SizedBox(height: AppTheme.spacingXS),
                            Text('Match: $_matchResult', style: AppTheme.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingXL),
                      // Privacy Notice
                      Container(
                        padding: const EdgeInsets.all(AppTheme.spacingM),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBackground.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(AppTheme.radiusM),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.06),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.security,
                              color: AppTheme.primaryBlue,
                              size: 20,
                            ),
                            const SizedBox(width: AppTheme.spacingM),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'On-Device Processing',
                                    style: AppTheme.bodyMedium.copyWith(
                                      color: AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: AppTheme.spacingXS),
                                  Text(
                                    'Your voice phrases are encrypted and stored locally on your device. Alerto does not transmit your voice data to external servers.',
                                    style: AppTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Save Button
              Padding(
                padding: const EdgeInsets.all(AppTheme.spacingL),
                child: CustomButton(
                  text: 'Save Settings',
                  onPressed: _saveSettings,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedCard extends StatelessWidget {
  final Widget child;

  const _DashedCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedRRectPainter(
        color: Colors.white.withValues(alpha: 0.18),
        radius: AppTheme.radiusM,
        dashWidth: 6,
        dashSpace: 5,
        strokeWidth: 1,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppTheme.spacingM),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusM),
        ),
        child: child,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double dashWidth;
  final double dashSpace;
  final double strokeWidth;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.dashWidth,
    required this.dashSpace,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().toList();
    for (final metric in metrics) {
      double distance = 0;
      while (distance < metric.length) {
        final len = (distance + dashWidth).clamp(0, metric.length);
        final segment = metric.extractPath(distance, len.toDouble());
        canvas.drawPath(segment, paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashSpace != dashSpace ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
