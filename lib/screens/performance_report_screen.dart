import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';

class PerformanceReportScreen extends StatefulWidget {
  final String region;

  const PerformanceReportScreen({Key? key, required this.region}) : super(key: key);

  @override
  State<PerformanceReportScreen> createState() =>
      _PerformanceReportScreenState();
}

class _PerformanceReportScreenState extends State<PerformanceReportScreen> {
  List<dynamic> _reports = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchReports();
  }

  Future<void> _fetchReports() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/reports'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final all = (json['data'] as List<dynamic>? ?? []);
        final filtered = all.where((r) {
          final rRegion = (r['region'] as String? ?? '').trim().toLowerCase();
          return rRegion.isEmpty || rRegion == widget.region.toLowerCase();
        }).toList();
        setState(() {
          _reports = filtered;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load reports.';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Performance Reports'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
            ),
          ),
        ),
        foregroundColor: Colors.white,
        elevation: 0,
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
                            style: TextStyle(color: Colors.grey.shade600),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                            onPressed: _fetchReports,
                            child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : _reports.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.bar_chart_outlined,
                                size: 48, color: Colors.grey),
                            SizedBox(height: 12),
                            Text(
                              'No performance reports published yet.',
                              style: TextStyle(color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _fetchReports,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _reports.length,
                        itemBuilder: (context, index) {
                          final report = _reports[index];
                          return _ReportCard(report: report);
                        },
                      ),
                    ),
    );
  }
}

// ── Individual Report Card with expandable detail ─────────────────────────────

class _ReportCard extends StatefulWidget {
  final Map<String, dynamic> report;

  const _ReportCard({required this.report});

  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final _titleRaw = sanitizeText(r['title'] as String?);
    final title = _titleRaw.isEmpty ? 'Performance Report' : _titleRaw;
    final period = sanitizeText(r['period'] as String?);
    final resolvedCases = r['resolved_cases'] ?? 0;
    final budgetUsed = _parseDouble(r['budget_used']);
    final budgetAllocated = _parseDouble(r['budget_allocated']);
    final developments = sanitizeText(r['developments'] as String?);
    final region = sanitizeText(r['region'] as String?);
    final publishedDate = r['published_date'] as String? ?? '';

    final budgetPercent = budgetAllocated > 0
        ? (budgetUsed / budgetAllocated).clamp(0.0, 1.0)
        : 0.0;
    final budgetPercentLabel =
        (budgetPercent * 100).toStringAsFixed(0);

    // Parse developments as bullet points (newline-separated)
    final highlights = developments
        .split('\n')
        .map((d) => d.trim())
        .where((d) => d.isNotEmpty)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header (gradient) ──────────────────────────────────
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
                ),
                borderRadius: _expanded
                    ? const BorderRadius.vertical(top: Radius.circular(12))
                    : BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                  if (period.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      period,
                      style: TextStyle(
                          fontSize: 13, color: Colors.blue.shade100),
                    ),
                  ],
                  if (region.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined,
                            size: 13, color: Colors.blue.shade200),
                        const SizedBox(width: 4),
                        Text(
                          region,
                          style: TextStyle(
                              fontSize: 12, color: Colors.blue.shade200),
                        ),
                      ],
                    ),
                  ],
                  if (publishedDate.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Published: $publishedDate',
                      style: TextStyle(
                          fontSize: 11, color: Colors.blue.shade300),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ── Expandable body ────────────────────────────────────
          if (_expanded) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Stats row
                  IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _StatCard(
                          icon: Icons.check_circle,
                          iconColor: Colors.green[600]!,
                          label: 'Cases Resolved',
                          value: resolvedCases.toString(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _StatCard(
                          icon: Icons.trending_up,
                          iconColor: Colors.blue[600]!,
                          label: 'Budget Used',
                          value: budgetAllocated > 0
                              ? 'RM ${_fmt(budgetUsed)}'
                              : 'N/A',
                        ),
                      ),
                    ],
                  ),
                  ),
                  const SizedBox(height: 16),

                  // Budget utilisation bar
                  if (budgetAllocated > 0) ...[
                    const Text(
                      'Budget Utilisation',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'RM ${_fmt(budgetUsed)} / RM ${_fmt(budgetAllocated)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          '$budgetPercentLabel%',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: budgetPercent,
                        minHeight: 8,
                        backgroundColor: Colors.grey[200],
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF0A1F6B),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Key highlights
                  if (highlights.isNotEmpty) ...[
                    Row(
                      children: [
                        Icon(Icons.emoji_events,
                            color: Colors.amber[700], size: 20),
                        const SizedBox(width: 8),
                        const Text(
                          'Key Highlights',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...highlights.map((h) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '•',
                                style: TextStyle(
                                  color: Color(0xFF0A1F6B),
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  h,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: Colors.grey[700]),
                                ),
                              ),
                            ],
                          ),
                        )),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Safely parse a value that may be a num or a comma-formatted String
  /// e.g. "4,444,444" → 4444444.0
  double _parseDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String) {
      final cleaned = val.replaceAll(',', '').trim();
      return double.tryParse(cleaned) ?? 0.0;
    }
    return 0.0;
  }

  /// Format a number with commas, e.g. 1234567 → "1,234,567"
  String _fmt(double val) {
    if (val == val.truncateToDouble()) {
      return val.toInt().toString().replaceAllMapped(
            RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
            (m) => '${m[1]},',
          );
    }
    return val.toStringAsFixed(2).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
  }
}

// ── Small stat card ───────────────────────────────────────────────────────────

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _StatCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}