String formatDuration(num seconds) {
  final s = seconds.toInt().clamp(0, 1 << 30);
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

const _languageNames = {
  'ja': 'Japanese',
  'jp': 'Japanese',
  'jpn': 'Japanese',
  'en': 'English',
  'eng': 'English',
  'it': 'Italian',
  'ita': 'Italian',
  'es': 'Spanish',
  'spa': 'Spanish',
  'fr': 'French',
  'fre': 'French',
  'fra': 'French',
  'de': 'German',
  'ger': 'German',
  'deu': 'German',
  'pt': 'Portuguese',
  'por': 'Portuguese',
  'ru': 'Russian',
  'rus': 'Russian',
  'ko': 'Korean',
  'kor': 'Korean',
  'zh': 'Chinese',
  'chi': 'Chinese',
  'zho': 'Chinese',
  'cmn': 'Chinese',
  'hi': 'Hindi',
  'hin': 'Hindi',
  'ar': 'Arabic',
  'ara': 'Arabic',
  'id': 'Indonesian',
  'ind': 'Indonesian',
  'th': 'Thai',
  'tha': 'Thai',
  'vi': 'Vietnamese',
  'vie': 'Vietnamese',
  'tr': 'Turkish',
  'tur': 'Turkish',
  'pl': 'Polish',
  'pol': 'Polish',
  'nl': 'Dutch',
  'dut': 'Dutch',
  'nld': 'Dutch',
  'sv': 'Swedish',
  'swe': 'Swedish',
  'uk': 'Ukrainian',
  'ukr': 'Ukrainian',
  'tl': 'Filipino',
  'fil': 'Filipino',
};

String languageName(String code) {
  final raw = code.trim();
  if (raw.isEmpty) return 'Unknown';
  final key = raw.toLowerCase().split(RegExp(r'[-_ ]')).first;
  return _languageNames[key] ?? raw;
}
