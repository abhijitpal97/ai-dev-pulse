import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import 'models/article_model.dart';
import 'services/audio_queue_service.dart';
import 'services/bookmark_and_share_service.dart';
import 'services/gemini_service.dart';

late TtsQueueHandler audioHandler;
final FlutterLocalNotificationsPlugin notificationsPlugin = FlutterLocalNotificationsPlugin();

const String defaultFeedUrl = 'https://abhijitpal97.github.io/ai-dev-pulse/feed.json';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Standard full-screen immersive edge-to-edge mode (hides bottom nav bar until swiped, with safe-area padding)
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));

  await Hive.initFlutter();
  await Hive.openBox(BookmarkService.boxName);
  await Hive.openBox('app_prefs');
  await Hive.openBox('read_history');
  await Hive.openBox('deep_cache');

  tz.initializeTimeZones();
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await notificationsPlugin.initialize(const InitializationSettings(android: androidInit));

  final prefs = Hive.box('app_prefs');
  final expiryDays = prefs.get('expiryDays', defaultValue: 7) as int;
  await BookmarkService().purgeExpired(expiryDays);

  audioHandler = await AudioService.init(
    builder: () => TtsQueueHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.abhijitpal.aidevpulse.audio',
      androidNotificationChannelName: 'AI Dev Pulse Audio Briefing',
      androidNotificationOngoing: true,
    ),
  );

  runApp(const AiDevPulseApp());
}

Future<void> openExternalOrInAppUrl(String rawUrl, {String fallbackQuery = ''}) async {
  final target = rawUrl.startsWith('http://') || rawUrl.startsWith('https://')
      ? rawUrl
      : 'https://www.google.com/search?q=${Uri.encodeComponent(fallbackQuery)}';
  final uri = Uri.tryParse(target);
  if (uri != null) {
    final launched = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!launched) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

class AiDevPulseApp extends StatelessWidget {
  const AiDevPulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Dev Pulse',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.tealAccent,
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _navIndex = 0;
  Map<String, List<ArticleItem>> _categories = {
    'models_releases': [],
    'dev_hacks': [],
    'engineering_blogs': [],
    'market_infra': [],
  };
  List<String> _companies = [
    'OpenAI', 'Anthropic', 'Google DeepMind', 'Meta AI',
    'Netflix', 'Uber', 'Stripe', 'Cloudflare', 'Databricks', 'Razorpay', 'Swiggy'
  ];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFeed();
  }

  Future<void> _loadFeed() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await http.get(Uri.parse(defaultFeedUrl)).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final rawCats = decoded['categories'] as Map<String, dynamic>? ?? {};
        final parsed = <String, List<ArticleItem>>{};
        for (final key in ['models_releases', 'dev_hacks', 'engineering_blogs', 'market_infra']) {
          final list = rawCats[key] as List<dynamic>? ?? [];
          parsed[key] = list.map((e) => ArticleItem.fromJson(Map<String, dynamic>.from(e))).toList();
        }
        final comps = (decoded['companies'] as List<dynamic>?)?.map((e) => e.toString()).toList();
        setState(() {
          _categories = parsed;
          if (comps != null && comps.isNotEmpty) _companies = comps;
          _loading = false;
        });
      } else {
        throw Exception('HTTP ${res.statusCode}');
      }
    } catch (e) {
      setState(() {
        _error = 'Could not fetch live feed: $e';
        _loading = false;
      });
    }
  }

  void _openSurpriseMe() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const SurpriseMeSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      FeedTabsScreen(
        categories: _categories,
        loading: _loading,
        error: _error,
        onRefresh: _loadFeed,
      ),
      CompaniesScreen(companies: _companies),
      const SavedScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: pages[_navIndex],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openSurpriseMe,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Surprise Me'),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: NavigationBar(
          selectedIndex: _navIndex,
          onDestinationSelected: (i) => setState(() => _navIndex = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.bolt), label: 'Daily Feed'),
            NavigationDestination(icon: Icon(Icons.business), label: 'Companies'),
            NavigationDestination(icon: Icon(Icons.bookmark), label: 'Saved'),
            NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
          ],
        ),
      ),
    );
  }
}

class FeedTabsScreen extends StatefulWidget {
  final Map<String, List<ArticleItem>> categories;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;

  const FeedTabsScreen({
    super.key,
    required this.categories,
    required this.loading,
    required this.error,
    required this.onRefresh,
  });

  @override
  State<FeedTabsScreen> createState() => _FeedTabsScreenState();
}

class _FeedTabsScreenState extends State<FeedTabsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  double _speed = 1.0;

  static const _tabMeta = [
    ('models_releases', 'Models'),
    ('dev_hacks', 'Dev Hacks'),
    ('engineering_blogs', 'Eng Blogs'),
    ('market_infra', 'Market'),
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabMeta.length, vsync: this);
  }

  void _playAllCurrentTab() {
    final key = _tabMeta[_tabController.index].$1;
    final items = widget.categories[key] ?? [];
    if (items.isEmpty) return;
    final queue = items
        .map((a) => AudioArticleItem(id: a.url, title: a.title, spokenText: a.shortSummary))
        .toList();
    audioHandler.playQueue(queue);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Playing ${queue.length} summaries on lock-screen audio...')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Dev Pulse'),
        actions: [
          PopupMenuButton<double>(
            tooltip: 'Audio Speed',
            initialValue: _speed,
            onSelected: (val) {
              setState(() => _speed = val);
              audioHandler.setPlaybackSpeed(val);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1.0, child: Text('1.0x Speed')),
              PopupMenuItem(value: 1.25, child: Text('1.25x Speed')),
              PopupMenuItem(value: 1.5, child: Text('1.5x Speed')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Chip(label: Text('${_speed}x')),
            ),
          ),
          IconButton(
            tooltip: 'Play All in Tab',
            icon: const Icon(Icons.playlist_play),
            onPressed: _playAllCurrentTab,
          ),
          IconButton(
            tooltip: 'Stop Audio',
            icon: const Icon(Icons.stop_circle_outlined),
            onPressed: () => audioHandler.stop(),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: _tabMeta.map((t) => Tab(text: t.$2)).toList(),
        ),
      ),
      body: widget.loading
          ? const Center(child: CircularProgressIndicator())
          : widget.error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(onPressed: widget.onRefresh, child: const Text('Retry')),
                    ],
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: _tabMeta.map((t) {
                    final list = widget.categories[t.$1] ?? [];
                    if (list.isEmpty) {
                      return RefreshIndicator(
                        onRefresh: widget.onRefresh,
                        child: ListView(
                          children: const [
                            SizedBox(height: 120),
                            Center(child: Text('No items yet. Run Daily AI Dev Digest in GitHub Actions.')),
                          ],
                        ),
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: widget.onRefresh,
                      child: ListView.builder(
                        padding: const EdgeInsets.only(bottom: 100, top: 8),
                        itemCount: list.length,
                        itemBuilder: (ctx, idx) => ArticleCard(item: list[idx]),
                      ),
                    );
                  }).toList(),
                ),
    );
  }
}

Future<void> showSummarizeChoiceDialog({
  required BuildContext context,
  required String title,
  required String url,
  required String snippet,
  String? precomputedBreakdown,
}) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('AI Summary Mode'),
      content: Text(
        'How would you like the deep engineering breakdown for:\n"$title"?',
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pop(ctx, 'read'),
          icon: const Icon(Icons.menu_book),
          label: const Text('Summarize as Read'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(ctx, 'voice'),
          icon: const Icon(Icons.record_voice_over),
          label: const Text('Summarize as Voice'),
        ),
      ],
    ),
  );

  if (choice == null || !context.mounted) return;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => DeepBreakdownSheet(
      title: title,
      url: url,
      snippet: snippet,
      autoPlayVoice: choice == 'voice',
      precomputedBreakdown: precomputedBreakdown,
    ),
  );
}

class ArticleCard extends StatefulWidget {
  final ArticleItem item;
  const ArticleCard({super.key, required this.item});

  @override
  State<ArticleCard> createState() => _ArticleCardState();
}

class _ArticleCardState extends State<ArticleCard> {
  final _readBox = Hive.box('read_history');
  final _bookmarkService = BookmarkService();

  bool get _isRead => _readBox.get(widget.item.url, defaultValue: false) as bool;

  Future<void> _openUrl() async {
    await _readBox.put(widget.item.url, true);
    setState(() {});
    await openExternalOrInAppUrl(widget.item.url, fallbackQuery: widget.item.title);
  }

  Future<void> _handleLongPress() async {
    await _readBox.put(widget.item.url, true);
    setState(() {});
    if (!mounted) return;
    await showSummarizeChoiceDialog(
      context: context,
      title: widget.item.title,
      url: widget.item.url,
      snippet: widget.item.shortSummary,
    );
  }

  void _shareMessengerOnly() {
    final shareText = '${widget.item.title}\n\n${widget.item.shortSummary}\n\n${widget.item.url}';
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: Wrap(
          children: [
            const ListTile(title: Text('Share via Messenger', style: TextStyle(fontWeight: FontWeight.bold))),
            ...MessengerShareService.knownMessengers.entries.map(
              (entry) => ListTile(
                leading: const Icon(Icons.send),
                title: Text(entry.key),
                onTap: () {
                  Navigator.pop(context);
                  MessengerShareService.shareToSpecificMessenger(
                    packageName: entry.value,
                    text: shareText,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedBox = Hive.box(BookmarkService.boxName);

    return ValueListenableBuilder(
      valueListenable: savedBox.listenable(),
      builder: (context, Box box, _) {
        final itemKey = _bookmarkService.keyFor(widget.item.toJson());
        final isSaved = box.containsKey(itemKey);

        return Opacity(
          opacity: _isRead ? 0.72 : 1.0,
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: InkWell(
              onTap: _openUrl,
              onLongPress: _handleLongPress,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.item.source,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.tealAccent),
                          ),
                        ),
                        if (_isRead) const Icon(Icons.check_circle, size: 16, color: Colors.grey),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.item.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(widget.item.shortSummary, style: Theme.of(context).textTheme.bodyMedium),
                    if (widget.item.tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: widget.item.tags
                            .map((t) => Chip(
                                  label: Text(t, style: const TextStyle(fontSize: 11)),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ],
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Discuss with External AI (ChatGPT/Gemini)',
                          icon: const Icon(Icons.forum_outlined, color: Colors.tealAccent),
                          onPressed: () => ExternalAiChatService.showDiscussSheet(
                            context: context,
                            title: widget.item.title,
                            url: widget.item.url,
                            summary: widget.item.shortSummary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Summarize (Read or Voice)',
                          icon: const Icon(Icons.psychology),
                          onPressed: _handleLongPress,
                        ),
                        IconButton(
                          tooltip: 'Send to My WhatsApp',
                          icon: const Icon(Icons.chat),
                          onPressed: () {
                            final phone = Hive.box('app_prefs').get('waPhone', defaultValue: '') as String;
                            MessengerShareService.sendToWhatsAppSelf(
                              phoneWithCountryCode: phone,
                              title: widget.item.title,
                              summary: widget.item.shortSummary,
                              url: widget.item.url,
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Share via Messenger',
                          icon: const Icon(Icons.share),
                          onPressed: _shareMessengerOnly,
                        ),
                        IconButton(
                          tooltip: isSaved ? 'Remove from Saved' : 'Save (Auto-removes in 7d)',
                          icon: Icon(
                            isSaved ? Icons.bookmark : Icons.bookmark_add_outlined,
                            color: isSaved ? Colors.tealAccent : null,
                          ),
                          onPressed: () async {
                            final nowSaved = await _bookmarkService.toggleSave(widget.item.toJson());
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(nowSaved ? 'Saved for later!' : 'Removed from Saved.'),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class DeepBreakdownSheet extends StatefulWidget {
  final String title;
  final String url;
  final String snippet;
  final bool autoPlayVoice;
  final String? precomputedBreakdown;

  const DeepBreakdownSheet({
    super.key,
    required this.title,
    required this.url,
    required this.snippet,
    this.autoPlayVoice = false,
    this.precomputedBreakdown,
  });

  @override
  State<DeepBreakdownSheet> createState() => _DeepBreakdownSheetState();
}

class _DeepBreakdownSheetState extends State<DeepBreakdownSheet> {
  String? _breakdown;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBreakdown();
  }

  Future<void> _loadBreakdown() async {
    if (widget.precomputedBreakdown != null && widget.precomputedBreakdown!.isNotEmpty) {
      setState(() {
        _breakdown = widget.precomputedBreakdown;
        _loading = false;
      });
      if (widget.autoPlayVoice) {
        audioHandler.playSingle(
          AudioArticleItem(id: widget.url, title: widget.title, spokenText: widget.precomputedBreakdown!),
        );
      }
      return;
    }

    final cache = Hive.box('deep_cache');
    final cacheKey = 'deep_${widget.title}_${widget.url}';
    final cached = cache.get(cacheKey);
    if (cached != null) {
      final text = cached.toString();
      setState(() {
        _breakdown = text;
        _loading = false;
      });
      if (widget.autoPlayVoice) {
        audioHandler.playSingle(AudioArticleItem(id: widget.url, title: widget.title, spokenText: text));
      }
      return;
    }

    try {
      const storage = FlutterSecureStorage();
      final key = await storage.read(key: 'gemini_api_key') ?? '';
      final result = await GeminiService(key).getDeepBreakdown(widget.title, widget.url, widget.snippet);
      await cache.put(cacheKey, result);
      if (mounted) {
        setState(() {
          _breakdown = result;
          _loading = false;
        });
        if (widget.autoPlayVoice) {
          audioHandler.playSingle(AudioArticleItem(id: widget.url, title: widget.title, spokenText: result));
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      builder: (_, scrollController) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Discuss with External AI (ChatGPT/Gemini)',
                    icon: const Icon(Icons.forum_outlined, color: Colors.tealAccent),
                    onPressed: () => ExternalAiChatService.showDiscussSheet(
                      context: context,
                      title: widget.title,
                      url: widget.url,
                      summary: widget.snippet,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Open Source URL',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () => openExternalOrInAppUrl(widget.url, fallbackQuery: widget.title),
                  ),
                  if (_breakdown != null) ...[
                    IconButton.filled(
                      tooltip: 'Read Aloud (Works on Lock Screen)',
                      icon: const Icon(Icons.volume_up),
                      onPressed: () => audioHandler.playSingle(
                        AudioArticleItem(id: widget.url, title: widget.title, spokenText: _breakdown!),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Stop Audio',
                      icon: const Icon(Icons.stop_circle),
                      onPressed: () => audioHandler.stop(),
                    ),
                  ],
                ],
              ),
              const Divider(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: Text(_error!))
                        : SingleChildScrollView(
                            controller: scrollController,
                            padding: const EdgeInsets.only(bottom: 32),
                            child: SelectableText(_breakdown ?? ''),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompaniesScreen extends StatefulWidget {
  final List<String> companies;
  const CompaniesScreen({super.key, required this.companies});

  @override
  State<CompaniesScreen> createState() => _CompaniesScreenState();
}

class _CompaniesScreenState extends State<CompaniesScreen> {
  final _searchCtrl = TextEditingController();
  late List<String> _list;

  @override
  void initState() {
    super.initState();
    _list = List.from(widget.companies);
  }

  void _openCompanyInitiatives(String name) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CompanyInitiativesScreen(companyName: name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI in Production by Company')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Add or search any company (e.g. Uber, Zerodha)...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () {
                    final val = _searchCtrl.text.trim();
                    if (val.isNotEmpty) {
                      if (!_list.contains(val)) {
                        setState(() => _list.insert(0, val));
                      }
                      _searchCtrl.clear();
                      _openCompanyInitiatives(val);
                    }
                  },
                  child: const Text('Explore'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 100),
              itemCount: _list.length,
              itemBuilder: (_, i) => ListTile(
                leading: const Icon(Icons.apartment),
                title: Text(_list[i]),
                subtitle: const Text('Tap to view AI initiatives & systems'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openCompanyInitiatives(_list[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CompanyInitiativesScreen extends StatefulWidget {
  final String companyName;
  const CompanyInitiativesScreen({super.key, required this.companyName});

  @override
  State<CompanyInitiativesScreen> createState() => _CompanyInitiativesScreenState();
}

class _CompanyInitiativesScreenState extends State<CompanyInitiativesScreen> {
  List<Map<String, String>> _initiatives = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadInitiatives();
  }

  Future<void> _loadInitiatives() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final cache = Hive.box('deep_cache');
    final cacheKey = 'company_list_v2_${widget.companyName.toLowerCase()}';
    final cached = cache.get(cacheKey);
    if (cached != null) {
      final decoded = (jsonDecode(cached.toString()) as List<dynamic>)
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
      setState(() {
        _initiatives = decoded;
        _loading = false;
      });
      return;
    }

    try {
      const storage = FlutterSecureStorage();
      final key = await storage.read(key: 'gemini_api_key') ?? '';
      final list = await GeminiService(key).getCompanyAiInitiatives(widget.companyName);
      await cache.put(cacheKey, jsonEncode(list));
      if (mounted) {
        setState(() {
          _initiatives = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  String _urlFor(Map<String, String> item) {
    final raw = item['url'] ?? '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return 'https://www.google.com/search?q=${Uri.encodeComponent("${widget.companyName} ${item['title']} AI engineering")}';
  }

  void _openInitiativeLongPress(Map<String, String> item) {
    final title = '${widget.companyName}: ${item['title']}';
    final url = _urlFor(item);
    final snippet = item['summary'] ?? '';

    showSummarizeChoiceDialog(
      context: context,
      title: title,
      url: url,
      snippet: snippet,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bookmarkService = BookmarkService();
    final savedBox = Hive.box(BookmarkService.boxName);

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.companyName} â€” AI Initiatives'),
        actions: [
          IconButton(
            tooltip: 'Refresh Initiatives',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await Hive.box('deep_cache').delete('company_list_v2_${widget.companyName.toLowerCase()}');
              _loadInitiatives();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : ValueListenableBuilder(
                    valueListenable: savedBox.listenable(),
                    builder: (context, Box box, _) {
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 48),
                        itemCount: _initiatives.length,
                        itemBuilder: (_, idx) {
                          final item = _initiatives[idx];
                          final itemUrl = _urlFor(item);
                          final isSaved = box.containsKey(itemUrl);
                          final fullTitle = '${widget.companyName}: ${item['title']}';

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => openExternalOrInAppUrl(
                                itemUrl,
                                fallbackQuery: '${widget.companyName} ${item['title']} AI engineering',
                              ),
                              onLongPress: () => _openInitiativeLongPress(item),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Chip(
                                          label: Text(item['tag'] ?? 'AI', style: const TextStyle(fontSize: 11)),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          tooltip: 'Discuss with External AI (ChatGPT/Gemini)',
                                          icon: const Icon(Icons.forum_outlined, color: Colors.tealAccent, size: 20),
                                          onPressed: () => ExternalAiChatService.showDiscussSheet(
                                            context: context,
                                            title: fullTitle,
                                            url: itemUrl,
                                            summary: item['summary'] ?? '',
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Open Read URL',
                                          icon: const Icon(Icons.open_in_new, size: 20),
                                          onPressed: () => openExternalOrInAppUrl(
                                            itemUrl,
                                            fallbackQuery: '${widget.companyName} ${item['title']} AI engineering',
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Summarize (Read or Voice)',
                                          icon: const Icon(Icons.psychology),
                                          onPressed: () => _openInitiativeLongPress(item),
                                        ),
                                        IconButton(
                                          tooltip: isSaved ? 'Remove from Saved' : 'Save Initiative',
                                          icon: Icon(
                                            isSaved ? Icons.bookmark : Icons.bookmark_add_outlined,
                                            color: isSaved ? Colors.tealAccent : null,
                                          ),
                                          onPressed: () async {
                                            final nowSaved = await bookmarkService.toggleSave({
                                              'title': fullTitle,
                                              'url': itemUrl,
                                              'source': widget.companyName,
                                              'short_summary': item['summary'] ?? '',
                                              'tags': [item['tag'] ?? 'CompanyAI'],
                                            });
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(nowSaved ? 'Saved!' : 'Removed from Saved.'),
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item['title'] ?? '',
                                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(item['summary'] ?? ''),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
      ),
    );
  }
}

class SurpriseMeSheet extends StatefulWidget {
  const SurpriseMeSheet({super.key});

  @override
  State<SurpriseMeSheet> createState() => _SurpriseMeSheetState();
}

class _SurpriseMeSheetState extends State<SurpriseMeSheet> {
  String _selectedTopic = 'All';
  Map<String, String>? _insight;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _generate();
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = Hive.box('app_prefs');
      final seen = (prefs.get('seen_surprises', defaultValue: <String>[]) as List).cast<String>();
      const storage = FlutterSecureStorage();
      final key = await storage.read(key: 'gemini_api_key') ?? '';
      final result = await GeminiService(key).getSurpriseInsight(
        topicFilter: _selectedTopic,
        seenTitles: seen,
      );
      seen.insert(0, result['title'] ?? '');
      await prefs.put('seen_surprises', seen.take(30).toList());
      if (mounted) setState(() { _insight = result; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String _surpriseUrl() {
    if (_insight == null) return '';
    final raw = _insight!['url'] ?? '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return 'https://www.google.com/search?q=${Uri.encodeComponent("${_insight!['title']} AI engineering")}';
  }

  void _openSurpriseLongPress() {
    if (_insight == null) return;
    showSummarizeChoiceDialog(
      context: context,
      title: _insight!['title']!,
      url: _surpriseUrl(),
      snippet: _insight!['summary'] ?? '',
      precomputedBreakdown: _insight!['deep_breakdown'] ?? '',
    );
  }

  @override
  Widget build(BuildContext context) {
    final bookmarkService = BookmarkService();
    final savedBox = Hive.box(BookmarkService.boxName);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.84,
      builder: (_, scrollCtrl) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: ['All', 'Hacks', 'Architecture', 'Case Studies'].map((topic) {
                  return ChoiceChip(
                    label: Text(topic),
                    selected: _selectedTopic == topic,
                    onSelected: (_) {
                      setState(() => _selectedTopic = topic);
                      _generate();
                    },
                  );
                }).toList(),
              ),
              const Divider(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: SelectableText(_error!))
                        : SingleChildScrollView(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.only(bottom: 24),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => openExternalOrInAppUrl(
                                _surpriseUrl(),
                                fallbackQuery: '${_insight?['title']} AI engineering',
                              ),
                              onLongPress: _openSurpriseLongPress,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _insight?['title'] ?? '',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Discuss with External AI (ChatGPT/Gemini)',
                                          icon: const Icon(Icons.forum_outlined, color: Colors.tealAccent),
                                          onPressed: () => ExternalAiChatService.showDiscussSheet(
                                            context: context,
                                            title: _insight!['title']!,
                                            url: _surpriseUrl(),
                                            summary: _insight!['summary'] ?? '',
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Open Read URL',
                                          icon: const Icon(Icons.open_in_new),
                                          onPressed: () => openExternalOrInAppUrl(
                                            _surpriseUrl(),
                                            fallbackQuery: '${_insight?['title']} AI engineering',
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Tap to open source URL â€¢ Long-press for Read/Voice summary',
                                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.tealAccent),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(_insight?['summary'] ?? '', style: const TextStyle(fontWeight: FontWeight.w500)),
                                    const SizedBox(height: 12),
                                    Text(_insight?['deep_breakdown'] ?? ''),
                                  ],
                                ),
                              ),
                            ),
                          ),
              ),
              if (_insight != null)
                ValueListenableBuilder(
                  valueListenable: savedBox.listenable(),
                  builder: (context, Box box, _) {
                    final surpriseUrl = _surpriseUrl();
                    final isSaved = box.containsKey(surpriseUrl);

                    return Wrap(
                      alignment: WrapAlignment.spaceEvenly,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _openSurpriseLongPress,
                          icon: const Icon(Icons.psychology),
                          label: const Text('Summarize'),
                        ),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final nowSaved = await bookmarkService.toggleSave({
                              'title': _insight!['title'],
                              'url': surpriseUrl,
                              'source': 'Surprise Me (${_insight!['category']})',
                              'short_summary': _insight!['deep_breakdown'],
                              'tags': ['SurpriseMe'],
                            });
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(nowSaved ? 'Saved!' : 'Removed from Saved.')),
                              );
                            }
                          },
                          icon: Icon(isSaved ? Icons.bookmark : Icons.bookmark_add),
                          label: Text(isSaved ? 'Saved' : 'Save'),
                        ),
                        FilledButton.icon(
                          onPressed: _generate,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Next'),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final box = Hive.box(BookmarkService.boxName);

    return Scaffold(
      appBar: AppBar(title: const Text('Saved (Auto-Expires)')),
      body: ValueListenableBuilder(
        valueListenable: box.listenable(),
        builder: (context, Box b, _) {
          final items = b.values
              .whereType<Map>()
              .map((m) => ArticleItem.fromJson(Map<String, dynamic>.from(m)))
              .toList()
              .reversed
              .toList();

          if (items.isEmpty) {
            return const Center(child: Text('No saved items. Bookmark any card to read later.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 100, top: 8),
            itemCount: items.length,
            itemBuilder: (_, i) => Dismissible(
              key: Key('${items[i].url}_${items[i].savedAtMillis}_$i'),
              background: Container(
                color: Colors.redAccent,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete, color: Colors.white),
              ),
              onDismissed: (_) async {
                await BookmarkService().removeItem(items[i].url);
              },
              child: ArticleCard(item: items[i]),
            ),
          );
        },
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _apiCtrl = TextEditingController();
  final _waCtrl = TextEditingController();
  final _storage = const FlutterSecureStorage();
  final _prefs = Hive.box('app_prefs');

  int _expiryDays = 7;
  TimeOfDay _notifyTime = const TimeOfDay(hour: 18, minute: 0);

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final key = await _storage.read(key: 'gemini_api_key') ?? '';
    _apiCtrl.text = key;
    _waCtrl.text = _prefs.get('waPhone', defaultValue: '') as String;
    setState(() {
      _expiryDays = _prefs.get('expiryDays', defaultValue: 7) as int;
      final h = _prefs.get('notifyHour', defaultValue: 18) as int;
      final m = _prefs.get('notifyMinute', defaultValue: 0) as int;
      _notifyTime = TimeOfDay(hour: h, minute: m);
    });
  }

  Future<void> _scheduleDailyNotification() async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      _notifyTime.hour,
      _notifyTime.minute,
    );
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    await notificationsPlugin.zonedSchedule(
      1001,
      'AI Dev Pulse Ready',
      'Your daily top AI developer hacks, models & engineering reads are ready.',
      scheduled,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_digest_channel',
          'Daily AI Digest',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> _saveSettings() async {
    await _storage.write(key: 'gemini_api_key', value: _apiCtrl.text.trim());
    await _prefs.put('waPhone', _waCtrl.text.trim());
    await _prefs.put('expiryDays', _expiryDays);
    await _prefs.put('notifyHour', _notifyTime.hour);
    await _prefs.put('notifyMinute', _notifyTime.minute);
    await _scheduleDailyNotification();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settings & daily notification schedule saved!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          TextField(
            controller: _apiCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Gemini API Key (Free Tier)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _waCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'My WhatsApp Number (with country code, e.g. 919876543210)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily Notification Time'),
            subtitle: Text(_notifyTime.format(context)),
            trailing: const Icon(Icons.access_time),
            onTap: () async {
              final picked = await showTimePicker(context: context, initialTime: _notifyTime);
              if (picked != null) setState(() => _notifyTime = picked);
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _expiryDays,
            decoration: const InputDecoration(
              labelText: 'Auto-Remove Saved Bookmarks After',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 3, child: Text('3 Days')),
              DropdownMenuItem(value: 7, child: Text('7 Days (Default)')),
              DropdownMenuItem(value: 14, child: Text('14 Days')),
              DropdownMenuItem(value: 30, child: Text('30 Days')),
              DropdownMenuItem(value: 0, child: Text('Never')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _expiryDays = v);
            },
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saveSettings,
            icon: const Icon(Icons.save),
            label: const Text('Save Settings'),
          ),
        ],
      ),
    );
  }
}