/// Model used for Vietnamese speech (microphone). English models are chosen in settings.
const vietnameseModel = 'small';

/// One audio source and how it is processed.
class Source {
  const Source(this.id, this.label, this.whisperLang, this.from, this.to);
  final String id, label, whisperLang, from, to;
}

/// System audio = the other side (English -> Vietnamese); microphone = me (Vietnamese -> English).
const sources = {
  'sys': Source('sys', 'Đối tác', 'en', 'en', 'vi'),
  'mic': Source('mic', 'Tôi', 'vi', 'vi', 'en'),
};

const sampleRate = 16000;
const endSilenceSec = 0.8;
const maxSegmentSec = 10;
const minSpeechSec = 0.4;

String stamp(double seconds) {
  final s = seconds.toInt();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
