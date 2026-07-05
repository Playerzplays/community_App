import 'dart:async';
import 'package:flutter/material.dart';
import 'toast_notification.dart';

class EventCard extends StatefulWidget {
  final String title;
  final String date;
  final String time;
  final String location;
  final int attendees;
  final String? imageUrl;
  final bool isAttending;
  final String description;
  final ValueChanged<bool>? onAttendanceToggle; // true = attend, false = unattend

  const EventCard({
    Key? key,
    required this.title,
    required this.date,
    required this.time,
    required this.location,
    required this.attendees,
    this.imageUrl,
    this.isAttending = false,
    this.description = '',
    this.onAttendanceToggle,
  }) : super(key: key);

  @override
  State<EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<EventCard> {
  bool _hovered = false;

  void _showDetailDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          bool attending = widget.isAttending;
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return Dialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 20, 48, 12),
                            child: Text(
                              widget.title,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, height: 1.3),
                            ),
                          ),
                          Positioned(
                            top: 8, right: 8,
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
                              if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.network(
                                      widget.imageUrl!,
                                      width: double.infinity,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _CountdownText(
                                      targetTime: _eventDateTimeFrom(widget.date, widget.time),
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF0A1F6B)),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(children: [
                                      Icon(Icons.calendar_today, size: 16, color: Colors.grey[600]),
                                      const SizedBox(width: 10),
                                      Text('${widget.date} at ${widget.time}', style: TextStyle(fontSize: 15, color: Colors.grey[700])),
                                    ]),
                                    const SizedBox(height: 10),
                                    Row(children: [
                                      Icon(Icons.location_on, size: 16, color: Colors.grey[600]),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(widget.location, style: TextStyle(fontSize: 15, color: Colors.grey[700]))),
                                    ]),
                                    const SizedBox(height: 10),
                                    Row(children: [
                                      Icon(Icons.people, size: 16, color: Colors.grey[600]),
                                      const SizedBox(width: 10),
                                      Text('${widget.attendees} attendees', style: TextStyle(fontSize: 15, color: Colors.grey[700])),
                                    ]),
                                    if (widget.description.isNotEmpty) ...[
                                      const SizedBox(height: 20),
                                      const Text('Description', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 8),
                                      Text(widget.description, style: TextStyle(fontSize: 15, height: 1.6, color: Colors.grey[700])),
                                    ],
                                    const SizedBox(height: 24),
                                    SizedBox(
                                      width: double.infinity,
                                      child: attending
                                          ? OutlinedButton.icon(
                                              onPressed: () {
                                                setDialogState(() => attending = false);
                                                if (widget.onAttendanceToggle != null) widget.onAttendanceToggle!(false);
                                                ToastNotification.show(context, message: 'Removed from your schedule', isSuccess: false);
                                              },
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(vertical: 14),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              icon: const Icon(Icons.check, size: 20),
                                              label: const Text('Attending', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                            )
                                          : ElevatedButton(
                                              onPressed: () {
                                                setDialogState(() => attending = true);
                                                if (widget.onAttendanceToggle != null) widget.onAttendanceToggle!(true);
                                                ToastNotification.show(context, message: 'You\'re now attending "${widget.title}"', isSuccess: true);
                                              },
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: const Color(0xFF0A1F6B),
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(vertical: 14),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                elevation: 0,
                                              ),
                                              child: const Text('Attend Event', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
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
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: _hovered
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.09), blurRadius: 14, offset: const Offset(0, 4))]
              : [],
        ),
        child: Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          color: _hovered ? const Color(0xFFFAF8F3) : Colors.white,
          child: InkWell(
            hoverColor: Colors.transparent,
            onTap: () => _showDetailDialog(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                  Image.network(
                    widget.imageUrl!,
                    width: double.infinity,
                    height: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, height: 1.3), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1F6B).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _CountdownText(
                          targetTime: _eventDateTimeFrom(widget.date, widget.time),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0A1F6B)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Icon(Icons.calendar_today, size: 16, color: Colors.grey[600]),
                        const SizedBox(width: 8),
                        Text('${widget.date} • ${widget.time}', style: TextStyle(fontSize: 14, color: Colors.grey[700])),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Icon(Icons.location_on, size: 16, color: Colors.grey[600]),
                        const SizedBox(width: 8),
                        Expanded(child: Text(widget.location, style: TextStyle(fontSize: 14, color: Colors.grey[700]), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Icon(Icons.people, size: 16, color: Colors.grey[600]),
                        const SizedBox(width: 8),
                        Text('${widget.attendees} attending', style: TextStyle(fontSize: 14, color: Colors.grey[700])),
                      ]),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: widget.isAttending
                            ? OutlinedButton.icon(
                                onPressed: () => widget.onAttendanceToggle?.call(false),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.check, size: 20),
                                label: const Text('Attending', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              )
                            : ElevatedButton(
                                onPressed: () => widget.onAttendanceToggle?.call(true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0A1F6B),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  elevation: 0,
                                ),
                                child: const Text('Attend Event', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Parse "Mar 18, 2026" → DateTime. Returns null if it doesn't match.
DateTime? _parseEventDate(String dateStr) {
  const monthMap = {
    'Jan': 1, 'Feb': 2,  'Mar': 3,  'Apr': 4,
    'May': 5, 'Jun': 6,  'Jul': 7,  'Aug': 8,
    'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };
  final parts = dateStr.replaceAll(',', '').split(' ');
  if (parts.length < 3) return null;
  final month = monthMap[parts[0]];
  final day = int.tryParse(parts[1]);
  final year = int.tryParse(parts[2]);
  if (month == null || day == null || year == null) return null;
  return DateTime.utc(year, month, day);
}

/// Combine a "Mar 18, 2026" date string with a "6:20 PM" / "18:20" time
/// string into a single DateTime. Falls back to midnight on that date (or
/// now, if the date itself can't be parsed) if parsing fails.
DateTime _eventDateTimeFrom(String dateStr, String timeStr) {
  final date = _parseEventDate(dateStr) ?? DateTime.now();
  final trimmed = timeStr.trim();
  if (trimmed.isEmpty) return date;

  final match = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?$').firstMatch(trimmed);
  if (match == null) return date;

  int hour = int.tryParse(match.group(1) ?? '') ?? 0;
  final minute = int.tryParse(match.group(2) ?? '') ?? 0;
  final meridiem = match.group(3)?.toUpperCase();

  if (meridiem == 'PM' && hour != 12) hour += 12;
  if (meridiem == 'AM' && hour == 12) hour = 0;

  return DateTime(date.year, date.month, date.day, hour, minute);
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