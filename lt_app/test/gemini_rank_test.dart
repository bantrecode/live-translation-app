import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/ai/gemini.dart';

void main() {
  // names as returned by Google's model list for a real key on 2026-10-21
  const listed = [
    'gemini-2.5-flash', 'gemini-2.5-flash-preview-tts', 'gemini-flash-latest', 'gemini-flash-lite-latest',
    'gemini-2.5-flash-lite', 'gemini-2.5-flash-image', 'gemini-3-flash-preview', 'gemini-3.1-flash-lite-preview',
    'gemini-3.1-flash-lite', 'gemini-3.5-flash', 'gemini-3.5-flash-lite', 'gemini-omni-flash-preview',
    'gemini-3.6-flash', 'gemini-3.8-flash', 'gemini-3.8-flash-tts', 'gemini-3.8-flash-lite-tts', 'gemma-3-27b-it',
  ];

  test('ranking prefers the fast -latest alias and drops speech/image/non-Gemini models', () {
    final r = rankGeminiModels(listed);
    expect(r.first, 'gemini-flash-lite-latest');
    expect(r.where((n) => n.contains('tts') || n.contains('image') || n.contains('omni') || n.startsWith('gemma')), isEmpty);
    // newer lite versions come before older ones, flash comes after every lite
    expect(r.indexOf('gemini-3.5-flash-lite'), lessThan(r.indexOf('gemini-3.1-flash-lite')));
    expect(r.indexOf('gemini-3.1-flash-lite'), lessThan(r.indexOf('gemini-flash-latest')));
    // previews are the last resort within their tier
    expect(r.indexOf('gemini-3.1-flash-lite'), lessThan(r.indexOf('gemini-3.1-flash-lite-preview')));
  });

  test('empty or unusable lists give an empty ranking (callers then use the built-in fallback)', () {
    expect(rankGeminiModels(const []), isEmpty);
    expect(rankGeminiModels(const ['gemma-3-27b-it', 'gemini-2.5-flash-preview-tts']), isEmpty);
  });
}
