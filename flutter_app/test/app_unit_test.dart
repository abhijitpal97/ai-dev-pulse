import 'package:flutter_test/flutter_test.dart';
import 'package:ai_dev_pulse/models/article_model.dart';
import 'package:ai_dev_pulse/services/speech_cleaner.dart';

void main() {
  test('ArticleItem parses JSON and serializes cleanly', () {
    final item = ArticleItem.fromJson({
      'title': 'FlashAttention-3',
      'url': 'https://example.com',
      'source': 'PyTorch',
      'short_summary': 'Warp specialization on Hopper.',
      'tags': ['CUDA'],
    });
    expect(item.title, 'FlashAttention-3');
    expect(item.toJson()['url'], 'https://example.com');
  });

  test('SpeechCleaner strips markdown and URLs for lock-screen TTS', () {
    const raw = '## **Deep Dive**: See https://github.com for code.';
    expect(SpeechCleaner.sanitizeForTts(raw), 'Deep Dive: See reference link for code.');
  });
}
