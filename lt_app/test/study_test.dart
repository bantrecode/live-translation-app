import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/study.dart';

void main() {
  test('flashcards are parsed from H:/Đ: pairs, tolerating bold and blank lines', () {
    final cards = parseFlashcards('''
H: VLAN là gì?
Đ: Mạng LAN ảo tách các thiết bị trên cùng switch.

**H:** Port nào mang nhiều VLAN?
**Đ:** Trunk port.

Q: What is PoE?
A: Power over Ethernet.
H: câu không có đáp án
''');
    expect(cards.length, 3);
    expect(cards[0].question, 'VLAN là gì?');
    expect(cards[1].answer, 'Trunk port.');
    expect(cards[2].question, 'What is PoE?');
  });

  test('Anki export is one tab-separated line per card', () {
    final tsv = toAnkiTsv([Flashcard('a\tb', 'c\nd'), Flashcard('x', 'y')]);
    expect(tsv, 'a b\tc d\nx\ty');
  });

  test('a short transcript is sent in one call with the kind prompt', () async {
    final calls = <String>[];
    final out = await studyWith((t, sys, max) async {
      calls.add(sys);
      return 'ok';
    }, 'short text', StudyKind.vocab);
    expect(out, 'ok');
    expect(calls.single, contains('TỪ VỰNG'));
  });

  test('a long transcript is cut into pieces then merged', () async {
    final text = List.generate(3000, (i) => 'line $i of the long lecture about networks').join('\n');
    var calls = 0;
    String? lastPrompt;
    final out = await studyWith((t, sys, max) async {
      calls++;
      lastPrompt = t;
      return 'part$calls';
    }, text, StudyKind.cards);
    expect(calls, greaterThan(2));
    expect(lastPrompt, contains('=== PHẦN 1 ==='));
    expect(out, 'part$calls');
  });

  test('local mode joins pieces without a merge call', () async {
    final text = List.generate(2000, (i) => 'line $i of the long lecture about networks').join('\n');
    var calls = 0;
    final out = await studyWith((t, sys, max) async => 'p${++calls}', text, StudyKind.lesson, single: 6000, part: 6000, merge: false);
    expect(out, startsWith('p1\n\np2'));
    expect(out.split('\n\n').length, calls);
  });

  test('every kind has its own file suffix and a prompt', () {
    expect(StudyKind.values.map((k) => k.fileSuffix).toSet().length, StudyKind.values.length);
    for (final k in StudyKind.values) {
      expect(k.prompt.length, greaterThan(200));
    }
  });
}
