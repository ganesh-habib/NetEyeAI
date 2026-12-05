import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VoiceNavigationService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  String? _lastSpokenInstruction;
  int _lastStage = -1; // 2=early, 1=approaching, 0=immediate

  bool _isVoiceEnabled = true;

  bool get isVoiceEnabled => _isVoiceEnabled;

  Future<void> initialize() async {
    if (_initialized) return;

    final prefs = await SharedPreferences.getInstance();
    _isVoiceEnabled = prefs.getBool('voice_guidance_enabled') ?? true;

    await _tts.setLanguage('en-IN');
    await _tts.setSpeechRate(0.48);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    await _tts.awaitSpeakCompletion(false);
    _initialized = true;
  }

  Future<void> toggleVoice(bool enabled) async {
    _isVoiceEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('voice_guidance_enabled', enabled);
    if (!enabled) {
      await stop();
    }
  }

  Future<void> speakManeuver(String instruction, double distanceMeters) async {
    if (!_initialized || !_isVoiceEnabled) return;
    final text = instruction.trim();
    if (text.isEmpty) return;

    int currentStage;
    if (distanceMeters > 500) {
      currentStage = 2; // Early
    } else if (distanceMeters > 100) {
      currentStage = 1; // Approaching
    } else {
      currentStage = 0; // Immediate
    }

    // Only speak if instruction changed OR we crossed into a new proximity stage
    if (_lastSpokenInstruction == text && _lastStage == currentStage) {
      return;
    }

    _lastSpokenInstruction = text;
    _lastStage = currentStage;

    String speakText = text;
    if (currentStage == 2) {
      speakText = "In ${(distanceMeters / 100).round() * 100} meters, $text";
    } else if (currentStage == 1) {
      speakText = "Approaching $text";
    }

    await _tts.stop();
    await _tts.speak(speakText);
  }

  Future<void> speakInstruction(String instruction) async {
    if (!_initialized || !_isVoiceEnabled) return;
    if (instruction.trim().isEmpty) return;
    await _tts.stop();
    await _tts.speak(instruction.trim());
  }

  Future<void> stop() async {
    await _tts.stop();
  }

  Future<void> reset() async {
    _lastSpokenInstruction = null;
    _lastStage = -1;
    await _tts.stop();
  }
}
