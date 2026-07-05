import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../tabs/home_tab.dart';
import '../tabs/events_tab.dart';
import '../tabs/polls_tab.dart';
import '../tabs/more_tab.dart';
import '../config.dart';
import 'notifications_screen.dart';
import 'user_profile_screen.dart';
import 'event_calendar_screen.dart';
import '../main.dart' show pendingNotificationTab, tabSwitchNotifier;

class MainScreen extends StatefulWidget {
  final String email;

  const MainScreen({Key? key, required this.email}) : super(key: key);

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex  = 0;
  static const _tabKey = 'last_active_tab';

  // ── Notification refresh triggers ─────────────────────────────────────────
  // Incremented whenever a push notification navigates to that tab so the
  // tab detects the change in didUpdateWidget and auto-fetches fresh data.
  int _homeRefresh   = 0;
  int _eventsRefresh = 0;
  int _pollsRefresh  = 0;
  int _notificationCount = 0;
  String _selectedRegion = 'Johor';

  static const _prefsKey = 'read_notification_ids';

  final List<String> _regions = [
    'Johor', 'Kuala Lumpur', 'Penang', 'Sabah', 'Sarawak', 'Melaka',
    'Negeri Sembilan', 'Pahang', 'Perak', 'Perlis', 'Selangor',
    'Terengganu', 'Kedah', 'Kelantan',
  ];

  /// Converts a region display name to a safe FCM topic name.
  /// Must match the Laravel FcmService logic exactly.
  String _regionToTopic(String region) =>
      'region_${region.toLowerCase().replaceAll(' ', '_')}';

  /// Unsubscribes from the old region topic and subscribes to the new one.
  Future<void> _switchRegionTopic(String oldRegion, String newRegion) async {
    if (!kIsWeb) {
      await FirebaseMessaging.instance.unsubscribeFromTopic(_regionToTopic(oldRegion));
      await FirebaseMessaging.instance.subscribeToTopic(_regionToTopic(newRegion));
    }
  }

  @override
  void initState() {
    super.initState();
    _fetchUnreadCount();

    // Subscribe to the user's current region topic on first launch
    if (!kIsWeb) {
      FirebaseMessaging.instance.subscribeToTopic(_regionToTopic(_selectedRegion));
    }

    // Handle cold-start notification tab (app was killed, user tapped notif)
    if (pendingNotificationTab != null) {
      final tab = pendingNotificationTab!;
      pendingNotificationTab = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (tab == -1) {
          Navigator.push(context, MaterialPageRoute(
            builder: (_) => const NotificationsScreen(),
          ));
        } else {
          setState(() {
            _currentIndex = tab;
            if (tab == 0) _homeRefresh++;
            if (tab == 1) _eventsRefresh++;
            if (tab == 2) _pollsRefresh++;
          });
          _saveTab(tab);
        }
      });
    }

    // Listen for tab switches triggered by background notification taps.
    // ValueNotifier works across the entire widget tree — no bubbling needed.
    tabSwitchNotifier.addListener(_onTabSwitch);
  }

  @override
  void dispose() {
    tabSwitchNotifier.removeListener(_onTabSwitch);
    super.dispose();
  }

  Future<void> _loadSavedTab() async {
    final prefs      = await SharedPreferences.getInstance();
    final savedIndex = prefs.getInt(_tabKey) ?? 0;
    if (mounted) setState(() => _currentIndex = savedIndex);
  }

  Future<void> _saveTab(int index) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_tabKey, index);
  }

  void _onTabSwitch() {
    final tab = tabSwitchNotifier.value;
    if (tab == null || !mounted) return;
    tabSwitchNotifier.value = null; // consume
    setState(() {
      _currentIndex = tab;
      if (tab == 0) _homeRefresh++;
      if (tab == 1) _eventsRefresh++;
      if (tab == 2) _pollsRefresh++;
    });
    _saveTab(tab);
  }

  Future<void> _fetchUnreadCount() async {
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/notifications'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final data = (json['data'] as List<dynamic>? ?? []);
        final prefs = await SharedPreferences.getInstance();
        final readIds = (prefs.getStringList(_prefsKey) ?? []).toSet();
        final unread = data.where((n) => !readIds.contains(n['id'])).length;
        if (mounted) setState(() => _notificationCount = unread);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeTab(region: _selectedRegion, refreshTrigger: _homeRefresh),
      EventsTab(region: _selectedRegion, refreshTrigger: _eventsRefresh),
      PollsTab(region: _selectedRegion, refreshTrigger: _pollsRefresh),
      MoreTab(email: widget.email, region: _selectedRegion),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            Image.network(
              'https://i.imgur.com/RsEnRQw.jpeg',
              height: 32,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return const Text(
                  'e-KITA',
                  style: TextStyle(
                    color: Color(0xFF0A1F6B),
                    fontWeight: FontWeight.bold,
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today, color: Colors.black87),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      EventCalendarScreen(region: _selectedRegion),
                ),
              );
            },
          ),
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.notifications, color: Colors.black87),
                onPressed: () async {
                  final unread = await Navigator.push<int>(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const NotificationsScreen(),
                    ),
                  );
                  if (unread != null) {
                    setState(() => _notificationCount = unread);
                  }
                },
              ),
              if (_notificationCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Color(0xFFCC0001),
                      shape: BoxShape.circle,
                    ),
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(
                      '$_notificationCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => UserProfileScreen(
                    email: widget.email,
                    region: _selectedRegion,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
            ),
            child: DropdownButtonFormField<String>(
              initialValue: _selectedRegion,
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.location_on, size: 20, color: Colors.grey[600]),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.grey.shade400),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.grey.shade400),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.grey.shade400),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              items: _regions.map((region) {
                return DropdownMenuItem(value: region, child: Text(region));
              }).toList(),
              onChanged: (value) {
                final oldRegion = _selectedRegion;
                setState(() => _selectedRegion = value!);
                _switchRegionTopic(oldRegion, value!);
              },
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: screens,
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) { setState(() => _currentIndex = index); _saveTab(index); },
        type: BottomNavigationBarType.fixed,
        selectedItemColor: const Color(0xFF0A1F6B),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.calendar_today), label: 'Events'),
          BottomNavigationBarItem(icon: Icon(Icons.message), label: 'Polls'),
          BottomNavigationBarItem(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}