import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';

class FeedbackScreen extends StatefulWidget {
  final String region;

  const FeedbackScreen({Key? key, required this.region}) : super(key: key);

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  List<Map<String, String>> _departments = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchDepartments();
  }

  Future<void> _fetchDepartments() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await http.get(Uri.parse('$kBaseUrl/api/departments'));
      if (res.statusCode == 200) {
        final all = (jsonDecode(res.body)['data'] as List<dynamic>? ?? []);

        // Filter by region (empty region = show for all regions)
        final filtered = all.where((d) {
          final r = (d['region'] as String? ?? '').trim().toLowerCase();
          return r.isEmpty || r == widget.region.toLowerCase();
        }).map((d) => (d as Map<String, dynamic>).map(
              (key, value) => MapEntry(key, value?.toString() ?? ''),
            )).toList();

        setState(() {
          _departments = filtered;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load departments.';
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

  void _showDepartmentModal(BuildContext context, Map<String, String> dept) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 80),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      dept['name']!,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        height: 1.3,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.close, size: 20, color: Colors.black54),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Overview
              const Text(
                'Overview',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                dept['overview']!,
                style: TextStyle(fontSize: 14, color: Colors.grey[700], height: 1.5),
              ),

              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Divider(height: 1),
              ),

              // Operating Hours
              RichText(
                text: TextSpan(
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                  children: [
                    const TextSpan(
                      text: 'Operating Hours: ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: dept['hours']!),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Contact Number
              RichText(
                text: TextSpan(
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                  children: [
                    const TextSpan(
                      text: 'Contact Number: ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: dept['contact']!),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Submit Complaint button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final urlStr = dept['url'];
                    if (urlStr == null || urlStr.isEmpty) return;
                    final uri = Uri.parse(urlStr);
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black87,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Submit Complaint',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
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
        title: const Text(
          'Feedback & Complaints',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        surfaceTintColor: Colors.white,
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
                            onPressed: _fetchDepartments,
                            child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _fetchDepartments,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Instruction text
                      Text(
                        'Select the appropriate department to submit your feedback or complaint. This ensures your issue reaches the right authority for faster resolution.',
                        style: TextStyle(
                            fontSize: 14, color: Colors.grey[600], height: 1.5),
                      ),
                      const SizedBox(height: 20),

                      if (_departments.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 40),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(Icons.inbox_outlined,
                                    size: 48, color: Colors.grey.shade400),
                                const SizedBox(height: 12),
                                Text(
                                  'No departments available for ${widget.region} yet.',
                                  style: TextStyle(color: Colors.grey.shade500),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        // Department cards
                        ..._departments.map((dept) => _DepartmentCard(
                              dept: dept,
                              onTap: () => _showDepartmentModal(context, dept),
                            )),
                    ],
                  ),
                ),
    );
  }
}

class _DepartmentCard extends StatefulWidget {
  final Map<String, String> dept;
  final VoidCallback onTap;

  const _DepartmentCard({required this.dept, required this.onTap});

  @override
  State<_DepartmentCard> createState() => _DepartmentCardState();
}

class _DepartmentCardState extends State<_DepartmentCard> {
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
            color: _hovered ? const Color(0xFFD4A017) : Colors.grey.shade200,
            width: 1.5,
          ),
          boxShadow: _hovered
              ? [BoxShadow(
                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                )]
              : [BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                )],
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Icon box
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
                        Icons.business,
                        size: 22,
                        color: _hovered
                            ? const Color(0xFF0A1F6B)
                            : const Color(0xFF0A1F6B),
                      ),
                    ),
                    const SizedBox(width: 14),
                    // Text content
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.dept['name']!,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.dept['description']!,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[500],
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Chevron
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: _hovered ? const Color(0xFF0A1F6B) : Colors.grey.shade400,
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