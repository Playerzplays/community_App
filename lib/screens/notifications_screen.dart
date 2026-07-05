import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({Key? key}) : super(key: key);

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>> _notifications = [];
  Set<String> _readIds = {};
  bool _loading = true;
  String? _error;

  // Key used to persist read notification IDs locally
  static const _prefsKey = 'read_notification_ids';

  @override
  void initState() {
    super.initState();
    _loadAndFetch();
  }

  Future<void> _loadAndFetch() async {
    // Load locally stored read IDs first
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_prefsKey) ?? [];
    _readIds = stored.toSet();
    await _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res =
          await http.get(Uri.parse('$kBaseUrl/api/notifications'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final data = (json['data'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>();
        setState(() {
          _notifications = data;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load notifications.';
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Could not connect to server.';
        _loading = false;
      });
    }
  }

  int get _unreadCount =>
      _notifications.where((n) => !_readIds.contains(n['id'])).length;

  bool _isRead(String id) => _readIds.contains(id);

  Future<void> _markRead(String id) async {
    if (_readIds.contains(id)) return;
    setState(() => _readIds.add(id));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _readIds.toList());
  }

  Future<void> _markAllRead() async {
    final allIds = _notifications.map((n) => n['id'] as String).toSet();
    setState(() => _readIds.addAll(allIds));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _readIds.toList());
  }

  /// Returns relative time string from a Unix timestamp
  String _relativeTime(dynamic ts) {
    if (ts == null) return '';
    final sent = DateTime.fromMillisecondsSinceEpoch((ts as int) * 1000);
    final diff = DateTime.now().difference(sent);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return sent.toString().substring(0, 10); // fallback: YYYY-MM-DD
  }

  // ── Icon style based on type ─────────────────────────────────────
  Map<String, dynamic> _iconStyle(String type) {
    switch (type) {
      case 'emergency':
        return {
          'bg': Colors.red.shade100,
          'color': Colors.red.shade600,
          'icon': Icons.warning_amber_rounded,
          'badge': 'EMERGENCY',
          'badgeBg': const Color(0xFFCC0001),
        };
      case 'success':
        return {
          'bg': Colors.green.shade100,
          'color': Colors.green.shade600,
          'icon': Icons.check_circle_outline,
          'badge': 'SUCCESS',
          'badgeBg': const Color(0xFF16A34A),
        };
      default: // info
        return {
          'bg': Colors.blue.shade100,
          'color': Colors.blue.shade600,
          'icon': Icons.info_outline,
          'badge': 'INFO',
          'badgeBg': const Color(0xFF0A1F6B),
        };
    }
  }

  void _openNotification(Map<String, dynamic> notif) {
    _markRead(notif['id'] as String);
    _showDetailDialog(notif);
  }

  void _showDetailDialog(Map<String, dynamic> notif) {
    final type = notif['type'] as String? ?? 'info';
    final style = _iconStyle(type);
    final imageUrl = notif['image_url'] as String?;
    final region = notif['region'] as String? ?? '';

    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16)),
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ──────────────────────────────────────
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 48, 12),
                  child: Text(
                    sanitizeText(notif['title'] as String?),
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        height: 1.3),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ),
              ],
            ),
            // ── Body ────────────────────────────────────────
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Image (if any)
                    if (imageUrl != null && imageUrl.isNotEmpty)
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            imageUrl,
                            width: double.infinity,
                            height: 200,
                            fit: BoxFit.cover,
                            errorBuilder: (c, e, s) => const SizedBox(),
                          ),
                        ),
                      ),
                    Padding(
                      padding:
                          const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Type badge + time row
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: style['badgeBg'] as Color,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  style['badge'] as String,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _relativeTime(notif['sent_at_ts']),
                                style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey[500]),
                              ),
                            ],
                          ),
                          // Region badge (if set)
                          if (region.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(Icons.location_on_outlined,
                                    size: 14,
                                    color: Colors.purple.shade400),
                                const SizedBox(width: 4),
                                Text(
                                  region,
                                  style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.purple.shade400),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 16),
                          // Full message
                          Text(
                            sanitizeText(notif['message'] as String?),
                            style: TextStyle(
                                fontSize: 15,
                                height: 1.6,
                                color: Colors.grey[700]),
                          ),
                          const SizedBox(height: 20),
                          // Sent at
                          Text(
                            'Sent: ${notif['sent_at'] ?? ''}',
                            style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[400]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) Navigator.pop(context, _unreadCount);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Notifications',
              style: TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold)),
          iconTheme: const IconThemeData(color: Colors.white),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context, _unreadCount),
          ),
          actions: [
            if (_unreadCount > 0)
              TextButton(
                onPressed: _markAllRead,
                child: const Text(
                  'Mark all read',
                  style: TextStyle(
                      color: Colors.white70, fontSize: 13),
                ),
              ),
          ],
          flexibleSpace: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
              ),
            ),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.cloud_off,
                              size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(_error!,
                              style:
                                  TextStyle(color: Colors.grey.shade600),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: _loadAndFetch,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _notifications.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.notifications_none,
                                size: 56, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            Text(
                              'No notifications yet',
                              style: TextStyle(
                                  fontSize: 16,
                                  color: Colors.grey.shade500,
                                  fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Notifications from your representative\nwill appear here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade400),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _fetchNotifications,
                        child: ListView.builder(
                          itemCount: _notifications.length,
                          itemBuilder: (context, index) {
                            final notif = _notifications[index];
                            final id = notif['id'] as String;
                            final type =
                                notif['type'] as String? ?? 'info';
                            final isRead = _isRead(id);
                            final style = _iconStyle(type);
                            final region =
                                notif['region'] as String? ?? '';

                            return Material(
                              color: isRead
                                  ? Colors.white
                                  : const Color(0xFFF0F6FF),
                              child: InkWell(
                                onTap: () => _openNotification(notif),
                                splashColor: const Color(0xFFBFD3FF),
                                highlightColor:
                                    const Color(0xFFFDF3D9),
                                child: Column(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // Icon
                                          Container(
                                            padding:
                                                const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: style['bg'] as Color,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              style['icon'] as IconData,
                                              color:
                                                  style['color'] as Color,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          // Text
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment
                                                      .start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        sanitizeText(notif['title'] as String?),
                                                        style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              isRead
                                                                  ? FontWeight
                                                                      .w500
                                                                  : FontWeight
                                                                      .w700,
                                                          color: Colors
                                                              .black87,
                                                        ),
                                                      ),
                                                    ),
                                                    // Unread dot
                                                    if (!isRead)
                                                      Container(
                                                        width: 9,
                                                        height: 9,
                                                        decoration:
                                                            const BoxDecoration(
                                                          color: Color(
                                                              0xFF0A1F6B),
                                                          shape: BoxShape
                                                              .circle,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  sanitizeText(notif['message'] as String?),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontSize: 14,
                                                      color:
                                                          Colors.grey[600],
                                                      height: 1.4),
                                                ),
                                                const SizedBox(height: 4),
                                                Row(
                                                  children: [
                                                    Text(
                                                      _relativeTime(notif[
                                                          'sent_at_ts']),
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          color: Colors
                                                              .grey[400]),
                                                    ),
                                                    if (region.isNotEmpty) ...[
                                                      Text(
                                                        '  ·  ',
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: Colors
                                                                .grey[400]),
                                                      ),
                                                      Icon(
                                                          Icons
                                                              .location_on_outlined,
                                                          size: 12,
                                                          color: Colors.purple
                                                              .shade300),
                                                      const SizedBox(
                                                          width: 2),
                                                      Text(
                                                        region,
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: Colors
                                                                .purple
                                                                .shade300),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Icon(Icons.chevron_right,
                                              size: 20,
                                              color: Colors.grey[400]),
                                        ],
                                      ),
                                    ),
                                    Divider(
                                        height: 1,
                                        color: Colors.grey[200]),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
      ),
    );
  }
}