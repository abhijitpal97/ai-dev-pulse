import 'dart:convert';
import 'package:http/http.dart' as http;

class GeminiService {
  final String apiKey;
  GeminiService(this.apiKey);

  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent';

  Future<String> _generate(String prompt) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('Please add your free Gemini API key in Settings first.');
    }
    final res = await http.post(
      Uri.parse('$_endpoint?key=$apiKey'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ]
      }),
    );

    if (res.statusCode != 200) {
      throw Exception('Gemini API Error (${res.statusCode}): ${res.body}');
    }
    final data = jsonDecode(res.body);
    return data['candidates'][0]['content']['parts'][0]['text'] ?? '';
  }

  Future<String> getDeepBreakdown(String title, String url, String fallbackSnippet) async {
    String articleBody = fallbackSnippet;
    try {
      final readerRes = await http
          .get(Uri.parse('https://r.jina.ai/$url'))
          .timeout(const Duration(seconds: 8));
      if (readerRes.statusCode == 200 && readerRes.body.length > 200) {
        articleBody = readerRes.body.substring(0, readerRes.body.length.clamp(0, 8000));
      }
    } catch (_) {}

    final prompt = '''
Analyze this AI/tech article from a Senior Software & AI Architect perspective.
Title: $title
Content:
$articleBody

Provide a crisp breakdown using these exact sections:
1. Core Problem & Context
2. Architecture & Technical Approach
3. Developer Takeaways (Actionable)
4. Trade-offs & Limitations
Keep it concise, practical, and free of fluff.
''';
    return _generate(prompt);
  }

  Future<String> getCompanyAiInsights(String companyName) async {
    final prompt = '''
Explain how $companyName uses AI and Machine Learning in production from a software engineering perspective.
Cover:
1. Key AI Use Cases in Production
2. Known System Architecture, Models & Infra Stack
3. Engineering Challenges Solved (Scale, Latency, Accuracy)
4. Lessons for AI Builders
Focus on real engineering practices rather than generic marketing.
''';
    return _generate(prompt);
  }

  Future<Map<String, String>> getSurpriseInsight({
    required String topicFilter,
    required List<String> seenTitles,
  }) async {
    final excludeBlock = seenTitles.isEmpty
        ? ''
        : 'Do NOT repeat any of these previously shown topics:\n- ${seenTitles.take(25).join('\n- ')}';

    final prompt = '''
Generate one practical, non-obvious AI engineering insight for a software developer.
Category focus: $topicFilter.
$excludeBlock

Return ONLY valid JSON with keys:
{
  "title": "Short punchy engineering title",
  "category": "$topicFilter",
  "summary": "2-sentence overview",
  "deep_breakdown": "Detailed technical explanation with concrete architecture or implementation tip"
}
''';
    final raw = await _generate(prompt);
    final cleaned = raw.replaceAll('```json', '').replaceAll('```', '').trim();
    final map = jsonDecode(cleaned) as Map<String, dynamic>;
    return {
      'title': map['title']?.toString() ?? 'AI Engineering Tip',
      'category': map['category']?.toString() ?? topicFilter,
      'summary': map['summary']?.toString() ?? '',
      'deep_breakdown': map['deep_breakdown']?.toString() ?? '',
    };
  }
}