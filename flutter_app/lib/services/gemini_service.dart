import 'dart:convert';
import 'package:http/http.dart' as http;

class GeminiService {
  final String apiKey;
  GeminiService(this.apiKey);

  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent';

  Future<String> _generate(String prompt, {bool jsonMode = false}) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('Please add your free Gemini API key in Settings first.');
    }
    final generationConfig = <String, dynamic>{
      'temperature': 0.25,
    };
    if (jsonMode) {
      generationConfig['responseMimeType'] = 'application/json';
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
        ],
        'generationConfig': generationConfig,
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
    if (url.startsWith('http://') || url.startsWith('https://')) {
      try {
        final readerRes = await http
            .get(Uri.parse('https://r.jina.ai/$url'))
            .timeout(const Duration(seconds: 8));
        if (readerRes.statusCode == 200 && readerRes.body.length > 200) {
          articleBody = readerRes.body.substring(0, readerRes.body.length.clamp(0, 8000));
        }
      } catch (_) {}
    }

    final prompt = '''
Analyze this AI/tech topic from a Senior Software & AI Architect perspective.
Title: $title
Context/Content:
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

  Future<List<Map<String, String>>> getCompanyAiInitiatives(String companyName) async {
    final prompt = '''
List 6 to 8 distinct, real-world AI / Machine Learning initiatives, products, models, or engineering systems built by $companyName.
Focus on concrete software engineering and AI architecture initiatives rather than generic PR.
Include a real official engineering blog URL, documentation URL, or research URL for each initiative (or a valid Google search URL https://www.google.com/search?q=... if an exact blog link is uncertain).

Return ONLY a valid JSON array of objects with exact keys:
[
  {
    "title": "Short initiative or system name",
    "summary": "1-2 sentence technical overview of what it solves",
    "tag": "e.g. GenAI, RecSys, Infra, Search, Agents",
    "url": "https://..."
  }
]
''';
    final raw = await _generate(prompt, jsonMode: true);
    final cleaned = raw.replaceAll('```json', '').replaceAll('```', '').trim();
    final list = jsonDecode(cleaned) as List<dynamic>;
    return list.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final title = m['title']?.toString() ?? 'AI Initiative';
      final rawUrl = m['url']?.toString().trim() ?? '';
      final validUrl = rawUrl.startsWith('http')
          ? rawUrl
          : 'https://www.google.com/search?q=${Uri.encodeComponent("$companyName $title AI engineering")}';
      return {
        'title': title,
        'summary': m['summary']?.toString() ?? '',
        'tag': m['tag']?.toString() ?? 'AI',
        'url': validUrl,
      };
    }).toList();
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

Include a real reference URL (official docs, GitHub repo, arXiv paper, or engineering blog) for further reading.

Return ONLY a valid JSON object with these exact keys:
{
  "title": "Short punchy engineering title",
  "category": "$topicFilter",
  "summary": "2-sentence overview",
  "deep_breakdown": "Detailed technical explanation with concrete architecture or implementation tip",
  "url": "https://..."
}
''';
    final raw = await _generate(prompt, jsonMode: true);
    final cleaned = raw.replaceAll('```json', '').replaceAll('```', '').trim();
    final map = jsonDecode(cleaned) as Map<String, dynamic>;
    final title = map['title']?.toString() ?? 'AI Engineering Tip';
    final rawUrl = map['url']?.toString().trim() ?? '';
    final validUrl = rawUrl.startsWith('http')
        ? rawUrl
        : 'https://www.google.com/search?q=${Uri.encodeComponent("$title AI engineering")}';
    return {
      'title': title,
      'category': map['category']?.toString() ?? topicFilter,
      'summary': map['summary']?.toString() ?? '',
      'deep_breakdown': map['deep_breakdown']?.toString() ?? '',
      'url': validUrl,
    };
  }
}