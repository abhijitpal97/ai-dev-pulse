import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class BookmarkService {
  static const boxName = 'saved_articles';

  String keyFor(Map<String, dynamic> item) {
    final url = item['url']?.toString() ?? '';
    return url.isNotEmpty ? url : (item['title']?.toString() ?? '');
  }

  bool isSaved(String key) {
    return Hive.box(boxName).containsKey(key);
  }

  Future<void> saveItem(Map<String, dynamic> item) async {
    final box = Hive.box(boxName);
    final record = {
      ...item,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
    };
    await box.put(keyFor(item), record);
  }

  Future<void> removeItem(String key) async {
    final box = Hive.box(boxName);
    await box.delete(key);
  }

  Future<bool> toggleSave(Map<String, dynamic> item) async {
    final k = keyFor(item);
    if (isSaved(k)) {
      await removeItem(k);
      return false;
    } else {
      await saveItem(item);
      return true;
    }
  }

  Future<void> purgeExpired(int expiryDays) async {
    if (expiryDays <= 0) return;
    final box = Hive.box(boxName);
    final cutoff = DateTime.now().subtract(Duration(days: expiryDays)).millisecondsSinceEpoch;
    final keysToDelete = <dynamic>[];

    for (final key in box.keys) {
      final raw = box.get(key);
      if (raw is Map) {
        final savedAt = raw['savedAt'] as int? ?? 0;
        if (savedAt < cutoff) {
          keysToDelete.add(key);
        }
      }
    }
    await box.deleteAll(keysToDelete);
  }
}

class MessengerShareService {
  static const Map<String, String> knownMessengers = {
    'WhatsApp': 'com.whatsapp',
    'WhatsApp Business': 'com.whatsapp.w4b',
    'Telegram': 'org.telegram.messenger',
    'Signal': 'org.thoughtcrime.securesms',
    'Slack': 'com.Slack',
    'Discord': 'com.discord',
  };

  static Future<void> sendToWhatsAppSelf({
    required String phoneWithCountryCode,
    required String title,
    required String summary,
    required String url,
  }) async {
    final cleanPhone = phoneWithCountryCode.replaceAll(RegExp(r'[^0-9]'), '');
    final text = Uri.encodeComponent('*$title*\n\n$summary\n\n$url');
    final waUri = cleanPhone.isEmpty
        ? Uri.parse('https://wa.me/?text=$text')
        : Uri.parse('https://wa.me/$cleanPhone?text=$text');
    await launchUrl(waUri, mode: LaunchMode.externalApplication);
  }

  static Future<void> shareToSpecificMessenger({
    required String packageName,
    required String text,
  }) async {
    final intent = AndroidIntent(
      action: 'android.intent.action.SEND',
      type: 'text/plain',
      package: packageName,
      arguments: {'android.intent.extra.TEXT': text},
    );
    await intent.launch();
  }
}

class ExternalAiChatService {
  static const Map<String, String> installedAiApps = {
    'Gemini App (Installed)': 'com.google.android.apps.bard',
    'ChatGPT App (Installed)': 'com.openai.chatgpt',
    'Perplexity App (Installed)': 'ai.perplexity.app.android',
    'Claude App (Installed)': 'com.anthropic.claude',
    'Copilot App (Installed)': 'com.microsoft.copilot',
  };

  /// Compact, high-signal prompt (Title + URL + Short Summary) independent of app API key
  static String buildDiscussionPrompt({
    required String title,
    required String url,
    required String summary,
  }) {
    final cleanSummary = summary.length > 380 ? '${summary.substring(0, 380)}...' : summary;
    return 'I am reading this AI/tech document and want to discuss its architecture and engineering details with you:\n\n'
        'Title: $title\n'
        'Link: $url\n'
        'Summary: $cleanSummary\n\n'
        'Please analyze this topic and be ready for my follow-up questions.';
  }

  static Future<void> openInstalledAiApp({
    required BuildContext context,
    required String packageName,
    required String prompt,
  }) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.SEND',
        type: 'text/plain',
        package: packageName,
        arguments: {'android.intent.extra.TEXT': prompt},
      );
      await intent.launch();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('App not installed. Prompt copiedâ€”try Web UI option instead!')),
        );
      }
    }
  }

  static Future<void> openChatGptWeb(String prompt) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    final encoded = Uri.encodeComponent(prompt);
    final uri = Uri.parse('https://chatgpt.com/?q=$encoded');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> openGeminiWeb(BuildContext context, String prompt) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Prompt copied! Paste in Gemini Web to start discussing.')),
      );
    }
    final uri = Uri.parse('https://gemini.google.com/app');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static void showDiscussSheet({
    required BuildContext context,
    required String title,
    required String url,
    required String summary,
  }) {
    final prompt = buildDiscussionPrompt(title: title, url: url, summary: summary);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(
                  'Discuss with External AI (Uses 0 App API Credits)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Opens your personal AI app or browser session with Title, Link & Summary pre-loaded.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('Web UI (Browser)', style: TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.w600)),
              ),
              ListTile(
                leading: const Icon(Icons.public, color: Colors.tealAccent),
                title: const Text('ChatGPT Web (Auto-fills prompt)'),
                subtitle: const Text('chatgpt.com'),
                onTap: () {
                  Navigator.pop(ctx);
                  openChatGptWeb(prompt);
                },
              ),
              ListTile(
                leading: const Icon(Icons.auto_awesome, color: Colors.tealAccent),
                title: const Text('Gemini Web (Copies prompt & opens)'),
                subtitle: const Text('gemini.google.com'),
                onTap: () {
                  Navigator.pop(ctx);
                  openGeminiWeb(context, prompt);
                },
              ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('Installed Android AI Apps', style: TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.w600)),
              ),
              ...installedAiApps.entries.map(
                (entry) => ListTile(
                  leading: const Icon(Icons.smart_toy_outlined),
                  title: Text(entry.key),
                  onTap: () {
                    Navigator.pop(ctx);
                    openInstalledAiApp(
                      context: context,
                      packageName: entry.value,
                      prompt: prompt,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}