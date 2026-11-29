import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/speaker/speaker_tracker.dart';

List<double> voice(int who, [double noise = 0]) {
  // 3 well separated "voices" in an 8-dim space with a little jitter
  final v = List<double>.filled(8, 0.05);
  v[who * 2] = 1;
  v[who * 2 + 1] = 0.5;
  v[7] += noise;
  return v;
}

void main() {
  test('same voice keeps one number, new voices get new numbers', () {
    final t = SpeakerTracker();
    expect(t.assign(voice(0), 3), 1);
    expect(t.assign(voice(1), 3), 2);
    expect(t.assign(voice(0, 0.05), 2), 1);
    expect(t.assign(voice(2), 4), 3);
    expect(t.assign(voice(1, 0.05), 2), 2);
    expect(t.count, 3);
  });

  test('a very short sentence never creates a new speaker', () {
    final t = SpeakerTracker();
    t.assign(voice(0), 3);
    expect(t.assign(voice(1), 0.4), 1); // "okay": keeps the previous speaker
    expect(t.count, 1);
  });

  test('speaker count is capped', () {
    final t = SpeakerTracker(maxSpeakers: 2);
    t.assign(voice(0), 3);
    t.assign(voice(1), 3);
    expect(t.assign(voice(2), 3), anyOf(1, 2));
    expect(t.count, 2);
  });
}
