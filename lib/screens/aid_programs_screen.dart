import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';

const _iconMap = {
  'Education':         Icons.school_outlined,
  'Housing':           Icons.home_outlined,
  'Flood Relief':      Icons.water_damage_outlined,
  'Scholarship':       Icons.workspace_premium_outlined,
  'Healthcare':        Icons.favorite_border,
  'Financial Aid':     Icons.account_balance_wallet_outlined,
  'Agriculture':       Icons.grass_outlined,
  'Employment':        Icons.work_outline,
  'Business Support':  Icons.storefront_outlined,
  'Disability Support':Icons.accessibility_new_outlined,
  'Senior Citizens':   Icons.elderly_outlined,
  'Youth & Sports':    Icons.sports_soccer_outlined,
  'Welfare':           Icons.volunteer_activism_outlined,
  'Other':             Icons.help_outline,
};

class AidProgramsScreen extends StatefulWidget {
  final String region;

  const AidProgramsScreen({Key? key, required this.region}) : super(key: key);

  @override
  State<AidProgramsScreen> createState() => _AidProgramsScreenState();
}

class _AidProgramsScreenState extends State<AidProgramsScreen> {
  // category → list of programs
  Map<String, List<Map<String, dynamic>>> _programsByCategory = {};
  bool _loading = true;
  String? _error;
  String? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _fetchAid();
  }

  Future<void> _fetchAid() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedCategory = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/aid'));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final all = (json['data'] as List<dynamic>? ?? []);

        // Filter by region (empty region = show for all)
        final filtered = all.where((p) {
          final r = (p['region'] as String? ?? '').trim().toLowerCase();
          return r.isEmpty || r == widget.region.toLowerCase();
        }).toList();

        // Group by category
        final Map<String, List<Map<String, dynamic>>> grouped = {};
        for (final p in filtered) {
          final cat = p['category'] as String? ?? 'Other';
          grouped.putIfAbsent(cat, () => []).add(p as Map<String, dynamic>);
        }

        setState(() {
          _programsByCategory = grouped;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load aid programs.';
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

  void _showProgramModal(BuildContext context, Map<String, dynamic> program) {
    // Parse required documents (newline-separated string from DB)
    final rawDocs = program['required_documents'] as String? ?? '';
    final docs = rawDocs
        .split('\n')
        .map((d) => d.trim())
        .where((d) => d.isNotEmpty)
        .toList();

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => Dialog(
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 120),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title + close
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      sanitizeText(program['title'] as String?),
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          height: 1.3),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child:
                        const Icon(Icons.close, size: 20, color: Colors.black54),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Description
              const Text('Program Details',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                sanitizeText(program['description'] as String?),
                style: TextStyle(
                    fontSize: 14, color: Colors.grey[700], height: 1.5),
              ),
              const SizedBox(height: 12),

              // Eligibility box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDF3D9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Eligibility:',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F2A7A))),
                    const SizedBox(height: 4),
                    Text(
                      sanitizeText(program['eligibility'] as String?),
                      style: const TextStyle(
                          fontSize: 13, color: Color(0xFF0F2A7A)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Deadline
              if ((program['deadline'] as String? ?? '').isNotEmpty) ...[
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 14, color: Colors.black87),
                    children: [
                      const TextSpan(
                          text: 'Application Deadline: ',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(text: sanitizeText(program['deadline'] as String?)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],

              // Processing time
              if ((program['processing_time'] as String? ?? '').isNotEmpty) ...[
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 14, color: Colors.black87),
                    children: [
                      const TextSpan(
                          text: 'Processing Time: ',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(text: sanitizeText(program['processing_time'] as String?)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Required Documents
              if (docs.isNotEmpty) ...[
                const Text('Required Documents',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...docs.map((rawDoc) {
                  final doc = sanitizeText(rawDoc);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('•  ',
                            style: TextStyle(
                                fontSize: 14, color: Colors.black54)),
                        Expanded(
                            child: Text(doc,
                                style: const TextStyle(fontSize: 14))),
                      ],
                    ),
                  );
                }).toList(),
                const SizedBox(height: 20),
              ] else
                const SizedBox(height: 8),

              // Apply button
              if ((program['link'] as String? ?? '').isNotEmpty)
                ElevatedButton(
                  onPressed: () async {
                    final urlStr = program['link'] as String;
                    final uri = Uri.parse(urlStr);
                    await launchUrl(uri,
                        mode: LaunchMode.externalApplication);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black87,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: const Text('Apply Online',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                )
              else
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    side: BorderSide(color: Colors.grey.shade400),
                  ),
                  child: const Text('Close',
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.black87)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F3),
      appBar: AppBar(
        title: const Text('Aid & Applications',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        surfaceTintColor: Colors.white,
        leading: _selectedCategory != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedCategory = null),
              )
            : null,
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
                            onPressed: _fetchAid,
                            child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : _programsByCategory.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inbox_outlined,
                                size: 48, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Text(
                              'No aid programs available for ${widget.region} yet.',
                              style: TextStyle(color: Colors.grey.shade500),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : _selectedCategory == null
                      ? _buildCategoriesView()
                      : _buildProgramsView(_selectedCategory!),
    );
  }

  // ── Categories list ─────────────────────────────────────────────
  Widget _buildCategoriesView() {
    final categories = _programsByCategory.keys.toList();

    return RefreshIndicator(
      onRefresh: _fetchAid,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Select a category to browse available government aid programs.',
            style: TextStyle(
                fontSize: 14, color: Colors.grey[600], height: 1.5),
          ),
          const SizedBox(height: 20),
          ...categories.map((cat) {
            final count = _programsByCategory[cat]!.length;
            return _CategoryCard(
              category: cat,
              programCount: count,
              icon: _iconMap[cat] ?? Icons.help_outline,
              onTap: () => setState(() => _selectedCategory = cat),
            );
          }),
        ],
      ),
    );
  }

  // ── Programs list ───────────────────────────────────────────────
  Widget _buildProgramsView(String category) {
    final programs = _programsByCategory[category] ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Back button
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _selectedCategory = null),
              highlightColor: const Color(0xFFDDE3ED),
              splashColor: const Color(0xFFDDE3ED),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chevron_left,
                        size: 20, color: Color(0xFF0A1F6B)),
                    Text('Back to Categories',
                        style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFF0A1F6B),
                            fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(category,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(
          '${programs.length} program${programs.length == 1 ? '' : 's'} available',
          style: TextStyle(fontSize: 13, color: Colors.grey[500]),
        ),
        const SizedBox(height: 16),
        ...programs.map((prog) => _ProgramCard(
              program: prog,
              onTap: () => _showProgramModal(context, prog),
            )),
      ],
    );
  }
}

// ── Category Card ─────────────────────────────────────────────────────────────

class _CategoryCard extends StatefulWidget {
  final String category;
  final int programCount;
  final IconData icon;
  final VoidCallback onTap;

  const _CategoryCard({
    required this.category,
    required this.programCount,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _hovered
                ? const Color(0xFFD4A017)
                : Colors.grey.shade200,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: _hovered
                  ? const Color(0xFF0A1F6B).withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.04),
              blurRadius: _hovered ? 12 : 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              highlightColor: const Color(0xFFDDE3ED),
              splashColor: const Color(0xFFDDE3ED),
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _hovered
                            ? const Color(0xFFFCE7A1)
                            : const Color(0xFFFDF3D9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        widget.icon,
                        size: 22,
                        color: _hovered
                            ? const Color(0xFF0A1F6B)
                            : const Color(0xFF0A1F6B),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.category,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${widget.programCount} program${widget.programCount == 1 ? '' : 's'} available',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[400]),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: _hovered
                          ? const Color(0xFF0A1F6B)
                          : Colors.grey.shade400,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Program Card ──────────────────────────────────────────────────────────────

class _ProgramCard extends StatefulWidget {
  final Map<String, dynamic> program;
  final VoidCallback onTap;

  const _ProgramCard({required this.program, required this.onTap});

  @override
  State<_ProgramCard> createState() => _ProgramCardState();
}

class _ProgramCardState extends State<_ProgramCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final status = widget.program['status'] as String? ?? 'active';
    final deadline = widget.program['deadline'] as String? ?? '';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _hovered
                ? const Color(0xFFD4A017)
                : Colors.grey.shade200,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: _hovered
                  ? const Color(0xFF0A1F6B).withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.04),
              blurRadius: _hovered ? 12 : 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              highlightColor: const Color(0xFFDDE3ED),
              splashColor: const Color(0xFFDDE3ED),
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sanitizeText(widget.program['title'] as String?),
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        // Status badge
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: status == 'active'
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            status == 'active' ? 'Active' : 'Closed',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: status == 'active'
                                  ? const Color(0xFF16A34A)
                                  : Colors.grey[600],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: _hovered
                              ? const Color(0xFF0A1F6B)
                              : Colors.grey.shade400,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      sanitizeText(widget.program['description'] as String?),
                      style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey[500],
                          height: 1.4),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    // Eligibility chip
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDF3D9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Eligibility:',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F2A7A))),
                          const SizedBox(height: 2),
                          Text(
                            sanitizeText(widget.program['eligibility'] as String?),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF0F2A7A)),
                          ),
                        ],
                      ),
                    ),
                    if (deadline.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              size: 13, color: Colors.grey[500]),
                          const SizedBox(width: 4),
                          Text(
                            'Deadline: $deadline',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[500]),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}