import 'package:android_intent_plus/android_intent.dart';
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