import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../widgets/event_card.dart';
import '../widgets/toast_notification.dart';
import '../services/history_service.dart';

class EventsTab extends StatefulWidget {
  final String region;
  final int    refreshTrigger;

  const EventsTab({Key? key, required this.region, this.refreshTrigger = 0}) : super(key: key);

  @override
  State<EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<EventsTab> {
  List<dynamic> _events = [];
  bool _loading = true;
  String? _error;
  Set<String> _attendingEvents = {};

  // ── Search ────────────────────────────────────────────────────────────────
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadAttendingIds().then((_) => _fetchEvents());
  }

  @override
  void didUpdateWidget(EventsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.region != widget.region) {
      _fetchEvents();
    }
    // Notification tapped → refresh trigger incremented → auto-reload
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      _fetchEvents();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAttendingIds() async {
    final ids = await HistoryService.getAttendingEventIds();
    if (mounted) setState(() => _attendingEvents = ids);
  }

  Future<void> _fetchEvents() async {
    setState(() {
      _loading = true;
      _error   = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/events'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final all  = (json['data'] as List<dynamic>? ?? []);
        final filtered = all.where((e) {
          final r = (e['region'] as String? ?? '').trim().toLowerCase();
          return r.isEmpty || r == widget.region.toLowerCase();
        }).toList();
        setState(() {
          _events  = filtered;
          _loading = false;
        });
      } else {
        setState(() {
          _error   = 'Failed to load events.';
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error   = 'Could not connect to server.';
        _loading = false;
      });
    }
  }

  Future<void> _toggleAttendance(
    String eventId,
    String eventTitle,
    String eventRegion,
    String eventDate,
    bool shouldAttend,
  ) async {
    setState(() {
      if (shouldAttend) {
        _attendingEvents.add(eventId);
      } else {
        _attendingEvents.remove(eventId);
      }
      final idx = _events.indexWhere((e) => e['id'] == eventId);
      if (idx != -1) {
        final current = (_events[idx]['attendees'] as num?)?.toInt() ?? 0;
        _events[idx] = Map<String, dynamic>.from(_events[idx])
          ..['attendees'] = shouldAttend
              ? current + 1
              : (current - 1).clamp(0, 99999);
      }
    });

    try {
      final endpoint = shouldAttend ? 'attend' : 'unattend';
      await http.post(Uri.parse('$kBaseUrl/api/events/$eventId/$endpoint'));
    } catch (_) {}

    if (shouldAttend) {
      await HistoryService.addAttendedEvent(
        id:     eventId,
        title:  eventTitle,
        region: eventRegion,
        date:   eventDate,
      );
      if (mounted) {
        ToastNotification.show(
          context,
          message: 'You\'re now attending "$eventTitle"',
          isSuccess: true,
        );
      }
    } else {
      await HistoryService.removeAttendedEvent(eventId);
      if (mounted) {
        ToastNotification.show(
          context,
          message: 'Removed from your schedule',
          isSuccess: false,
        );
      }
    }
  }

  // ── Filtered list ─────────────────────────────────────────────────────────
  List<dynamic> get _filtered {
    if (_searchQuery.isEmpty) return _events;
    final q = _searchQuery.toLowerCase();
    return _events.where((e) {
      final title    = (e['title']       as String? ?? '').toLowerCase();
      final desc     = (e['description'] as String? ?? '').toLowerCase();
      final location = (e['location']    as String? ?? '').toLowerCase();
      final date     = (e['date']        as String? ?? '').toLowerCase();
      return title.contains(q) ||
             desc.contains(q) ||
             location.contains(q) ||
             date.contains(q);
    }).toList();
  }

  // ── Search bar widget ─────────────────────────────────────────────────────
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: _searchController,
        onChanged: (val) => setState(() => _searchQuery = val.trim()),
        decoration: InputDecoration(
          hintText: 'Search events...',
          hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade400),
          prefixIcon: Icon(Icons.search_rounded,
              color: Colors.grey.shade400, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: Colors.grey),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: Colors.grey.shade100,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.cloud_off, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Colors.grey.shade600),
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                  onPressed: _fetchEvents, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final filtered = _filtered;

    return RefreshIndicator(
      onRefresh: _fetchEvents,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Header row ───────────────────────────────────────────────────
          Row(
            children: [
              const Text(
                'Upcoming Events',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              // Result count badge shown only while searching
              if (_searchQuery.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${filtered.length}',
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // ── Search bar ───────────────────────────────────────────────────
          _buildSearchBar(),

          // ── Results ──────────────────────────────────────────────────────
          if (_events.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.event_busy,
                        size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    Text(
                      'No upcoming events for ${widget.region} yet.',
                      style: TextStyle(color: Colors.grey.shade500),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else if (filtered.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded,
                        size: 48, color: Colors.grey.shade300),
                    const SizedBox(height: 12),
                    Text(
                      'No events matching "$_searchQuery"',
                      style: TextStyle(color: Colors.grey.shade500),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            ...filtered.map((e) {
              final id        = e['id'] as String;
              final title     = e['title']  as String? ?? '';
              final region    = e['region'] as String? ?? '';
              final date      = e['date']   as String? ?? '';
              final attendees = e['attendees'];
              return EventCard(
                title:      title,
                date:       date,
                time:       e['time']     as String? ?? '',
                location:   e['location'] as String? ?? '',
                attendees:  attendees is int
                    ? attendees
                    : int.tryParse(attendees.toString()) ?? 0,
                imageUrl:   e['image'] as String?,
                isAttending: _attendingEvents.contains(id),
                description: e['description'] as String? ?? '',
                onAttendanceToggle: (shouldAttend) =>
                    _toggleAttendance(id, title, region, date, shouldAttend),
              );
            }),
        ],
      ),
    );
  }
}