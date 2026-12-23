import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

class StudentSpeech {
  final _tts = FlutterTts();
  bool _disposed = false;
  static const _recognitionChannel = MethodChannel('vibrograph/student');

  late final Future<bool> ready = _configure();

  Future<bool> _configure() async {
    try {
      final voices = await _tts.getVoices;
      if (voices is! List) return false;
      for (final voice in voices.whereType<Map>()) {
        final locale = voice['locale'];
        final name = voice['name'];
        if (locale is String &&
            locale.toLowerCase().startsWith('en') &&
            name is String &&
            voice['network_required'].toString() == '0' &&
            !voice['features'].toString().contains('notInstalled')) {
          if (await _tts.setVoice({'name': name, 'locale': locale}) == 1) {
            await _tts.setSpeechRate(0.45);
            return true;
          }
        }
      }
    } on PlatformException {
      // Screen reader semantics still provide access to the interface.
    }
    return false;
  }

  Future<void> speak(String text) async {
    if (!await ready || _disposed) return;
    try {
      await _tts.speak(text);
    } on PlatformException {
      // Speech can become unavailable while the app is running.
    }
  }

  Future<void> setRate(double rate) async {
    if (!await ready || _disposed) return;
    try {
      await _tts.setSpeechRate(rate);
    } on PlatformException {
      // The system voice may become unavailable.
    }
  }

  Future<String?> recognize() =>
      _recognitionChannel.invokeMethod<String>('listen');

  Future<void> stop() async {
    try {
      await _tts.stop();
    } on PlatformException {
      // The voice engine may already have been released.
    }
  }

  Future<void> dispose() {
    _disposed = true;
    return stop();
  }
}
