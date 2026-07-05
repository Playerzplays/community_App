import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:table_calendar/table_calendar.dart';
import '../config.dart';
import '../widgets/toast_notification.dart';

class EventCalendarScreen extends StatefulWidget {
  const EventCalendarScreen({Key? key, required this.region}) : super(key: key);
  final String region;

  @override
  State<EventCalendarScreen> createState() => _EventCalendarScreenState();
}

class _EventCalendarScreenState extends State<EventCalendarScreen> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  int _filterIndex = 0; // 0 = This Week, 1 = This Month, 2 = All
  final Set<String> _attendingEvents = {};

  List<Map<String, dynamic>> _allEvents = [];
  bool _loading = true;
  String? _error;

  final List<String> _filterLabels = ['This Week', 'This Month', 'All'];

  @override
  void initState() {
    super.initState();
    _selectedDay = _focusedDay;
    _fetchEvents();
  }

  Future<void> _fetchEvents() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/events'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final raw = (json['data'] as List<dynamic>? ?? []);
        final parsed = raw
            .map((e) => _parseEvent(e as Map<String, dynamic>))
            .where((e) => e != null)
            .cast<Map<String, dynamic>>()
            .where((e) {
              final r = (e['region'] as String? ?? '').trim().toLowerCase();
              return r.isEmpty || r == widget.region.toLowerCase();
            })
            .toList();
        setState(() {
          _allEvents = parsed;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load events.';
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

  /// Parse API event map and add a DateTime 'dateObj' field for the calendar.
  /// API date format: "Mar 18, 2026"
  Map<String, dynamic>? _parseEvent(Map<String, dynamic> e) {
    try {
      final dateStr = e['date'] as String? ?? '';
      final dateObj = _parseDate(dateStr);
      if (dateObj == null) return null;
      return {...e, 'dateObj': dateObj};
    } catch (_) {
      return null;
    }
  }

  /// Parse "Mar 18, 2026" → DateTime
  DateTime? _parseDate(String dateStr) {
    const monthMap = {
      'Jan': 1, 'Feb': 2,  'Mar': 3,  'Apr': 4,
      'May': 5, 'Jun': 6,  'Jul': 7,  'Aug': 8,
      'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
    };
    // Expected: "Mar 18, 2026"
    final parts = dateStr.replaceAll(',', '').split(' ');
    if (parts.length < 3) return null;
    final month = monthMap[parts[0]];
    final day = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (month == null || day == null || year == null) return null;
    return DateTime.utc(year, month, day);
  }

  /// Combine an event's date with its "time" string (e.g. "6:20 PM", "18:20")
  /// into a single DateTime. Falls back to midnight on that date if the time
  /// string can't be parsed.
  DateTime _eventDateTime(Map<String, dynamic> event) {
    final date = event['dateObj'] as DateTime;
    final timeStr = (event['time'] as String? ?? '').trim();
    if (timeStr.isEmpty) return date;

    final match = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?$')
        .firstMatch(timeStr);
    if (match == null) return date;

    int hour = int.tryParse(match.group(1) ?? '') ?? 0;
    final minute = int.tryParse(match.group(2) ?? '') ?? 0;
    final meridiem = match.group(3)?.toUpperCase();

    if (meridiem == 'PM' && hour != 12) hour += 12;
    if (meridiem == 'AM' && hour == 12) hour = 0;

    return DateTime(date.year, date.month, date.day, hour, minute);
  }

  List<Map<String, dynamic>> _getEventsForDay(DateTime day) {
    return _allEvents.where((e) {
      final d = e['dateObj'] as DateTime;
      return d.year == day.year && d.month == day.month && d.day == day.day;
    }).toList();
  }

  List<Map<String, dynamic>> _getFilteredEvents() {
    final now = DateTime.now();
    switch (_filterIndex) {
      case 0: // This Week
        final startOfWeek =
            now.subtract(Duration(days: now.weekday % 7));
        final endOfWeek = startOfWeek.add(const Duration(days: 6));
        return _allEvents.where((e) {
          final d = e['dateObj'] as DateTime;
          return !d.isBefore(DateTime(
                  startOfWeek.year, startOfWeek.month, startOfWeek.day)) &&
              !d.isAfter(DateTime(
                  endOfWeek.year, endOfWeek.month, endOfWeek.day, 23, 59));
        }).toList();
      case 1: // This Month
        return _allEvents.where((e) {
          final d = e['dateObj'] as DateTime;
          return d.year == now.year && d.month == now.month;
        }).toList();
      case 2: // All
      default:
        return List.from(_allEvents)
          ..sort((a, b) => (a['dateObj'] as DateTime)
              .compareTo(b['dateObj'] as DateTime));
    }
  }

  String _formatSelectedDay(DateTime day) {
    const months = [
      '', 'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    return '${months[day.month]} ${day.day}, ${day.year}';
  }

  @override
  Widget build(BuildContext context) {
    final selectedDayEvents =
        _getEventsForDay(_selectedDay ?? _focusedDay);
    final filteredEvents = _getFilteredEvents();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Event Calendar',
          style: TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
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
                          onPressed: _fetchEvents,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    // ── Calendar ───────────────────────────────
                    Card(
                      margin: const EdgeInsets.all(8),
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: TableCalendar(
                        firstDay: DateTime.utc(2024, 1, 1),
                        lastDay: DateTime.utc(
                            DateTime.now().year + 2, 12, 31),
                        focusedDay: _focusedDay,
                        calendarFormat: _calendarFormat,
                        selectedDayPredicate: (day) =>
                            isSameDay(_selectedDay, day),
                        eventLoader: (day) => _getEventsForDay(day),
                        onDaySelected: (selectedDay, focusedDay) {
                          setState(() {
                            _selectedDay = selectedDay;
                            _focusedDay = focusedDay;
                          });
                        },
                        onFormatChanged: (format) {
                          if (_calendarFormat != format) {
                            setState(() => _calendarFormat = format);
                          }
                        },
                        onPageChanged: (focusedDay) {
                          _focusedDay = focusedDay;
                        },
                        calendarStyle: CalendarStyle(
                          todayDecoration: BoxDecoration(
                            color: Colors.blue.shade300,
                            shape: BoxShape.circle,
                          ),
                          selectedDecoration: const BoxDecoration(
                            color: Color(0xFF0A1F6B),
                            shape: BoxShape.circle,
                          ),
                          markerDecoration: const BoxDecoration(
                            color: Color(0xFFCC0001),
                            shape: BoxShape.circle,
                          ),
                          markersMaxCount: 1,
                          outsideDaysVisible: false,
                        ),
                        headerStyle: HeaderStyle(
                          formatButtonVisible: true,
                          titleCentered: true,
                          formatButtonShowsNext: false,
                          formatButtonDecoration: BoxDecoration(
                            color: const Color(0xFF0A1F6B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          formatButtonTextStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),

                    // ── Selected day label ──────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Text(
                        selectedDayEvents.isEmpty
                            ? 'No events scheduled for ${_formatSelectedDay(_selectedDay ?? _focusedDay)}'
                            : '${selectedDayEvents.length} event${selectedDayEvents.length > 1 ? 's' : ''} on ${_formatSelectedDay(_selectedDay ?? _focusedDay)}',
                        style: TextStyle(
                            fontSize: 13, color: Colors.grey[600]),
                        textAlign: TextAlign.center,
                      ),
                    ),

                    // ── Filter tabs ─────────────────────────────
                    Padding(
                      padding:
                          const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Row(
                        children: List.generate(
                            _filterLabels.length, (i) {
                          final isSelected = _filterIndex == i;
                          return Expanded(
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _filterIndex = i),
                              child: AnimatedContainer(
                                duration:
                                    const Duration(milliseconds: 200),
                                margin: EdgeInsets.only(
                                  left: i == 0 ? 0 : 4,
                                  right: i == _filterLabels.length - 1
                                      ? 0
                                      : 4,
                                ),
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? Colors.black87
                                      : Colors.white,
                                  borderRadius:
                                      BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSelected
                                        ? Colors.black87
                                        : Colors.grey.shade300,
                                  ),
                                ),
                                child: Text(
                                  _filterLabels[i],
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),

                    const SizedBox(height: 4),

                    // ── Event list ──────────────────────────────
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _fetchEvents,
                        child: filteredEvents.isEmpty
                            ? _buildEmptyState()
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                    12, 8, 12, 16),
                                itemCount: filteredEvents.length,
                                itemBuilder: (context, index) =>
                                    _buildEventCard(
                                        filteredEvents[index]),
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildEmptyState() {
    final labels = ['This Week', 'This Month', ''];
    return ListView(
      children: [
        SizedBox(
          height: 200,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.event_busy,
                    size: 56, color: Colors.grey[300]),
                const SizedBox(height: 12),
                Text(
                  _filterIndex == 2
                      ? 'No Events Found'
                      : 'No Events ${labels[_filterIndex]}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEventCard(Map<String, dynamic> event) {
    final date = event['dateObj'] as DateTime;
    const months = [
      '',
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];

    final id = event['id'] as String? ?? event['title'] as String;
    final title = event['title'] as String? ?? '';
    final isAttending = _attendingEvents.contains(id);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showEventDetail(event),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Date badge
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDF3D9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Text(
                      months[date.month],
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF0A1F6B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${date.day}',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0A1F6B),
                        height: 1.1,
                      ),
                    ),
                    Text(
                      '${date.year}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF0A1F6B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Event details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1F6B).withOpacity(0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: _CountdownText(
                        targetTime: _eventDateTime(event),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0A1F6B),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.access_time,
                            size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Text(
                          event['time'] as String? ?? '',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey[600]),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on,
                            size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            event['location'] as String? ?? '',
                            style: TextStyle(
                                fontSize: 13, color: Colors.grey[600]),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.people,
                            size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Text(
                          '${event['attendees'] ?? 0} attending',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey[600]),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: isAttending
                          ? OutlinedButton.icon(
                              onPressed: () {
                                setState(
                                    () => _attendingEvents.remove(id));
                                ToastNotification.show(context,
                                    message: 'Removed from your schedule',
                                    isSuccess: false);
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: const Icon(Icons.check, size: 20),
                              label: const Text('Attending',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                            )
                          : ElevatedButton(
                              onPressed: () {
                                setState(() => _attendingEvents.add(id));
                                ToastNotification.show(context,
                                    message:
                                        'You\'re now attending "$title"',
                                    isSuccess: true);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    const Color(0xFF0A1F6B),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                elevation: 0,
                              ),
                              child: const Text('Attend Event',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEventDetail(Map<String, dynamic> event) {
    final id = event['id'] as String? ?? event['title'] as String;
    final title = event['title'] as String? ?? '';
    final date = event['dateObj'] as DateTime;
    final imageUrl = event['image'] as String? ?? '';
    final description = event['description'] as String? ?? '';
    const monthsFull = [
      '', 'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    final dateStr =
        '${monthsFull[date.month]} ${date.day}, ${date.year}';

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          bool attending = _attendingEvents.contains(id);
          return Dialog(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            insetPadding: const EdgeInsets.symmetric(
                horizontal: 20, vertical: 40),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            20, 20, 48, 12),
                        child: Text(
                          title,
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
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (imageUrl.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  imageUrl,
                                  width: double.infinity,
                                  height: 220,
                                  fit: BoxFit.cover,
                                  errorBuilder: (ctx, e, st) =>
                                      Container(
                                    height: 220,
                                    color: Colors.grey[200],
                                    child: const Icon(Icons.event,
                                        size: 50, color: Colors.grey),
                                  ),
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                _CountdownText(
                                  targetTime: _eventDateTime(event),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0A1F6B),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(children: [
                                  Icon(Icons.calendar_today,
                                      size: 16, color: Colors.grey[600]),
                                  const SizedBox(width: 10),
                                  Text(
                                      '$dateStr at ${event['time'] ?? ''}',
                                      style: TextStyle(
                                          fontSize: 15,
                                          color: Colors.grey[700])),
                                ]),
                                const SizedBox(height: 10),
                                Row(children: [
                                  Icon(Icons.location_on,
                                      size: 16, color: Colors.grey[600]),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(
                                          event['location'] as String? ??
                                              '',
                                          style: TextStyle(
                                              fontSize: 15,
                                              color: Colors.grey[700]))),
                                ]),
                                const SizedBox(height: 10),
                                Row(children: [
                                  Icon(Icons.people,
                                      size: 16, color: Colors.grey[600]),
                                  const SizedBox(width: 10),
                                  Text(
                                      '${event['attendees'] ?? 0} attendees',
                                      style: TextStyle(
                                          fontSize: 15,
                                          color: Colors.grey[700])),
                                ]),
                                if (description.isNotEmpty) ...[
                                  const SizedBox(height: 20),
                                  const Text('Description',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 8),
                                  Text(description,
                                      style: TextStyle(
                                          fontSize: 15,
                                          height: 1.6,
                                          color: Colors.grey[700])),
                                ],
                                const SizedBox(height: 24),
                                SizedBox(
                                  width: double.infinity,
                                  child: attending
                                      ? OutlinedButton.icon(
                                          onPressed: () {
                                            setState(() => _attendingEvents
                                                .remove(id));
                                            setDialogState(
                                                () => attending = false);
                                            ToastNotification.show(
                                                context,
                                                message:
                                                    'Removed from your schedule',
                                                isSuccess: false);
                                          },
                                          style: OutlinedButton.styleFrom(
                                            padding:
                                                const EdgeInsets.symmetric(
                                                    vertical: 14),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        8)),
                                          ),
                                          icon: const Icon(Icons.check,
                                              size: 20),
                                          label: const Text('Attending',
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight:
                                                      FontWeight.w600)),
                                        )
                                      : ElevatedButton(
                                          onPressed: () {
                                            setState(() =>
                                                _attendingEvents.add(id));
                                            setDialogState(
                                                () => attending = true);
                                            ToastNotification.show(
                                                context,
                                                message:
                                                    'You\'re now attending "$title"',
                                                isSuccess: true);
                                          },
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF0A1F6B),
                                            foregroundColor: Colors.white,
                                            padding:
                                                const EdgeInsets.symmetric(
                                                    vertical: 14),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        8)),
                                            elevation: 0,
                                          ),
                                          child: const Text('Attend Event',
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight:
                                                      FontWeight.w600)),
                                        ),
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
        },
      ),
    );
  }
}

/// Formats the time remaining until [target] as "Starts in Xd Xh Xm Xs"
/// (omitting leading zero units), or an ended/now message if it has passed.
String _formatCountdown(DateTime target) {
  final now = DateTime.now();
  final diff = target.difference(now);

  if (diff.isNegative) {
    final since = -diff;
    if (since.inHours < 6) return 'Happening now / just ended';
    return 'Event ended';
  }

  final days = diff.inDays;
  final hours = diff.inHours % 24;
  final minutes = diff.inMinutes % 60;
  final seconds = diff.inSeconds % 60;

  if (days > 0) {
    return 'Starts in ${days}d ${hours}h ${minutes}m ${seconds}s';
  } else if (hours > 0) {
    return 'Starts in ${hours}h ${minutes}m ${seconds}s';
  } else if (minutes > 0) {
    return 'Starts in ${minutes}m ${seconds}s';
  } else if (seconds > 0) {
    return 'Starts in ${seconds}s';
  } else {
    return 'Starting now';
  }
}

/// Live-ticking text showing "Starts in Xd Xh Xm Xs" until [targetTime].
/// Updates once per second while mounted; stops cleanly when removed from
/// the tree (e.g. card scrolled away, or dialog closed).
class _CountdownText extends StatefulWidget {
  const _CountdownText({required this.targetTime, this.style});
  final DateTime targetTime;
  final TextStyle? style;

  @override
  State<_CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<_CountdownText> {
  Timer? _timer;
  late String _label;

  @override
  void initState() {
    super.initState();
    _label = _formatCountdown(widget.targetTime);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _label = _formatCountdown(widget.targetTime));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(_label, style: widget.style);
  }
}