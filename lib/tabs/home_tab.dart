import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../config.dart';
import '../widgets/news_card.dart';
import '../screens/live_stream/live_stream_screen.dart';
import '../services/live_stream_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Filter options
// ---------------------------------------------------------------------------
enum _Filter { all, news, announcement, facebook, twitter }

extension _FilterExt on _Filter {
  String get label {
    switch (this) {
      case _Filter.all:          return 'All';
      case _Filter.news:         return 'News';
      case _Filter.announcement: return 'Announcement';
      case _Filter.facebook:     return 'Facebook';
      case _Filter.twitter:      return 'Twitter';
    }
  }
  IconData get icon {
    switch (this) {
      case _Filter.all:          return Icons.list_alt_rounded;
      case _Filter.news:         return Icons.newspaper;
      case _Filter.announcement: return Icons.campaign_rounded;
      case _Filter.facebook:     return Icons.facebook;
      case _Filter.twitter:      return Icons.alternate_email;
    }
  }
}

// ---------------------------------------------------------------------------
// Unified feed item
// ---------------------------------------------------------------------------
class _FeedItem {
  final Map<String, dynamic> data;
  final DateTime             date;
  const _FeedItem({required this.data, required this.date});

  String get type    => data['type']    as String? ?? 'news';
  String get subtype => data['subtype'] as String? ?? '';

  _Filter get bucket {
    if (type == 'facebook')     return _Filter.facebook;
    if (type == 'twitter')      return _Filter.twitter;
    if (type == 'announcement') return _Filter.announcement;
    return _Filter.news;
  }
  bool matches(_Filter f) => f == _Filter.all || bucket == f;
}

// ---------------------------------------------------------------------------
// HomeTab
// ---------------------------------------------------------------------------
class HomeTab extends StatefulWidget {
  final String region;
  final int    refreshTrigger;
  const HomeTab({Key? key, required this.region, this.refreshTrigger = 0}) : super(key: key);

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with WidgetsBindingObserver {
  bool    _loading = true;
  _Filter _filter      = _Filter.all;
  String? _pageFilter;
  int     _gen     = 0;
  String  _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _newsItems    = [];
  List<Map<String, dynamic>> _fbItems      = [];
  List<Map<String, dynamic>> _twitterItems = [];

  Map<String, String>  _pageNames   = {};
  Map<String, String?> _fbNextAfter = {};
  bool    _loadingMore  = false;
  bool    _pagingFailed = false;

  String? _twitterNextCursor;
  bool    _twitterHasMore     = true;
  bool    _twitterLoadingMore = false;

  String? _newsError;
  String? _fbError;
  String? _twitterError;

  late ScrollController _scrollController;

  // ── Live sessions ──────────────────────────────────────────────
  List<Map<String, dynamic>> _liveSessions = [];
  bool   _liveLoading = false;
  StreamSubscription<void>? _sessionsSub;

  // Singleton service — shared with LiveStreamScreen
  final _svc = LiveStreamService();

  // ── User info ─────────────────────────────────────────────────
  String get _myName {
    final u = FirebaseAuth.instance.currentUser;
    return u?.displayName ?? u?.email?.split('@').first ?? 'Me';
  }
  String? get _myAvatar => FirebaseAuth.instance.currentUser?.photoURL;

  String _myLaravelId = '';

  int get _myAgoraUid {
    final parsed = int.tryParse(_myLaravelId);
    if (parsed != null && parsed > 0) return parsed & 0x7FFFFFFF;
    final hash = _myLaravelId.hashCode & 0x7FFFFFFF;
    return hash == 0 ? 1 : hash;
  }

  // ── Lifecycle ──────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _myLaravelId = p.getString('laravel_user_id') ?? '');
    });

    _scrollController = ScrollController()..addListener(_onScroll);
    _loadAll();
    _fetchLiveSessions(showLoading: true);

    // ── WebSocket session updates ──────────────────────────────
    // Open a WebSocket connection (channel is empty — home tab only needs
    // session-level events, not a live channel subscription).
    _svc.subscribeSessionUpdates(widget.region);

    // Update instantly when server fires sessions.updated — the payload
    // already contains the full session list, so no HTTP round-trip needed.
    _sessionsSub = _svc.sessionsStream.listen((sessions) {
      if (mounted) setState(() => _liveSessions = sessions);
    });
  }

  @override
  void didUpdateWidget(HomeTab old) {
    super.didUpdateWidget(old);
    if (old.region != widget.region) {
      _loadAll();
      _fetchLiveSessions();
      // Re-subscribe to the new region's session channel
      _svc.subscribeSessionUpdates(widget.region);
    }
    if (old.refreshTrigger != widget.refreshTrigger) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _sessionsSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    // Do NOT call _svc.disconnect() here — the singleton may be in use by
    // LiveStreamScreen. The WebSocket reconnects automatically when needed.
    super.dispose();
  }

  // Re-subscribe to session updates when app comes back to foreground (e.g.
  // returning from a live stream closes the Agora screen, which calls
  // _svc.disconnect() — the session WS auto-reconnects but we ensure it is
  // subscribed to the right region immediately).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _svc.subscribeSessionUpdates(widget.region);
      _fetchLiveSessions();
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) _loadMore();
  }

  // ── Live sessions ──────────────────────────────────────────────
  Future<void> _fetchLiveSessions({bool showLoading = false}) async {
    if (!mounted) return;
    if (showLoading) setState(() => _liveLoading = true);
    try {
      final sessions = await LiveStreamService.fetchActiveSessions(widget.region);
      if (mounted) {
        setState(() {
          _liveSessions = sessions;
          _liveLoading  = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _liveLoading = false);
    }
  }

  // ── Start / join live ──────────────────────────────────────────
  Future<void> _startLive() async {
    await _fetchLiveSessions();

    final myExisting = _liveSessions
        .where((s) => s['broadcaster_uid'] == _myLaravelId)
        .toList();

    if (myExisting.isNotEmpty) {
      await _rejoinAsBroadcaster(myExisting.first);
      return;
    }

    final channel = '${_regionToChannel(widget.region)}_$_myAgoraUid';

    try {
      // Connect WebSocket BEFORE startLive so we are subscribed when the
      // server fires broadcastRoster() — otherwise the users_updated event
      // arrives before the client is listening and is silently dropped.
      LiveStreamService().connect(
        channel:       channel,
        myUid:         _myAgoraUid.toString(),
        myName:        _myName,
        myFirebaseUid: _myLaravelId,
      );
      // Small delay to let the WS handshake + channel subscription complete
      await Future.delayed(const Duration(milliseconds: 400));

      await LiveStreamService().startLive(
        channel:           channel,
        broadcasterName:   _myName,
        broadcasterAvatar: _myAvatar,
        region:            widget.region,
      );

      final result = await LiveStreamService().fetchToken(
        channel: channel,
        uid:     _myAgoraUid,
      );
      if (!mounted) return;

      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveStreamScreen(
        appId:             result['app_id'] ?? '',
        channelName:       channel,
        token:             result['token']  ?? '',
        uid:               _myAgoraUid,
        isBroadcaster:     true,
        broadcasterName:   _myName,
        broadcasterAvatar: _myAvatar,
        myFirebaseUid:     _myLaravelId,
      )));

      await LiveStreamService().endLive(channel).catchError((_) {});
      // Re-subscribe to session WebSocket so the home strip updates
      // immediately — LiveStreamScreen.dispose() calls _svc.disconnect()
      // which may leave the session socket in a stale state.
      _svc.subscribeSessionUpdates(widget.region);
      _fetchLiveSessions();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start live: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _rejoinAsBroadcaster(Map<String, dynamic> session) async {
    final channel = session['channel'] as String? ?? '';
    try {
      // Connect WebSocket BEFORE startLive — same reason as _startLive():
      // the server fires broadcastRoster() inside start(), and if the WS
      // isn't subscribed yet that event is lost, leaving the roster empty
      // until the next heartbeat (30 s later).
      LiveStreamService().connect(
        channel:       channel,
        myUid:         _myAgoraUid.toString(),
        myName:        _myName,
        myFirebaseUid: _myLaravelId,
      );
      await Future.delayed(const Duration(milliseconds: 400));

      // Re-register the session so the server upserts the broadcaster back
      // into the roster, fires broadcaster_joined to viewers, and pushes the
      // full roster via broadcastRoster() — all before we even open the screen.
      await LiveStreamService().startLive(
        channel:           channel,
        broadcasterName:   _myName,
        broadcasterAvatar: _myAvatar,
        region:            widget.region,
      );

      final result = await LiveStreamService().fetchToken(
        channel: channel,
        uid:     _myAgoraUid,
      );
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveStreamScreen(
        appId:             result['app_id'] ?? '',
        channelName:       channel,
        token:             result['token']  ?? '',
        uid:               _myAgoraUid,
        isBroadcaster:     true,
        broadcasterName:   _myName,
        broadcasterAvatar: _myAvatar,
        myFirebaseUid:     _myLaravelId,
      )));
      await LiveStreamService().endLive(channel).catchError((_) {});
      _svc.subscribeSessionUpdates(widget.region);
      _fetchLiveSessions();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not rejoin stream: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _joinLive(Map<String, dynamic> session) async {
    final channel = session['channel'] as String? ?? '';

    if (session['broadcaster_uid'] == _myLaravelId) {
      await _rejoinAsBroadcaster(session);
      return;
    }

    try {
      final result = await LiveStreamService().fetchToken(
        channel: channel,
        uid:     _myAgoraUid,
      );
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveStreamScreen(
        appId:             result['app_id'] ?? '',
        channelName:       channel,
        token:             result['token']  ?? '',
        uid:               _myAgoraUid,
        isBroadcaster:     false,
        broadcasterName:   session['broadcaster_name']   as String? ?? 'Live',
        broadcasterAvatar: (session['broadcaster_avatar'] is String)
            ? session['broadcaster_avatar'] as String : null,
        myFirebaseUid:     _myLaravelId,
      )));
      _svc.subscribeSessionUpdates(widget.region);
      _fetchLiveSessions();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not join: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  String _regionToChannel(String region) => region
      .toLowerCase()
      .replaceAll(' ', '_')
      .replaceAll(RegExp(r'[^a-z0-9_]'), '');

  // ── Fetch news/social ──────────────────────────────────────────
  Future<void> _loadAll() async {
    if (!mounted) return;
    final int gen = ++_gen;
    setState(() {
      _loading = true; _newsError = null; _fbError = null; _twitterError = null;
      _pagingFailed = false; _newsItems = []; _fbItems = []; _twitterItems = [];
      _fbNextAfter = {}; _pageNames = {}; _pageFilter = null;
      _twitterNextCursor = null; _twitterHasMore = true; _twitterLoadingMore = false;
    });
    final results = await Future.wait([
      _fetchNews(), _fetchFbFeed(), _fetchPageNames(), _fetchTwitterFeed(refresh: true),
    ]);
    if (!mounted || gen != _gen) return;
    setState(() {
      _newsItems    = results[0]['items']      as List<Map<String, dynamic>>;
      _newsError    = results[0]['error']      as String?;
      _fbItems      = results[1]['items']      as List<Map<String, dynamic>>;
      _twitterItems = results[3]['items']      as List<Map<String, dynamic>>;
      _twitterError = results[3]['error']      as String?;
      _twitterNextCursor = results[3]['next_cursor'] as String?;
      _twitterHasMore    = results[3]['has_more']    as bool? ?? false;
      _fbNextAfter  = Map<String, String?>.from(results[1]['nextAfter'] as Map<String, String?>? ?? {});
      _fbError      = results[1]['error']      as String?;
      _pageNames    = Map<String, String>.from(results[2] as Map<String, String>? ?? {});
      _loading      = false;
    });
  }

  Future<Map<String, dynamic>> _fetchNews() async {
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/news')).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final all = ((jsonDecode(res.body)['data'] as List?) ?? []).cast<Map<String, dynamic>>();
        return {'items': all.where((item) {
          final r = (item['region'] as String? ?? '').trim().toLowerCase();
          return r.isEmpty || r == widget.region.toLowerCase();
        }).toList(), 'error': null};
      }
      return {'items': <Map<String, dynamic>>[], 'error': 'News unavailable (${res.statusCode})'};
    } catch (_) {
      return {'items': <Map<String, dynamic>>[], 'error': 'News: connection failed'};
    }
  }

  Future<Map<String, dynamic>> _fetchTwitterFeed({bool refresh = false}) async {
    try {
      final region = widget.region.toLowerCase();
      final cursor = refresh ? null : _twitterNextCursor;
      final uri = Uri.parse('$smBaseUrl/api/twitter/$region').replace(
        queryParameters: {'limit': '10', if (cursor != null) 'cursor': cursor},
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        final items = ((j['data'] as List?) ?? []).cast<Map<String, dynamic>>().map((t) {
          final m = Map<String, dynamic>.from(t);
          m['reactions'] = {'like': t['like_count'] ?? 0, 'retweet': t['retweet_count'] ?? 0, 'reply': t['reply_count'] ?? 0};
          return m;
        }).toList();
        return {'items': items, 'next_cursor': j['next_cursor'], 'has_more': j['has_more'] ?? false, 'error': null};
      }
      return {'items': <Map<String, dynamic>>[], 'next_cursor': null, 'has_more': false, 'error': 'Twitter feed unavailable'};
    } catch (_) {
      return {'items': <Map<String, dynamic>>[], 'next_cursor': null, 'has_more': false, 'error': 'Failed to load tweets'};
    }
  }

  Future<Map<String, dynamic>> _fetchFbFeed({Map<String, String?> afters = const {}}) async {
    try {
      final region = widget.region.toLowerCase();
      String url = '$smBaseUrl/api/facebook/$region';
      final active = Map.fromEntries(afters.entries.where((e) => e.value != null));
      if (active.isNotEmpty) url = '$url?afters=${Uri.encodeComponent(jsonEncode(active))}';
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = j['next_after'];
        final Map<String, String?> nextAfters = raw is Map ? raw.map((k, v) => MapEntry(k as String, v as String?)) : {};
        return {'items': (j['data'] as List? ?? []).cast<Map<String, dynamic>>(), 'nextAfter': nextAfters, 'error': j['error']};
      }
      return {'items': <Map<String, dynamic>>[], 'nextAfter': <String, String?>{}, 'error': 'Facebook unavailable'};
    } catch (_) {
      return {'items': <Map<String, dynamic>>[], 'nextAfter': <String, String?>{}, 'error': 'Facebook: connection failed'};
    }
  }

  Future<Map<String, String>> _fetchPageNames() async {
    try {
      final res = await http.get(Uri.parse('$smBaseUrl/api/facebook/${widget.region.toLowerCase()}/pages')).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final raw = (jsonDecode(res.body)['data'] as Map?)?.cast<String, dynamic>() ?? {};
        return raw.map((k, v) => MapEntry(k, v as String? ?? k));
      }
    } catch (_) {}
    return {};
  }

  // ── Pagination ─────────────────────────────────────────────────
  Future<void> _loadMore() async {
    if (_loadingMore || !mounted) return;
    final canFb = _fbNextAfter.values.any((c) => c != null) && (_filter == _Filter.all || _filter == _Filter.facebook);
    final canTw = _twitterHasMore && !_twitterLoadingMore && (_filter == _Filter.all || _filter == _Filter.twitter);
    if (!canFb && !canTw) return;
    setState(() { _loadingMore = true; _pagingFailed = false; });
    final futs = <Future<void>>[];
    if (canFb) futs.add(_loadMoreFacebook());
    if (canTw) futs.add(_loadMoreTwitter());
    await Future.wait(futs);
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _loadMoreFacebook() async {
    final r = await _fetchFbFeed(afters: _fbNextAfter);
    if (!mounted) return;
    if (r['error'] != null) { setState(() => _pagingFailed = true); return; }
    setState(() {
      _fbItems.addAll(r['items'] as List<Map<String, dynamic>>);
      _fbNextAfter = {..._fbNextAfter, ...Map<String, String?>.from(r['nextAfter'] as Map<String, String?>? ?? {})};
      _pagingFailed = false;
    });
  }

  Future<void> _loadMoreTwitter() async {
    if (!_twitterHasMore || _twitterLoadingMore) return;
    setState(() => _twitterLoadingMore = true);
    final r = await _fetchTwitterFeed(refresh: false);
    if (!mounted) return;
    setState(() {
      _twitterLoadingMore = false;
      if (r['error'] != null) { _pagingFailed = true; return; }
      _twitterItems.addAll(r['items'] as List<Map<String, dynamic>>);
      _twitterNextCursor = r['next_cursor'] as String?;
      _twitterHasMore    = r['has_more']    as bool? ?? false;
      _pagingFailed = false;
    });
  }

  Future<void> _retryLoadMore() async {
    setState(() => _pagingFailed = false);
    await _loadMore();
  }

  // ── Merge ──────────────────────────────────────────────────────
  List<_FeedItem> get _merged {
    final seen  = <String>{};
    final items = <_FeedItem>[];
    for (final n in _newsItems) {
      final id = n['id'] as String? ?? '';
      if (id.isEmpty || seen.add(id)) items.add(_FeedItem(data: n, date: _parseDate(n['date'] as String? ?? '')));
    }
    for (final f in _fbItems) {
      final id = f['id'] as String? ?? '';
      if (id.isEmpty || seen.add(id)) items.add(_FeedItem(data: f, date: _parseDate(f['date'] as String? ?? '')));
    }
    for (final t in _twitterItems) {
      final id = t['id'] as String? ?? '';
      if (id.isEmpty || seen.add(id)) items.add(_FeedItem(data: t, date: _parseDate(t['date'] as String? ?? '')));
    }
    items.sort((a, b) => b.date.compareTo(a.date));
    return items;
  }

  DateTime _parseDate(String s) {
    if (s.isEmpty) return DateTime(2000);
    try { return DateTime.parse(s); } catch (_) {}
    const mon = {'Jan':'01','Feb':'02','Mar':'03','Apr':'04','May':'05','Jun':'06','Jul':'07','Aug':'08','Sep':'09','Oct':'10','Nov':'11','Dec':'12'};
    final m = RegExp(r'(\w{3})\s+(\d{1,2}),\s+(\d{4})\s+(\d{1,2}):(\d{2})\s+(AM|PM)').firstMatch(s);
    if (m == null) return DateTime(2000);
    var hr = int.parse(m.group(4)!);
    final ap = m.group(6)!;
    if (ap == 'PM' && hr != 12) hr += 12;
    if (ap == 'AM' && hr == 12) hr  = 0;
    try { return DateTime(int.parse(m.group(3)!), int.parse(mon[m.group(1)!]!), int.parse(m.group(2)!), hr, int.parse(m.group(5)!)); }
    catch (_) { return DateTime(2000); }
  }

  String _excerpt(String s) => s.length <= 160 ? s : '${s.substring(0, 160).trimRight()}...';
  String _cap(String s)      => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  bool get _canLoadMore {
    return (_fbNextAfter.values.any((c) => c != null) && (_filter == _Filter.all || _filter == _Filter.facebook)) ||
           (_twitterHasMore && (_filter == _Filter.all || _filter == _Filter.twitter));
  }

  // ── Build ──────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final merged   = _merged;
    final filtered = merged.where((i) {
      if (!i.matches(_filter)) return false;
      if (_pageFilter != null) {
        if (i.type != 'facebook' || (i.data['page_id'] as String? ?? '') != _pageFilter) return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q       = _searchQuery.toLowerCase();
        final title   = (i.data['title']   as String? ?? '').toLowerCase();
        final content = (i.data['content'] as String? ?? '').toLowerCase();
        if (!title.contains(q) && !content.contains(q)) return false;
      }
      return true;
    }).toList();

    final banners = <Widget>[
      if (_newsError    != null) _ErrorBanner(message: _newsError!,    onRetry: _loadAll),
      if (_fbError      != null) _ErrorBanner(message: _fbError!,      onRetry: _loadAll),
      if (_twitterError != null) _ErrorBanner(message: _twitterError!, onRetry: _loadAll),
      if (_pagingFailed)         _PagingFailedBanner(onRetry: _retryLoadMore),
    ];

    final rowCount = 1 + 1 + banners.length + filtered.length + 1;

    return Stack(children: [
      RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
          itemCount: rowCount,
          itemBuilder: (ctx, idx) {

            if (idx == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _searchQuery = val.trim()),
                      decoration: InputDecoration(
                        hintText: 'Search news and announcements...',
                        hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade400),
                        prefixIcon: Icon(Icons.search_rounded, color: Colors.grey.shade400, size: 20),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18, color: Colors.grey),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  _FilterBar(
                    selected:     _filter,
                    onChanged:    (f) => setState(() { _filter = f; _pageFilter = null; }),
                    region:       _cap(widget.region),
                    count:        filtered.length,
                    pageNames:    _pageNames,
                    pageFilter:   _pageFilter,
                    onPageFilter: (id) => setState(() => _pageFilter = id),
                  ),
                ],
              );
            }

            if (idx == 1) {
              return _LiveStrip(
                sessions:    _liveSessions,
                loading:     _liveLoading,
                myName:      _myName,
                myAvatar:    _myAvatar,
                myLaravelId: _myLaravelId,
                onStartLive: _startLive,
                onJoinLive:  _joinLive,
              );
            }

            if (idx <= 2 + banners.length - 1) return banners[idx - 2];

            final itemIdx = idx - 2 - banners.length;

            if (itemIdx == filtered.length) {
              if (_loadingMore) return const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator()));
              if (_canLoadMore) return const SizedBox(height: 32);
              if (filtered.isEmpty) return _EmptyView(icon: Icons.inbox_outlined, message: 'No ${_filter.label.toLowerCase()} items yet.');
              return Padding(padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('You\'re all caught up  ✓', style: TextStyle(fontSize: 13, color: Colors.grey[400]))));
            }

            final item    = filtered[itemIdx];
            final d       = item.data;
            final content = d['content'] as String? ?? '';
            final isFb    = item.type == 'facebook';
            final isTweet = item.type == 'twitter';

            if (!isFb && !isTweet) {
              return NewsCard(title: d['title'] as String? ?? '', excerpt: _excerpt(content), fullContent: content,
                date: d['date'] as String? ?? '', type: d['type'] as String? ?? 'news',
                imageUrl: d['image'] as String?, reactions: d['reactions'] as Map<String, dynamic>?);
            }
            if (isTweet) {
              return NewsCard(title: '', excerpt: _excerpt(d['content'] as String? ?? ''), fullContent: d['content'] as String? ?? '',
                date: d['date'] as String? ?? '', type: 'twitter', imageUrl: d['image'] as String?,
                images: (d['images'] as List<dynamic>?)?.map((e) => e as String).toList(),
                reactions: d['reactions'] as Map<String, dynamic>?, postUrl: d['post_url'] as String?,
                author: d['author'] as String?, postId: d['id'] as String?, videoUrl: d['video_url'] as String?);
            }
            final fbId = d['id'] as String? ?? '';
            return NewsCard(
              title: d['title'] as String? ?? '',
              excerpt: content.isNotEmpty ? _excerpt(content) : (d['image'] != null ? '(Image post)' : ''),
              fullContent: content, date: d['date'] as String? ?? '', type: 'facebook',
              subtype: d['subtype'] as String?, imageUrl: d['image'] as String?,
              images: (d['images'] as List<dynamic>?)?.map((e) => e as String).toList(),
              reactions: d['reactions'] as Map<String, dynamic>?,
              postUrl: fbId.isNotEmpty ? 'https://www.facebook.com/$fbId' : null,
              embedUrl: d['embed_url'] as String?, shareUrl: d['share_url'] as String?,
              videoUrl: d['video_url'] as String?, author: d['author'] as String?,
              sharedBy: d['shared_by'] as String?, postId: fbId.isNotEmpty ? fbId : null,
            );
          },
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// ★ Live strip
// ---------------------------------------------------------------------------
class _LiveStrip extends StatefulWidget {
  final List<Map<String, dynamic>> sessions;
  final bool      loading;
  final String    myName;
  final String?   myAvatar;
  final String    myLaravelId;
  final VoidCallback                       onStartLive;
  final void Function(Map<String, dynamic>) onJoinLive;

  const _LiveStrip({
    required this.sessions,
    required this.loading,
    required this.myName,
    required this.myAvatar,
    required this.myLaravelId,
    required this.onStartLive,
    required this.onJoinLive,
  });

  @override
  State<_LiveStrip> createState() => _LiveStripState();
}

class _LiveStripState extends State<_LiveStrip> with SingleTickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  late Animation<double>   _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.55, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 90,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            // ── "Go Live" button ──────────────────────────────────
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: GestureDetector(
                onTap: widget.onStartLive,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Stack(children: [
                    Container(
                      width: 60, height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.red, width: 2.5),
                      ),
                    ),
                    Positioned.fill(child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: CircleAvatar(
                        backgroundColor: const Color(0xFF0A1F6B),
                        backgroundImage: widget.myAvatar != null && widget.myAvatar!.isNotEmpty
                            ? NetworkImage(widget.myAvatar!) : null,
                        child: widget.myAvatar == null || widget.myAvatar!.isEmpty
                            ? Text(widget.myName.isNotEmpty ? widget.myName[0].toUpperCase() : 'M',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                            : null,
                      ),
                    )),
                    Positioned(bottom: 0, right: 0,
                      child: Container(
                        width: 18, height: 18,
                        decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                        child: const Icon(Icons.add, color: Colors.white, size: 12),
                      )),
                  ]),
                  const SizedBox(height: 4),
                  const Text('Go Live', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.red)),
                ]),
              ),
            ),
            // ── Active live sessions ──────────────────────────────
            ...widget.sessions.map((s) {
              final isMe  = s['broadcaster_uid'] == widget.myLaravelId;
              final label = isMe ? 'My Live' : ((s['broadcaster_name'] as String?) ?? 'Live');
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _LiveAvatarItem(
                  session:     s,
                  isMe:        isMe,
                  label:       label,
                  pulseAnim:   _pulseAnim,
                  onTap:       () => widget.onJoinLive(s),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

// Individual live avatar with animated pulsing ring
class _LiveAvatarItem extends StatelessWidget {
  final Map<String, dynamic> session;
  final bool            isMe;
  final String          label;
  final Animation<double> pulseAnim;
  final VoidCallback    onTap;

  const _LiveAvatarItem({
    required this.session,
    required this.isMe,
    required this.label,
    required this.pulseAnim,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor = isMe ? Colors.blue : Colors.red;
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        AnimatedBuilder(
          animation: pulseAnim,
          builder: (_, child) {
            return Stack(
              alignment: Alignment.center,
              children: [
                // Outer pulsing glow ring
                Opacity(
                  opacity: pulseAnim.value,
                  child: Container(
                    width: 66, height: 66,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ringColor.withValues(alpha: 0.45),
                        width: 3,
                      ),
                    ),
                  ),
                ),
                // Inner solid ring
                Container(
                  width: 60, height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: ringColor, width: 2.5),
                  ),
                ),
                // Avatar
                Positioned.fill(child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: CircleAvatar(
                    backgroundColor: const Color(0xFF374151),
                    backgroundImage: (session['broadcaster_avatar'] is String) &&
                            (session['broadcaster_avatar'] as String).isNotEmpty
                        ? NetworkImage(session['broadcaster_avatar'] as String)
                        : null,
                    child: (session['broadcaster_avatar'] is! String ||
                            (session['broadcaster_avatar'] as String).isEmpty)
                        ? Text((label.isNotEmpty ? label[0] : 'L').toUpperCase(),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                        : null,
                  ),
                )),
                // LIVE badge
                Positioned(bottom: 0, left: 0, right: 0,
                  child: Center(child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: ringColor,
                      borderRadius: BorderRadius.circular(3)),
                    child: Text(isMe ? 'YOU' : 'LIVE',
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                  ))),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 62,
          child: Text(label,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500,
                  color: isMe ? Colors.blue : null),
              overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Filter bar
// ---------------------------------------------------------------------------
class _FilterBar extends StatelessWidget {
  final _Filter               selected;
  final ValueChanged<_Filter> onChanged;
  final String                region;
  final int                   count;
  final Map<String, String>   pageNames;
  final String?               pageFilter;
  final ValueChanged<String?> onPageFilter;

  const _FilterBar({required this.selected, required this.onChanged, required this.region,
    required this.count, required this.pageNames, required this.pageFilter, required this.onPageFilter});

  String _shortName(String n) {
    var s = n.replaceAll(RegExp(r'\s*[-|–]\s*.*$'), '').trim();
    if (s.length > 24) s = '${s.substring(0, 22)}…';
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final primary        = Theme.of(context).primaryColor;
    final showPageChips  = pageNames.length > 1 && (selected == _Filter.all || selected == _Filter.facebook);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(region, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12)),
            child: Text('$count', style: TextStyle(fontSize: 12, color: Colors.grey[500]))),
          const SizedBox(width: 8),
          PopupMenuButton<_Filter>(
            initialValue: selected, onSelected: onChanged, offset: const Offset(0, 40),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), elevation: 3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: primary.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(20),
                border: Border.all(color: primary.withValues(alpha: 0.25))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(selected.icon, size: 15, color: primary), const SizedBox(width: 5),
                Text(selected.label, style: TextStyle(fontSize: 13, color: primary, fontWeight: FontWeight.w500)),
                const SizedBox(width: 3),
                Icon(Icons.arrow_drop_down, size: 18, color: primary),
              ]),
            ),
            itemBuilder: (_) => _Filter.values.map((f) {
              final active = f == selected;
              return PopupMenuItem<_Filter>(value: f,
                child: Row(children: [
                  Icon(f.icon, size: 18, color: active ? primary : Colors.grey[500]),
                  const SizedBox(width: 10),
                  Text(f.label, style: TextStyle(fontWeight: active ? FontWeight.w600 : FontWeight.normal, color: active ? primary : null)),
                  if (active) ...[ const Spacer(), Icon(Icons.check_rounded, size: 16, color: primary)],
                ]));
            }).toList(),
          ),
        ]),
        if (showPageChips) ...[
          const SizedBox(height: 10),
          SizedBox(height: 32, child: ListView(scrollDirection: Axis.horizontal, children: [
            _PageChip(label: 'All', selected: pageFilter == null, primary: primary, onTap: () => onPageFilter(null)),
            ...pageNames.entries.map((e) => _PageChip(
              label: _shortName(e.value), selected: pageFilter == e.key, primary: primary,
              onTap: () => onPageFilter(pageFilter == e.key ? null : e.key))),
          ])),
        ],
        const SizedBox(height: 4),
      ]),
    );
  }
}

class _PageChip extends StatelessWidget {
  final String label; final bool selected; final Color primary; final VoidCallback onTap;
  const _PageChip({required this.label, required this.selected, required this.primary, required this.onTap});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: GestureDetector(onTap: onTap,
      child: AnimatedContainer(duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? primary : Colors.white, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? primary : Colors.grey.shade300),
          boxShadow: selected ? [BoxShadow(color: primary.withValues(alpha: 0.2), blurRadius: 4, offset: const Offset(0, 2))] : []),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected ? Colors.white : Colors.grey[700])))));
}

class _ErrorBanner extends StatelessWidget {
  final String message; final VoidCallback onRetry;
  const _ErrorBanner({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(color: const Color(0xFFFFF3CD), border: Border.all(color: const Color(0xFFFFE08A)), borderRadius: BorderRadius.circular(10)),
    child: Row(children: [
      const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFF856404)), const SizedBox(width: 8),
      Expanded(child: Text(message, style: const TextStyle(fontSize: 12, color: Color(0xFF856404)))),
      TextButton(onPressed: onRetry, style: TextButton.styleFrom(foregroundColor: const Color(0xFF856404), padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: const Text('Retry', style: TextStyle(fontSize: 12))),
    ]));
}

class _PagingFailedBanner extends StatelessWidget {
  final VoidCallback onRetry;
  const _PagingFailedBanner({required this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4, bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(color: const Color(0xFFFFF3CD), border: Border.all(color: const Color(0xFFFFE08A)), borderRadius: BorderRadius.circular(10)),
    child: Row(children: [
      const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFF856404)), const SizedBox(width: 8),
      const Expanded(child: Text('Could not load more posts.', style: TextStyle(fontSize: 12, color: Color(0xFF856404)))),
      TextButton(onPressed: onRetry, style: TextButton.styleFrom(foregroundColor: const Color(0xFF856404), padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: const Text('Retry', style: TextStyle(fontSize: 12))),
    ]));
}

class _EmptyView extends StatelessWidget {
  final IconData icon; final String message;
  const _EmptyView({required this.icon, required this.message});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 48, color: Colors.grey.shade300), const SizedBox(height: 12),
      Text(message, style: TextStyle(color: Colors.grey.shade400, fontSize: 14), textAlign: TextAlign.center),
    ])));
}