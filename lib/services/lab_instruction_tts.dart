import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Speaks lab step instructions sent from Unity (`speak|...` / `speak_stop`).
class LabInstructionTts {
  LabInstructionTts();

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool enabled = true;

  Future<void> init() async {
    if (_ready) return;
    try {
      if (!kIsWeb && Platform.isIOS) {
        await _tts.setSharedInstance(true);
      }

      // Prefer US English; fall back if engine lacks the voice.
      var langOk = await _tts.isLanguageAvailable('en-US');
      if (langOk == true) {
        await _tts.setLanguage('en-US');
      } else {
        langOk = await _tts.isLanguageAvailable('en-GB');
        if (langOk == true) {
          await _tts.setLanguage('en-GB');
        } else {
          await _tts.setLanguage('en');
        }
      }

      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);

      // Route to media stream so device media volume controls speech.
      if (!kIsWeb && Platform.isAndroid) {
        try {
          await _tts.setQueueMode(0);
        } catch (_) {}
      }

      _tts.setStartHandler(() => debugPrint('LabInstructionTts: start'));
      _tts.setCompletionHandler(() => debugPrint('LabInstructionTts: done'));
      _tts.setErrorHandler((msg) => debugPrint('LabInstructionTts error: $msg'));

      _ready = true;
      debugPrint('LabInstructionTts: init ok');
    } catch (e, st) {
      debugPrint('LabInstructionTts.init failed: $e\n$st');
    }
  }

  Future<void> handleUnityMessage(String message) async {
    final msg = message.trim();
    debugPrint('LabInstructionTts message: $msg');
    if (msg == 'speak_stop') {
      await stop();
      return;
    }
    if (msg.startsWith('speak|')) {
      final text = msg.substring('speak|'.length).trim();
      await speak(text);
    }
  }

  Future<void> speak(String text) async {
    if (!enabled) {
      debugPrint('LabInstructionTts: muted, skip "$text"');
      return;
    }
    if (text.isEmpty) return;
    await init();
    try {
      await _tts.stop();
      // Small gap helps some Android engines after stop()
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final result = await _tts.speak(text);
      debugPrint('LabInstructionTts.speak("$text") → $result');
    } catch (e) {
      debugPrint('LabInstructionTts.speak failed: $e');
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
  }
}
