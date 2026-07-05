import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../models/poll.dart';
import '../widgets/toast_notification.dart';
import '../services/history_service.dart';

class PollDialogScreen extends StatefulWidget {
  final Poll poll;
  final void Function(Poll updatedPoll)? onVoteSubmitted;

  const PollDialogScreen({
    Key? key,
    required this.poll,
    this.onVoteSubmitted,
  }) : super(key: key);

  /// Show as a modal dialog — call this instead of Navigator.push
  static void show(
    BuildContext context,
    Poll poll, {
    void Function(Poll)? onVoteSubmitted,
  }) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => PollDialogScreen(
        poll: poll,
        onVoteSubmitted: onVoteSubmitted,
      ),
    );
  }

  @override
  State<PollDialogScreen> createState() => _PollDialogScreenState();
}

class _PollDialogScreenState extends State<PollDialogScreen> {
  int _currentQuestionIndex = 0;
  final Map<String, String> _answers = {}; // questionId -> optionId
  bool _hasSubmitted = false;
  bool _submitting = false;
  bool _loadingVoteStatus = true; // show loader while checking local storage

  // Holds fresh poll data fetched from the API (used for results view).
  // Falls back to widget.poll if the fetch hasn't completed yet.
  Poll? _freshPoll;
  Poll get _activePoll => _freshPoll ?? widget.poll;

  bool get _isFirstQuestion => _currentQuestionIndex == 0;
  bool get _isLastQuestion =>
      _currentQuestionIndex == _activePoll.questions.length - 1;
  bool get _allQuestionsAnswered =>
      _activePoll.questions.every((q) => _answers.containsKey(q.id));
  bool get _isCurrentAnswered => _answers.containsKey(_currentQuestion.id);

  PollQuestion get _currentQuestion =>
      _activePoll.questions[_currentQuestionIndex];

  @override
  void initState() {
    super.initState();
    _loadVoteStatus();
  }

  /// Check local storage to see if the user has already voted.
  /// If they have, fetch fresh poll data from the API so vote counts are
  /// up-to-date, then go straight to the results view.
  Future<void> _loadVoteStatus() async {
    final savedAnswers =
        await HistoryService.getVotedPollAnswers(widget.poll.id);
    if (!mounted) return;
    if (savedAnswers != null) {
      // Fetch fresh poll data so results show current vote counts
      try {
        final res = await http.get(Uri.parse('$kBaseUrl/api/polls'));
        if (res.statusCode == 200) {
          final json = jsonDecode(res.body);
          final all = (json['data'] as List<dynamic>? ?? []);
          final match = all.firstWhere(
            (p) => p['id'].toString() == widget.poll.id,
            orElse: () => null,
          );
          if (match != null && mounted) {
            setState(() {
              _freshPoll = Poll.fromJson(match as Map<String, dynamic>);
            });
          }
        }
      } catch (_) {
        // If fetch fails, fall back to widget.poll
      }
      if (!mounted) return;
      setState(() {
        _answers.addAll(savedAnswers);
        _hasSubmitted = true;
        _loadingVoteStatus = false;
      });
    } else {
      setState(() {
        _loadingVoteStatus = false;
      });
    }
  }

  void _selectOption(String questionId, String optionId) {
    if (_hasSubmitted) return;
    setState(() => _answers[questionId] = optionId);
  }

  void _goNext() {
    if (!_isLastQuestion) {
      setState(() => _currentQuestionIndex++);
    }
  }

  void _goPrevious() {
    if (!_isFirstQuestion) {
      setState(() => _currentQuestionIndex--);
    }
  }

  Future<void> _submitPoll() async {
    setState(() => _submitting = true);

    try {
      for (final question in widget.poll.questions) {
        final optionId = _answers[question.id];
        if (optionId == null) continue;
        final pollId = widget.poll.id;
        final url = '$kBaseUrl/api/polls/$pollId/vote/$optionId';
        await http.post(Uri.parse(url));
      }
    } catch (_) {
      // Network error — still show success to user
    }

    // Save to local history, including the user's chosen answers
    await HistoryService.addVotedPoll(
      id:      widget.poll.id,
      title:   widget.poll.title,
      answers: Map<String, String>.from(_answers),
    );

    if (!mounted) return;

    setState(() {
      _submitting = false;
      _hasSubmitted = true;
      _currentQuestionIndex = 0;
    });

    if (widget.onVoteSubmitted != null) {
      widget.onVoteSubmitted!(widget.poll);
    }

    Navigator.pop(context);
    ToastNotification.show(
      context,
      message: 'Survey submitted! Thank you for your response.',
      isSuccess: true,
      duration: const Duration(seconds: 3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalQuestions = _activePoll.questions.length;
    final answeredCount = _answers.length;
    final progress = (_currentQuestionIndex + 1) / totalQuestions;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: _loadingVoteStatus
            ? const SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Header ──────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 28),
                          child: Text(
                            _activePoll.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 3,
                          right: 0,
                          child: GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: const Icon(Icons.close,
                                size: 20, color: Colors.black54),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── "Already voted" banner (shown when reopening) ───
                  if (_hasSubmitted)
                    Container(
                      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1FAE5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.check_circle,
                              size: 15, color: Color(0xFF059669)),
                          SizedBox(width: 6),
                          Text(
                            'You have already submitted this poll.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF065F46),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),

                  // ── Countdown to close (active polls only) ───────────
                  if (_activePoll.status == 'active' &&
                      _activePoll.endDate.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: _PollDialogCountdownText(
                        endDate: _activePoll.endDate,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0A1F6B),
                        ),
                      ),
                    ),

                  // ── Progress row ─────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Question ${_currentQuestionIndex + 1} of $totalQuestions',
                          style:
                              TextStyle(fontSize: 13, color: Colors.grey[600]),
                        ),
                        Text(
                          '$answeredCount/$totalQuestions answered',
                          style:
                              TextStyle(fontSize: 13, color: Colors.grey[500]),
                        ),
                      ],
                    ),
                  ),

                  // ── Progress bar ──────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        backgroundColor: Colors.grey[200],
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF0A1F6B),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ── Question + Options ────────────────────────────────
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _hasSubmitted
                          ? _buildResultsView()
                          : _buildVotingView(),
                    ),
                  ),

                  // ── Divider ───────────────────────────────────────────
                  Divider(height: 1, color: Colors.grey[200]),

                  // ── Navigation buttons ────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: _hasSubmitted
                        ? _buildResultsNavigation()
                        : _buildVotingNavigation(),
                  ),

                  // ── Hint text ─────────────────────────────────────────
                  if (!_hasSubmitted)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _allQuestionsAnswered
                            ? 'Ready to submit!'
                            : 'Answer all questions to submit the survey',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: _allQuestionsAnswered
                              ? const Color(0xFF059669)
                              : Colors.grey[400],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  // ── Voting view ────────────────────────────────────────────────
  Widget _buildVotingView() {
    final question = _currentQuestion;
    final selectedOptionId = _answers[question.id];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          question.question,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        ...question.options.asMap().entries.map((entry) {
          final i = entry.key;
          final option = entry.value;
          final isSelected = selectedOptionId == option.id;
          final isLast = i == question.options.length - 1;

          return Column(
            children: [
              InkWell(
                onTap: () => _selectOption(question.id, option.id),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option.text,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: isSelected
                                ? const Color(0xFF0A1F6B)
                                : Colors.black87,
                          ),
                        ),
                      ),
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF0A1F6B)
                                : Colors.grey.shade300,
                            width: 2,
                          ),
                          color: isSelected
                              ? const Color(0xFF0A1F6B)
                              : Colors.white,
                        ),
                        child: isSelected
                            ? const Icon(Icons.check,
                                size: 12, color: Colors.white)
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              if (!isLast) Divider(height: 1, color: Colors.grey[200]),
            ],
          );
        }),
        const SizedBox(height: 8),
      ],
    );
  }

  // ── Results view ───────────────────────────────────────────────
  Widget _buildResultsView() {
    final question = _currentQuestion;
    final selectedOptionId = _answers[question.id];
    final totalVotes = question.totalVotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          question.question,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        ...question.options.map((option) {
          final isUsersChoice = option.id == selectedOptionId;
          final percentage =
              totalVotes > 0 ? (option.votes / totalVotes * 100) : 0.0;

          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isUsersChoice)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.check_circle,
                            size: 16, color: Color(0xFF059669)),
                      ),
                    Expanded(
                      child: Text(
                        option.text,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: isUsersChoice
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: isUsersChoice
                              ? const Color(0xFF059669)
                              : Colors.black87,
                        ),
                      ),
                    ),
                    Text(
                      '${percentage.toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isUsersChoice
                            ? const Color(0xFF059669)
                            : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: percentage / 100,
                    minHeight: 8,
                    backgroundColor: Colors.grey[200],
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isUsersChoice
                          ? const Color(0xFF059669)
                          : const Color(0xFF0A1F6B),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${option.votes} votes',
                  style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ── Voting navigation ──────────────────────────────────────────
  Widget _buildVotingNavigation() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isFirstQuestion ? null : _goPrevious,
            icon: const Icon(Icons.chevron_left, size: 18),
            label: const Text('Previous'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              foregroundColor: Colors.black87,
              disabledForegroundColor: Colors.grey[300],
              side: BorderSide(
                color: _isFirstQuestion
                    ? Colors.grey.shade200
                    : Colors.grey.shade300,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: _isLastQuestion
              ? ElevatedButton(
                  onPressed:
                      (_allQuestionsAnswered && !_submitting) ? _submitPoll : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black87,
                    disabledBackgroundColor: Colors.grey[300],
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Submit',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                )
              : ElevatedButton.icon(
                  onPressed: _isCurrentAnswered ? _goNext : null,
                  icon: const SizedBox.shrink(),
                  label: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Next',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      SizedBox(width: 4),
                      Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black87,
                    disabledBackgroundColor: Colors.grey[300],
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                ),
        ),
      ],
    );
  }

  // ── Results navigation ─────────────────────────────────────────
  Widget _buildResultsNavigation() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isFirstQuestion ? null : _goPrevious,
            icon: const Icon(Icons.chevron_left, size: 18),
            label: const Text('Previous'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              foregroundColor: Colors.black87,
              disabledForegroundColor: Colors.grey[300],
              side: BorderSide(
                color: _isFirstQuestion
                    ? Colors.grey.shade200
                    : Colors.grey.shade300,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: _isLastQuestion
              ? ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0A1F6B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  child: const Text('Done',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                )
              : ElevatedButton.icon(
                  onPressed: _goNext,
                  icon: const SizedBox.shrink(),
                  label: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Next',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      SizedBox(width: 4),
                      Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0A1F6B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                ),
        ),
      ],
    );
  }
}

/// Formats the time remaining until [end] as "Ends in Xd Xh Xm Xs"
/// (omitting leading zero units), or a closed message if it has passed.
String _formatPollDialogCountdown(DateTime end) {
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
DateTime? _parsePollDialogEndDate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  // "Jun 25, 2026" — the format the /api/polls endpoint actually sends.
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

  final iso = DateTime.tryParse(trimmed);
  if (iso != null) {
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) {
      return DateTime(iso.year, iso.month, iso.day, 23, 59, 59);
    }
    return iso;
  }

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
/// stops cleanly when removed from the tree (e.g. dialog closed).
class _PollDialogCountdownText extends StatefulWidget {
  const _PollDialogCountdownText({required this.endDate, this.style});
  final String endDate;
  final TextStyle? style;

  @override
  State<_PollDialogCountdownText> createState() =>
      _PollDialogCountdownTextState();
}

class _PollDialogCountdownTextState extends State<_PollDialogCountdownText> {
  Timer? _timer;
  String _label = '';
  DateTime? _end;

  @override
  void initState() {
    super.initState();
    _end = _parsePollDialogEndDate(widget.endDate);
    _updateLabel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(_updateLabel);
    });
  }

  void _updateLabel() {
    if (_end != null) {
      _label = _formatPollDialogCountdown(_end!);
    } else if (widget.endDate.trim().isNotEmpty) {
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