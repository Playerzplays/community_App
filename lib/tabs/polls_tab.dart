import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../models/poll.dart';
import '../widgets/poll_card.dart';
import '../screens/poll_dialog_screen.dart';
import '../services/history_service.dart';

class PollsTab extends StatefulWidget {
  final String region;
  final int    refreshTrigger;

  const PollsTab({Key? key, required this.region, this.refreshTrigger = 0}) : super(key: key);

  @override
  State<PollsTab> createState() => _PollsTabState();
}

class _PollsTabState extends State<PollsTab> {
  List<Poll> _polls = [];
  bool _loading = true;
  String? _error;

  // ── Search ────────────────────────────────────────────────────────────────
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchPolls();
  }

  @override
  void didUpdateWidget(PollsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.region != widget.region) {
      _fetchPolls();
    }
    // Notification tapped → refresh trigger incremented → auto-reload
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      _fetchPolls();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchPolls() async {
    setState(() {
      _loading = true;
      _error   = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/polls'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final all  = (json['data'] as List<dynamic>? ?? []);

        final filtered = all.where((p) {
          final r = (p['region'] as String? ?? '').trim().toLowerCase();
          return r.isEmpty || r == widget.region.toLowerCase();
        }).toList();

        for (final p in filtered) {
          final endDateStr = p['end_date'] as String? ?? '';
          if (p['status'] == 'active' && endDateStr.isNotEmpty) {
            try {
              final endDate = DateTime.parse(endDateStr);
              if (endDate.isBefore(DateTime.now())) {
                p['status'] = 'closed';
              }
            } catch (_) {}
          }
        }

        final votedIds = await HistoryService.getVotedPollIds();

        setState(() {
          _polls = filtered
              .map((p) => Poll.fromJson(p as Map<String, dynamic>))
              .map((poll) => votedIds.contains(poll.id)
                  ? poll.copyWith(hasVoted: true)
                  : poll)
              .toList();
          _loading = false;
        });
      } else {
        setState(() {
          _error   = 'Failed to load polls.';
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

  void _onVoteSubmitted(Poll updatedPoll) {
    setState(() {
      final index = _polls.indexWhere((p) => p.id == updatedPoll.id);
      if (index != -1) {
        _polls[index] = _polls[index].copyWith(
          hasVoted:   true,
          totalVotes: _polls[index].totalVotes + 1,
        );
      }
    });
  }

  // ── Filtered lists ────────────────────────────────────────────────────────
  List<Poll> get _filteredActive {
    final active = _polls.where((p) => p.status == 'active').toList();
    if (_searchQuery.isEmpty) return active;
    final q = _searchQuery.toLowerCase();
    return active.where((p) =>
        p.title.toLowerCase().contains(q) ||
        p.question.toLowerCase().contains(q)).toList();
  }

  List<Poll> get _filteredExpired {
    final expired = _polls.where((p) => p.status != 'active').toList();
    if (_searchQuery.isEmpty) return expired;
    final q = _searchQuery.toLowerCase();
    return expired.where((p) =>
        p.title.toLowerCase().contains(q) ||
        p.question.toLowerCase().contains(q)).toList();
  }

  // ── Search bar widget ─────────────────────────────────────────────────────
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: _searchController,
        onChanged: (val) => setState(() => _searchQuery = val.trim()),
        decoration: InputDecoration(
          hintText: 'Search polls...',
          hintStyle:
              TextStyle(fontSize: 13, color: Colors.grey.shade400),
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
              Icon(Icons.cloud_off,
                  size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Colors.grey.shade600),
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                  onPressed: _fetchPolls, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final activePolls  = _filteredActive;
    final expiredPolls = _filteredExpired;
    final totalResults = activePolls.length + expiredPolls.length;
    final noResults    = _searchQuery.isNotEmpty && totalResults == 0;

    return RefreshIndicator(
      onRefresh: _fetchPolls,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Header row ─────────────────────────────────────────────────
          Row(
            children: [
              const Text('Community Polls',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const Spacer(),
              if (_searchQuery.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$totalResults',
                    style: TextStyle(
                        fontSize: 12, color: Colors.grey[500]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // ── Search bar ──────────────────────────────────────────────────
          _buildSearchBar(),

          // ── No polls at all ─────────────────────────────────────────────
          if (_polls.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.poll_outlined,
                        size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    Text('No polls for ${widget.region} yet.',
                        style: TextStyle(color: Colors.grey.shade500),
                        textAlign: TextAlign.center),
                  ],
                ),
              ),
            )

          // ── No search results ───────────────────────────────────────────
          else if (noResults)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded,
                        size: 48, color: Colors.grey.shade300),
                    const SizedBox(height: 12),
                    Text(
                      'No polls matching "$_searchQuery"',
                      style: TextStyle(color: Colors.grey.shade500),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )

          else ...[ 
            // ── Active polls ──────────────────────────────────────────────
            if (activePolls.isNotEmpty) ...[ 
              ...activePolls.map((poll) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: PollCard(
                  id:         poll.id,
                  title:      poll.title,
                  question:   poll.question,
                  type:       poll.type,
                  status:     poll.status,
                  totalVotes: poll.totalVotes,
                  hasVoted:   poll.hasVoted,
                  endDate:    poll.endDate,
                  onTap: () {
                    PollDialogScreen.show(context, poll,
                        onVoteSubmitted: _onVoteSubmitted);
                  },
                ),
              )),
            ],

            // ── Ended polls ───────────────────────────────────────────────
            if (expiredPolls.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Divider(color: Colors.grey.shade300)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('Ended Polls',
                      style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade500,
                          fontWeight: FontWeight.w500)),
                ),
                Expanded(child: Divider(color: Colors.grey.shade300)),
              ]),
              const SizedBox(height: 12),
              ...expiredPolls.map((poll) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: PollCard(
                  id:         poll.id,
                  title:      poll.title,
                  question:   poll.question,
                  type:       poll.type,
                  status:     poll.status,
                  totalVotes: poll.totalVotes,
                  hasVoted:   poll.hasVoted,
                  endDate:    poll.endDate,
                  onTap:      () {},
                ),
              )),
            ],
          ],
        ],
      ),
    );
  }
}