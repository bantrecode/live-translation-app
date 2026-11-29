/// Model used for Vietnamese speech (microphone). English models are chosen in settings.
const vietnameseModel = 'small';

/// What the user is doing.
///  - study: only the computer's audio (lectures, videos, calls on speakers) -> Vietnamese subtitles;
///  - meeting: the computer's audio plus my microphone (online call, headphones on);
///  - faceToFace: only the microphone, both people in the same room; the language of each sentence is
///    detected (English -> Vietnamese, Vietnamese -> English).
enum Mode { study, meeting, faceToFace }

/// One audio source and how it is processed.
class Source {
  const Source(this.id, this.label, this.whisperLang, this.from, this.to);
  final String id, label, whisperLang, from, to;
}

/// System audio = the other side (English -> Vietnamese); microphone = me (Vietnamese -> English).
const sources = {
  'sys': Source('sys', 'Đối tác', 'en', 'en', 'vi'),
  'mic': Source('mic', 'Tôi', 'vi', 'vi', 'en'),
  'chat': Source('chat', 'Ô chat (OCR)', 'en', 'en', 'vi'),
};

const sampleRate = 16000;
const endSilenceSec = 0.8;
const maxSegmentSec = 10;
const minSpeechSec = 0.4;

String stamp(double seconds) {
  final s = seconds.toInt();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
