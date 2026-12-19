class SpeechCleaner {
  static String sanitizeForTts(String raw) {
    return raw
        .replaceAll(RegExp(r'https?:\/\/\S+'), ' reference link ')
        .replaceAll(RegExp(r'[*#`>_~]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
