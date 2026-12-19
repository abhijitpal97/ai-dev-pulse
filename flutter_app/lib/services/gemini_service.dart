import 'dart:convert';
import 'package:http/http.dart' as http;

class GeminiService {
  final String apiKey;
  GeminiService(this.apiKey);

  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent';

  static String cleanHeader(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'[*#`~_]{2,}'), '')
        .replaceAll(RegExp(r'^[\-\*\â€¢\d\.\)\s]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<String> _generate(String prompt, {bool jsonMode = false}) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('Please add your free Gemini API key in Settings first.');
    }
    final body = <String, dynamic>{
      'contents': [
        {
          'parts': [
            {'text': prompt}
          ]
        }
      ],
    };
    if (jsonMode) {
      body['generationConfig'] = {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      };
    }

    final res = await http.post(
      Uri.parse('$_endpoint?key=$apiKey'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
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
            .timeout(const Duration(seconds: 9));
        if (readerRes.statusCode == 200 && readerRes.body.length > 200) {
          articleBody = readerRes.body.substring(0, readerRes.body.length.clamp(0, 8000));
        }
      } catch (_) {}
    }

    final prompt = '''
Analyze this AI/tech initiative or article from a Senior Software & AI Architect perspective.
Title: $title
Content:
$articleBody

Provide a crisp breakdown using these exact sections (clean plain headers without markdown asterisks or hash symbols):
1. Core Problem & Context
2. Architecture & Technical Approach
3. Developer Takeaways (Actionable)
4. Trade-offs & Limitations
Keep it concise, practical, and free of fluff.
''';
    return _generate(prompt);
  }

  Future<List<Map<String, String>>> getCompanyAiInitiatives(String companyName) async {
    final query = Uri.encodeComponent('"$companyName" (AI OR LLM OR "machine learning" OR "engineering blog")');
    final rssUrl = 'https://news.google.com/rss/search?q=$query&hl=en-US&gl=US&ceid=US:en';

    final candidates = <Map<String, dynamic>>[];
    try {
      final res = await http.get(Uri.parse(rssUrl)).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final itemMatches = RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(res.body);
        for (final match in itemMatches.take(25)) {
          final block = match.group(1) ?? '';
          final titleMatch = RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(block);
          final linkMatch = RegExp(r'<link>(.*?)</link>', dotAll: true).firstMatch(block);
          final pubDateMatch = RegExp(r'<pubDate>(.*?)</pubDate>', dotAll: true).firstMatch(block);

          final rawTitle = cleanHeader(titleMatch?.group(1) ?? '');
          final link = (linkMatch?.group(1) ?? '').trim();
          final pubDateStr = (pubDateMatch?.group(1) ?? '').trim();
          final parsedDate = _parseRfc822Date(pubDateStr);

          if (rawTitle.isNotEmpty && link.startsWith('http')) {
            candidates.add({
              'title': rawTitle,
              'url': link,
              'published': parsedDate != null
                  ? '${parsedDate.year}-${parsedDate.month.toString().padLeft(2, '0')}-${parsedDate.day.toString().padLeft(2, '0')}'
                  : '',
              'ts': parsedDate?.millisecondsSinceEpoch ?? 0,
            });
          }
        }
      }
    } catch (_) {}

    candidates.sort((a, b) => (b['ts'] as int).compareTo(a['ts'] as int));

    if (candidates.isNotEmpty) {
      final topCandidates = candidates.take(15).map((c) => {
            'title': c['title'],
            'url': c['url'],
            'published': c['published'],
          }).toList();

      final prompt = '''
You are a Principal AI Architect analyzing recent AI engineering initiatives at $companyName.
Below are real recent articles/announcements sorted from newest to oldest.
Select the top 8 most technically relevant AI/ML engineering items (keep them in newest-to-oldest order).
IMPORTANT: Use the EXACT "url" provided in the input list so there are zero broken links. Keep titles clean plain text with NO markdown symbols or junk characters.

Return ONLY a JSON array of objects with exact keys:
- "title": clean crisp initiative title (plain text, no publisher suffix or junk symbols)
- "summary": 2-sentence engineering explanation of how $companyName applies AI here
- "tag": short 1-2 word technical tag (e.g. "GenAI", "RAG", "ML Infra", "RecSys")
- "published": exact "published" date string from input
- "url": exact "url" from input

Candidates:
${jsonEncode(topCandidates)}
''';
      final raw = await _generate(prompt, jsonMode: true);
      final list = jsonDecode(raw) as List<dynamic>;
      final results = list.map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return {
          'title': cleanHeader(m['title']?.toString() ?? ''),
          'summary': cleanHeader(m['summary']?.toString() ?? ''),
          'tag': cleanHeader(m['tag']?.toString() ?? 'AI'),
          'published': (m['published']?.toString() ?? '').trim(),
          'url': (m['url']?.toString() ?? '').trim(),
        };
      }).where((m) => m['title']!.isNotEmpty && m['url']!.startsWith('http')).toList();

      results.sort((a, b) => (b['published'] ?? '').compareTo(a['published'] ?? ''));
      if (results.isNotEmpty) return results;
    }

    final fallbackPrompt = '''
List 6 major production AI/ML engineering initiatives by $companyName, ordered from newest (2026/2025) to older.
Do NOT invent deep article URLs. Keep titles clean plain text without markdown or numbering prefixes.

Return ONLY a JSON array of objects with exact keys:
- "title": clean initiative name
- "summary": 2-sentence technical explanation of architecture & business impact
- "tag": 1-2 word tech tag
- "published": approximate year-month (e.g. "2026-01")
''';
    final raw = await _generate(fallbackPrompt, jsonMode: true);
    final list = jsonDecode(raw) as List<dynamic>;
    final fallbackResults = list.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final cleanTitle = cleanHeader(m['title']?.toString() ?? '');
      final searchUrl =
          'https://www.google.com/search?q=${Uri.encodeComponent("$companyName $cleanTitle AI engineering blog")}';
      return {
        'title': cleanTitle,
        'summary': cleanHeader(m['summary']?.toString() ?? ''),
        'tag': cleanHeader(m['tag']?.toString() ?? 'AI'),
        'published': (m['published']?.toString() ?? '').trim(),
        'url': searchUrl,
      };
    }).toList();

    fallbackResults.sort((a, b) => (b['published'] ?? '').compareTo(a['published'] ?? ''));
    return fallbackResults;
  }

  DateTime? _parseRfc822Date(String input) {
    if (input.isEmpty) return null;
    try {
      const months = {
        'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
        'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
      };
      final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})').firstMatch(input);
      if (m != null) {
        final day = int.parse(m.group(1)!);
        final month = months[m.group(2)!] ?? 1;
        final year = int.parse(m.group(3)!);
        return DateTime.utc(year, month, day);
      }
    } catch (_) {}
    return null;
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

IMPORTANT: Do NOT invent or guess deep URLs that might return 404. Provide a clean title without markdown symbols.
Return ONLY a JSON object with exact keys:
{
  "title": "Short punchy engineering title (plain text, no markdown)",
  "category": "$topicFilter",
  "summary": "2-sentence overview",
  "deep_breakdown": "Detailed technical explanation with concrete architecture or implementation tip"
}
''';
    final raw = await _generate(prompt, jsonMode: true);
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final cleanTitle = cleanHeader(map['title']?.toString() ?? 'AI Engineering Tip');
    return {
      'title': cleanTitle,
      'category': cleanHeader(map['category']?.toString() ?? topicFilter),
      'url': 'https://www.google.com/search?q=${Uri.encodeComponent("$cleanTitle AI engineering")}',
      'summary': cleanHeader(map['summary']?.toString() ?? ''),
      'deep_breakdown': (map['deep_breakdown']?.toString() ?? '').trim(),
    };
  }
}
