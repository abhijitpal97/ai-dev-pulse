import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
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
          final list = rawCats[key] as List? ?? [];
          parsed[key] = list.map((e) => ArticleItem.fromJson(Map<String, dynamic>.from(e))).toList();
        }
        final comps = (decoded['companies'] as List?)?.map((e) => e.toString()).toList();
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
      body: pages[_navIndex],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openSurpriseMe,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Surprise Me'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (i) => setState(() => _navIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.bolt), label: 'Daily Feed'),
          NavigationDestination(icon: Icon(Icons.business), label: 'Companies'),
          NavigationDestination(icon: Icon(Icons.bookmark), label: 'Saved'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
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
                        padding: const EdgeInsets.only(bottom: 88, top: 8),
                        itemCount: list.length,
                        itemBuilder: (ctx, idx) => ArticleCard(item: list[idx]),
                      ),
                    );
                  }).toList(),
                ),
    );
  }
}

class ArticleCard extends StatefulWidget {
  final ArticleItem item;
  const ArticleCard({super.key, required this.item});

  @override
  State<ArticleCard> createState() => _ArticleCardState();
}

class _ArticleCardState extends State<ArticleCard> {
  final _readBox = Hive.box('read_history');

  bool get _isRead => _readBox.get(widget.item.url, defaultValue: false) as bool;

  Future<void> _openUrl() async {
    await _readBox.put(widget.item.url, true);
    setState(() {});
    final uri = Uri.tryParse(widget.item.url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    }
  }

  void _openDeepBreakdown() async {
    await _readBox.put(widget.item.url, true);
    setState(() {});
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DeepBreakdownSheet(
        title: widget.item.title,
        url: widget.item.url,
        snippet: widget.item.shortSummary,
      ),
    );
  }

  void _shareMessengerOnly() {
    final shareText = '${widget.item.title}\n\n${widget.item.shortSummary}\n\n${widget.item.url}';
    showModalBottomSheet(
      context: context,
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
    return Opacity(
      opacity: _isRead ? 0.65 : 1.0,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: InkWell(
          onTap: _openUrl,
          onLongPress: _openDeepBreakdown,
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
                      tooltip: 'Deep Breakdown & Listen',
                      icon: const Icon(Icons.psychology),
                      onPressed: _openDeepBreakdown,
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
                      tooltip: 'Save (Auto-removes in 7d)',
                      icon: const Icon(Icons.bookmark_add_outlined),
                      onPressed: () async {
                        await BookmarkService().saveItem(widget.item.toJson());
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Saved for later!')),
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
  }
}

class DeepBreakdownSheet extends StatefulWidget {
  final String title;
  final String url;
  final String snippet;

  const DeepBreakdownSheet({
    super.key,
    required this.title,
    required this.url,
    required this.snippet,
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
    final cache = Hive.box('deep_cache');
    final cached = cache.get(widget.url);
    if (cached != null) {
      setState(() {
        _breakdown = cached.toString();
        _loading = false;
      });
      return;
    }

    try {
      const storage = FlutterSecureStorage();
      final key = await storage.read(key: 'gemini_api_key') ?? '';
      final result = await GeminiService(key).getDeepBreakdown(widget.title, widget.url, widget.snippet);
      await cache.put(widget.url, result);
      if (mounted) {
        setState(() {
          _breakdown = result;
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

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.all(16),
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
                if (_breakdown != null)
                  IconButton.filled(
                    tooltip: 'Read Aloud (Works on Lock Screen)',
                    icon: const Icon(Icons.volume_up),
                    onPressed: () => audioHandler.playSingle(
                      AudioArticleItem(id: widget.url, title: widget.title, spokenText: _breakdown!),
                    ),
                  ),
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
                          child: SelectableText(_breakdown ?? ''),
                        ),
            ),
          ],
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
    _list = List<String>.from(widget.companies);
  }

  void _openCompany(String name) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => CompanyDetailSheet(companyName: name),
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
                      _openCompany(val);
                    }
                  },
                  child: const Text('Explore'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _list.length,
              itemBuilder: (_, i) => ListTile(
                leading: const Icon(Icons.apartment),
                title: Text(_list[i]),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openCompany(_list[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CompanyDetailSheet extends StatefulWidget {
  final String companyName;
  const CompanyDetailSheet({super.key, required this.companyName});

  @override
  State<CompanyDetailSheet> createState() => _CompanyDetailSheetState();
}

class _CompanyDetailSheetState extends State<CompanyDetailSheet> {
  String? _content;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      const storage = FlutterSecureStorage();
      final key = await storage.read(key: 'gemini_api_key') ?? '';
      final text = await GeminiService(key).getCompanyAiInsights(widget.companyName);
      if (mounted) setState(() { _content = text; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'How ${widget.companyName} Solves with AI',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (_content != null) ...[
                  IconButton(
                    icon: const Icon(Icons.volume_up),
                    onPressed: () => audioHandler.playSingle(
                      AudioArticleItem(
                        id: 'company_${widget.companyName}',
                        title: '${widget.companyName} AI Engineering',
                        spokenText: _content!,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.bookmark_add),
                    onPressed: () async {
                      await BookmarkService().saveItem({
                        'title': 'How ${widget.companyName} Solves with AI',
                        'url': 'company://${widget.companyName}',
                        'source': widget.companyName,
                        'short_summary': _content!,
                        'tags': ['CompanyAI'],
                      });
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Saved to bookmarks!')),
                        );
                      }
                    },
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
                          controller: scrollCtrl,
                          child: SelectableText(_content ?? ''),
                        ),
            ),
          ],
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

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.all(16),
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
                      ? Center(child: Text(_error!))
                      : SingleChildScrollView(
                          controller: scrollCtrl,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _insight?['title'] ?? '',
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              Text(_insight?['summary'] ?? '', style: const TextStyle(fontWeight: FontWeight.w500)),
                              const SizedBox(height: 12),
                              SelectableText(_insight?['deep_breakdown'] ?? ''),
                            ],
                          ),
                        ),
            ),
            if (_insight != null)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => audioHandler.playSingle(
                      AudioArticleItem(
                        id: 'surprise_${DateTime.now().millisecondsSinceEpoch}',
                        title: _insight!['title']!,
                        spokenText: '${_insight!['summary']}. ${_insight!['deep_breakdown']}',
                      ),
                    ),
                    icon: const Icon(Icons.volume_up),
                    label: const Text('Listen'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () async {
                      await BookmarkService().saveItem({
                        'title': _insight!['title'],
                        'url': 'surprise://${_insight!['title']}',
                        'source': 'Surprise Me (${_insight!['category']})',
                        'short_summary': _insight!['deep_breakdown'],
                        'tags': ['SurpriseMe'],
                      });
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Saved to bookmarks!')),
                        );
                      }
                    },
                    icon: const Icon(Icons.bookmark_add),
                    label: const Text('Save'),
                  ),
                  FilledButton.icon(
                    onPressed: _generate,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Next'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  @override
  Widget build(BuildContext context) {
    final box = Hive.box(BookmarkService.boxName);
    final items = box.values
        .whereType<Map>()
        .map((m) => ArticleItem.fromJson(Map<String, dynamic>.from(m)))
        .toList()
        .reversed
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Saved (Auto-Expires)')),
      body: items.isEmpty
          ? const Center(child: Text('No saved items. Bookmark any card to read later.'))
          : ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) => Dismissible(
                key: Key(items[i].url + i.toString()),
                onDismissed: (_) async {
                  await box.delete(items[i].url);
                  setState(() {});
                },
                child: ArticleCard(item: items[i]),
              ),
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
        padding: const EdgeInsets.all(16),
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