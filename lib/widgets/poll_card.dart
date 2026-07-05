import 'dart:async';
import 'package:flutter/material.dart';

class PollCard extends StatefulWidget {
  final String id;
  final String title;
  final String question;
  final String type;
  final String status;   // 'active' or 'closed'
  final int totalVotes;
  final bool hasVoted;
  final String endDate;
  final VoidCallback onTap;

  const PollCard({
    Key? key,
    required this.id,
    required this.title,
    required this.question,
    required this.type,
    required this.status,
    required this.totalVotes,
    required this.hasVoted,
    required this.endDate,
    required this.onTap,
  }) : super(key: key);

  @override
  State<PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<PollCard> {
  bool _hovered = false;

  bool get _isActive => widget.status == 'active';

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
          boxShadow: _hovered && _isActive
              ? [BoxShadow(
                  color: Colors.black.withValues(alpha: 0.09),
                  blurRadius: 14,
                  offset: const Offset(0, 4))]
              : [],
        ),
        child: Card(
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          color: _isActive
              ? (_hovered ? const Color(0xFFF1F5FF) : Colors.white)
              : const Color(0xFFFAF8F3),
          child: InkWell(
            onTap: _isActive ? widget.onTap : null,
            borderRadius: BorderRadius.circular(12),
            hoverColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title + chevron
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: widget.title.isNotEmpty
                            ? Text(
                                widget.title,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  height: 1.3,
                                  color: _isActive ? Colors.black : Colors.grey.shade500,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      Icon(Icons.chevron_right,
                          color: _isActive ? Colors.grey[400] : Colors.grey[300],
                          size: 24),
                    ],
                  ),
                  // Status + type badges
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _isActive
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _isActive ? 'active' : 'expired',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(widget.type,
                            style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                      ),
                      if (widget.hasVoted) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD1FAE5),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle, size: 13, color: Color(0xFF059669)),
                              SizedBox(width: 4),
                              Text('Voted',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF059669),
                                      fontWeight: FontWeight.w500)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  // Countdown to close (active polls only)
                  if (_isActive) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1F6B).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: _PollCountdownText(
                        endDate: widget.endDate,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0A1F6B)),
                      ),
                    ),
                  ],
                  // Question
                  const SizedBox(height: 12),
                  Text('QUESTION',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[400],
                          letterSpacing: 0.8)),
                  const SizedBox(height: 4),
                  Text(
                    widget.question,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _isActive ? Colors.black87 : Colors.grey.shade500,
                        height: 1.4),
                  ),
                  // Footer
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.how_to_vote_outlined, size: 14, color: Colors.grey[500]),
                      const SizedBox(width: 4),
                      Text('${widget.totalVotes} total votes',
                          style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                      Text('  ·  ', style: TextStyle(color: Colors.grey[400])),
                      Icon(Icons.calendar_today_outlined, size: 13, color: Colors.grey[500]),
                      const SizedBox(width: 4),
                      Text(
                        _isActive ? 'Ends ${widget.endDate}' : 'Ended ${widget.endDate}',
                        style: TextStyle(
                            fontSize: 13,
                            color: _isActive ? Colors.grey[600] : const Color(0xFFDC2626)),
                      ),
                    ],
                  ),
                  // Expired notice
                  if (!_isActive) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: const Text(
                        'This poll has ended and is no longer accepting votes.',
                        style: TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Formats the time remaining until [end] as "Ends in Xd Xh Xm Xs"
/// (omitting leading zero units), or a closed message if it has passed.
String _formatPollCountdown(DateTime end) {
  final now = DateTime.now();
  final diff = end.difference(now);

  if (diff.isNegative) return 'Poll closed';

  final days = diff.inDays;
  final hours = diff.inHours % 24;
  final minutes = diff.inMinutes % 60;
  final seconds = diff.inSeconds % 60;

  if (days > 0) {
    return 'Ends in ${days}d ${hours}h ${minutes}m ${seconds}s';
  } else if (hours > 0) {
    return 'Ends in ${hours}h ${minutes}m ${seconds}s';
  } else if (minutes > 0) {
    return 'Ends in ${minutes}m ${seconds}s';
  } else if (seconds > 0) {
    return 'Ends in ${seconds}s';
  } else {
    return 'Ending now';
  }
}

/// Parses a poll end-date string into a DateTime. Handles the "Jun 25, 2026"
/// month-name format actually sent by the API (treated as end-of-day so the
/// poll stays open through its whole end date), plain ISO-8601, space-
/// separated MySQL/Laravel datetimes, date-only ISO strings, and
/// "DD/MM/YYYY" style dates. Returns null only if nothing matches.
DateTime? _parsePollEndDate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  // "Jun 25, 2026" — the format the /api/polls endpoint actually sends.
  // End-of-day so the poll counts down through its whole end date rather
  // than reading as closed from midnight onward.
  const monthMap = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4,
    'May': 5, 'Jun': 6, 'Jul': 7, 'Aug': 8,
    'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };
  final monthNameMatch =
      RegExp(r'^([A-Za-z]{3})\s+(\d{1,2}),?\s+(\d{4})$').firstMatch(trimmed);
  if (monthNameMatch != null) {
    final month = monthMap[monthNameMatch.group(1)];
    final day = int.tryParse(monthNameMatch.group(2) ?? '');
    final year = int.tryParse(monthNameMatch.group(3) ?? '');
    if (month != null && day != null && year != null) {
      return DateTime(year, month, day, 23, 59, 59);
    }
  }

  // Standard ISO-8601 (handles 'T' or already-space-separated with seconds)
  final iso = DateTime.tryParse(trimmed);
  if (iso != null) {
    // Date-only strings like "2026-06-25" parse to midnight that day, which
    // would immediately read as closed for the rest of the day. Push to
    // end-of-day in that specific case.
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) {
      return DateTime(iso.year, iso.month, iso.day, 23, 59, 59);
    }
    return iso;
  }

  // "DD/MM/YYYY" or "DD-MM-YYYY" with optional time
  final slashMatch =
      RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})(?:\s+(\d{1,2}):(\d{2}))?$')
          .firstMatch(trimmed);
  if (slashMatch != null) {
    final day = int.tryParse(slashMatch.group(1) ?? '');
    final month = int.tryParse(slashMatch.group(2) ?? '');
    final year = int.tryParse(slashMatch.group(3) ?? '');
    final hour = int.tryParse(slashMatch.group(4) ?? '') ?? 23;
    final minute = int.tryParse(slashMatch.group(5) ?? '') ?? 59;
    if (day != null && month != null && year != null) {
      return DateTime(year, month, day, hour, minute);
    }
  }

  return null;
}

/// Live-ticking text showing "Ends in Xd Xh Xm Xs" until the poll's
/// [endDate] (an ISO-8601 string). Updates once per second while mounted;
/// stops cleanly when removed from the tree.
class _PollCountdownText extends StatefulWidget {
  const _PollCountdownText({required this.endDate, this.style});
  final String endDate;
  final TextStyle? style;

  @override
  State<_PollCountdownText> createState() => _PollCountdownTextState();
}

class _PollCountdownTextState extends State<_PollCountdownText> {
  Timer? _timer;
  String _label = '';
  DateTime? _end;

  @override
  void initState() {
    super.initState();
    _end = _parsePollEndDate(widget.endDate);
    _updateLabel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(_updateLabel);
    });
  }

  void _updateLabel() {
    if (_end != null) {
      _label = _formatPollCountdown(_end!);
    } else if (widget.endDate.trim().isNotEmpty) {
      // Couldn't parse the date — show the raw value rather than nothing,
      // so a formatting mismatch from the backend is visible, not silent.
      _label = 'Ends ${widget.endDate}';
    } else {
      _label = '';
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_label.isEmpty) return const SizedBox.shrink();
    return Text(_label, style: widget.style);
  }
}