import 'package:flutter/material.dart';
import 'package:flutter_embed_unity/flutter_embed_unity.dart';
import 'package:lottie/lottie.dart';
import 'package:scilense_ar_mobile/screens/sample%20lab%20act%20screens/lab_onboarding_screen.dart';
import 'package:scilense_ar_mobile/services/lab_instruction_tts.dart';

class UnityLabScreen extends StatefulWidget {
  /// Preferred: id or 0-based index matching LabActivitySO on Unity LabActManager.
  final String? labActivityId;

  /// Legacy: full JSON map. Only used to read `id` if [labActivityId] is null.
  final Map<String, dynamic>? activityJson;

  const UnityLabScreen({
    super.key,
    this.labActivityId,
    this.activityJson,
  });

  @override
  State<UnityLabScreen> createState() => _UnityLabScreenState();
}

class _UnityLabScreenState extends State<UnityLabScreen> {
  bool _sent = false;
  bool _leaving = false;
  bool _showDistanceGuide = false;
  bool _unityReady = false;
  bool _waitingCamera = false;
  bool _ttsEnabled = true;

  final LabInstructionTts _tts = LabInstructionTts();

  /// Resolves id for Unity LoadLabActivity (id string or array index).
  String? get _resolvedLabId {
    final direct = widget.labActivityId?.trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final fromJson = widget.activityJson?['id']?.toString().trim();
    if (fromJson != null && fromJson.isNotEmpty) return fromJson;

    return null;
  }

  void _markReady() {
    if (_unityReady || !mounted) return;
    setState(() {
      _unityReady = true;
      _waitingCamera = false;
    });
  }

  /// Tell Unity which baked lab to load. Call after scene_loaded (and optional early fallback).
  void _sendActivity({bool force = false}) {
    if (_sent && !force) return;

    final id = _resolvedLabId;
    if (id == null) {
      debugPrint(
        'UnityLabScreen: no labActivityId (or activityJson.id) — Unity will not switch lab.',
      );
      return;
    }

    sendToUnity('FlutterLabBridge', 'LoadLabActivity', id);
    _sent = true;
    debugPrint('sendToUnity FlutterLabBridge.LoadLabActivity("$id")');
  }

  void _resetLab() {
    if (_showDistanceGuide) {
      setState(() => _showDistanceGuide = false);
    }
    try {
      sendToUnity('FlutterLabBridge', 'ResetLab', '');
    } catch (_) {}
    _sent = false;
    _sendActivity(force: true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Lab reset to the first step.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _leaveLab({bool completed = false}) async {
    if (_leaving) return;
    _leaving = true;
    await _tts.stop();
    try {
      sendToUnity('FlutterLabBridge', 'ClearLabActivity', '');
    } catch (_) {}
    _sent = false;
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(completed);
    }
  }

  void _toggleTts() {
    setState(() {
      _ttsEnabled = !_ttsEnabled;
      _tts.enabled = _ttsEnabled;
    });
    if (!_ttsEnabled) {
      _tts.stop();
    }
  }

  void _openInfo() {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const LabOnboardingScreen(asGuide: true),
      ),
    );
  }

  /// Tip after student removes an apparatus in Unity.
  void _showRemovedTipDialog() {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Wrong move?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'If you removed the wrong apparatus, restart the lab and try again.',
              ),
              const SizedBox(height: 16),
              // Visual of the in-lab Restart control (top-right icon)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.restart_alt, color: Colors.white, size: 32),
                    SizedBox(width: 10),
                    Text(
                      'Restart',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Use the restart button at the top of the lab screen.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade700,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _resetLab();
              },
              child: const Text('Restart now'),
            ),
          ],
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _tts.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future.delayed(const Duration(milliseconds: 400), () {
        if (!mounted) return;
        try {
          sendToUnity('FlutterLabBridge', 'SetPracticeMode', 'true');
        } catch (_) {}
        _sendActivity(force: true);
      });
      Future.delayed(const Duration(seconds: 20), () {
        if (mounted && !_unityReady) _markReady();
      });
    });
  }

  @override
  void dispose() {
    _tts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _leaveLab(completed: false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            EmbedUnity(
              onMessageFromUnity: (message) {
                debugPrint('Unity → Flutter: $message');
                final msg = message.trim();
                final lower = msg.toLowerCase();

                // Instruction TTS from Unity (InstructionSpeech.SpeakStatic)
                if (msg == 'speak_stop' ||
                    msg.startsWith('speak|') ||
                    lower.startsWith('speak|')) {
                  debugPrint('UnityLabScreen: TTS message → $msg');
                  _tts.handleUnityMessage(msg);
                  return;
                }

                if (msg == 'PlacementStarted') {
                  setState(() => _showDistanceGuide = true);
                } else if (msg == 'PlacementEnded') {
                  setState(() => _showDistanceGuide = false);
                } else if (msg == 'ApparatusRemoved') {
                  _showRemovedTipDialog();
                }

                if (lower.contains('camera') &&
                    (lower.contains('permission') ||
                        lower.contains('request') ||
                        lower.contains('denied'))) {
                  if (mounted) {
                    setState(() {
                      _waitingCamera = true;
                      _unityReady = false;
                    });
                  }
                }

                if (lower == 'scene_loaded' ||
                    lower == 'unity_ready' ||
                    lower == 'ar_ready') {
                  sendToUnity('FlutterLabBridge', 'SetPracticeMode', 'true');
                  _sendActivity(force: true);
                  _markReady();
                }
                if (lower.contains('experiment complete') ||
                    lower.contains('experiment_complete')) {
                  _leaveLab(completed: true);
                }
              },
            ),

            if (_showDistanceGuide) const _DistanceGuideOverlay(),

            if (!_unityReady)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.92),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: Colors.white),
                        const SizedBox(height: 20),
                        Text(
                          _waitingCamera
                              ? 'Waiting for camera permission…'
                              : 'Loading lab…',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _waitingCamera
                              ? 'Allow camera access when prompted, then wait for AR to start.'
                              : 'Preparing AR. This may take a few seconds.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            Positioned(
              top: top + 8,
              left: 8,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  tooltip: 'Leave lab',
                  onPressed: () => _leaveLab(completed: false),
                ),
              ),
            ),

            if (_unityReady) ...[
              Positioned(
                top: top + 8,
                right: 8,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: const Icon(Icons.restart_alt, color: Colors.white),
                    tooltip: 'Reset lab',
                    onPressed: _resetLab,
                  ),
                ),
              ),
              Positioned(
                top: top + 8,
                right: 60,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: _openInfo,
                    icon: const Icon(Icons.info, color: Colors.white),
                  ),
                ),
              ),
              Positioned(
                top: top + 8,
                right: 112,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: _ttsEnabled ? 'Mute instructions' : 'Unmute instructions',
                    onPressed: _toggleTts,
                    icon: Icon(
                      _ttsEnabled ? Icons.volume_up : Icons.volume_off,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Distance / surface guide shown while placing an apparatus.
class _DistanceGuideOverlay extends StatelessWidget {
  const _DistanceGuideOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, -0.5),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 36, vertical: 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24.withValues(alpha: 0)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Lottie.asset(
                'assets/animations/surface_scanning.json',
                width: 200,
                height: 200,
                fit: BoxFit.contain,
                repeat: true,
              ),
              const SizedBox(height: 8),
              const Text(
                'Hold phone about 6-12 inches above the table',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Keep it steady until the indicator appears, then tap the screen to place',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 13,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
