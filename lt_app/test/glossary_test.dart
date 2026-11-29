import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/data/services.dart';

void main() {
  test('glossary fixes whole words, case-insensitively', () {
    const g = 'jira=Jira\nsprint plan=sprint plan\n=ignored\nbadline';
    expect(applyGlossary('we use JIRA daily, not jirasoft', g), 'we use Jira daily, not jirasoft');
  });

  test('empty glossary leaves text unchanged', () {
    expect(applyGlossary('hello world', ''), 'hello world');
  });

  test('collapseRepeats removes runaway repetition but keeps normal speech', () {
    expect(collapseRepeats('go go go go go now'), 'go now');
    expect(collapseRepeats('Mình sẽ bắt đầu bóng, bắt đầu bóng, bắt đầu bóng, bắt đầu bóng'), 'Mình sẽ bắt đầu bóng,');
    expect(collapseRepeats('very very good idea'), 'very very good idea');
    expect(collapseRepeats('we need to move on'), 'we need to move on');
  });
}
