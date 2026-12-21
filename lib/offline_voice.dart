import 'package:flutter_tts/flutter_tts.dart';

/// Selects an installed English voice that can speak without a network.
Future<bool> selectOfflineEnglishVoice(FlutterTts tts) async {
  final voices = await tts.getVoices;
  if (voices is! List) return false;
  for (final voice in voices.whereType<Map>()) {
    final locale = voice['locale'];
    final name = voice['name'];
    if (locale is String &&
        locale.toLowerCase().startsWith('en') &&
        name is String &&
        voice['network_required'].toString() == '0' &&
        !voice['features'].toString().contains('notInstalled')) {
      if (await tts.setVoice({'name': name, 'locale': locale}) == 1) {
        return true;
      }
    }
  }
  return false;
}
