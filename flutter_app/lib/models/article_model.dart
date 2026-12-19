class ArticleItem {
  final String title;
  final String url;
  final String source;
  final String shortSummary;
  final List<String> tags;
  final int? savedAtMillis;

  const ArticleItem({
    required this.title,
    required this.url,
    required this.source,
    required this.shortSummary,
    this.tags = const [],
    this.savedAtMillis,
  });

  factory ArticleItem.fromJson(Map<String, dynamic> json) {
    return ArticleItem(
      title: json['title']?.toString() ?? 'Untitled',
      url: json['url']?.toString() ?? '',
      source: json['source']?.toString() ?? 'Tech Source',
      shortSummary: json['short_summary']?.toString() ?? '',
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      savedAtMillis: json['savedAt'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'url': url,
        'source': source,
        'short_summary': shortSummary,
        'tags': tags,
        if (savedAtMillis != null) 'savedAt': savedAtMillis,
      };
}
