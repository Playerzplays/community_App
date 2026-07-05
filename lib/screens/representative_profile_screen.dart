import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';

class RepresentativeProfileScreen extends StatefulWidget {
  final String region;
  const RepresentativeProfileScreen({Key? key, required this.region}) : super(key: key);

  @override
  State<RepresentativeProfileScreen> createState() =>
      _RepresentativeProfileScreenState();
}

class _RepresentativeProfileScreenState
    extends State<RepresentativeProfileScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
  }

  @override
  void didUpdateWidget(RepresentativeProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.region != widget.region) {
      _fetchProfile();
    }
  }

  Future<void> _fetchProfile() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('$kBaseUrl/api/profile')
          .replace(queryParameters: {'region': widget.region});
      final res = await http.get(uri);
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        setState(() {
          _profile = json['data'] as Map<String, dynamic>?;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load profile.';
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
        title: const Text('Your Representative'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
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
                            style:
                                TextStyle(color: Colors.grey.shade600),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _fetchProfile,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : _profile == null
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.person_off_outlined,
                                size: 48, color: Colors.grey),
                            SizedBox(height: 12),
                            Text(
                              'No representative profile set up yet.',
                              style: TextStyle(color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _fetchProfile,
                      child: _buildProfile(_profile!),
                    ),
    );
  }

  Widget _buildProfile(Map<String, dynamic> p) {
    final name = sanitizeText(p['name'] as String?);
    final region = sanitizeText(p['region'] as String?);
    final party = sanitizeText(p['party'] as String?);
    final email = p['email'] as String? ?? '';
    final phone = p['phone'] as String? ?? '';
    final officeAddress = sanitizeText(p['office_address'] as String?);
    final bio = sanitizeText(p['bio'] as String?);
    final education = sanitizeText(p['education'] as String?);
    final experience = sanitizeText(p['experience'] as String?);
    final photoUrl = p['photo_url'] as String?;
    final updatedAt = p['updated_at'] as String? ?? '';

    // Manifesto: stored as newline-separated text in DB
    final manifestoRaw = sanitizeText(p['manifesto'] as String?);
    final manifestoPoints = manifestoRaw
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // ── Profile header card ──────────────────────────────────
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              // Photo
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                ),
                child: ClipOval(
                  child: photoUrl != null && photoUrl.isNotEmpty
                      ? Image.network(
                          photoUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _avatarFallback(),
                        )
                      : _avatarFallback(),
                ),
              ),
              const SizedBox(height: 16),
              if (name.isNotEmpty)
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
              if (region.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  region,
                  style: TextStyle(fontSize: 14, color: Colors.blue.shade100),
                ),
              ],
              if (party.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  party,
                  style: TextStyle(fontSize: 12, color: Colors.blue.shade200),
                ),
              ],
              if (updatedAt.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Last updated: $updatedAt',
                  style: TextStyle(fontSize: 11, color: Colors.blue.shade300),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ── Contact Information ──────────────────────────────────
        if (email.isNotEmpty || phone.isNotEmpty || officeAddress.isNotEmpty)
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            elevation: 0,
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Contact Information',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  if (email.isNotEmpty)
                    _buildContactRow('Email:', email, Colors.blue[600]!),
                  if (email.isNotEmpty && phone.isNotEmpty)
                    const SizedBox(height: 12),
                  if (phone.isNotEmpty)
                    _buildContactRow('Phone:', phone, Colors.blue[600]!),
                  if (phone.isNotEmpty && officeAddress.isNotEmpty)
                    const SizedBox(height: 12),
                  if (officeAddress.isNotEmpty)
                    _buildContactRow(
                        'Office:', officeAddress, Colors.grey[700]!),
                ],
              ),
            ),
          ),

        const SizedBox(height: 16),

        // ── Bio / Background ─────────────────────────────────────
        if (bio.isNotEmpty)
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            elevation: 0,
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Background',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    bio,
                    style: TextStyle(
                        fontSize: 14, color: Colors.grey[700], height: 1.5),
                  ),
                ],
              ),
            ),
          ),

        if (bio.isNotEmpty) const SizedBox(height: 16),

        // ── Education ────────────────────────────────────────────
        if (education.isNotEmpty)
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            elevation: 0,
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Education',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    education,
                    style: TextStyle(
                        fontSize: 14, color: Colors.grey[700], height: 1.5),
                  ),
                ],
              ),
            ),
          ),

        if (education.isNotEmpty) const SizedBox(height: 16),

        // ── Experience ───────────────────────────────────────────
        if (experience.isNotEmpty)
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            elevation: 0,
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Experience',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    experience,
                    style: TextStyle(
                        fontSize: 14, color: Colors.grey[700], height: 1.5),
                  ),
                ],
              ),
            ),
          ),

        if (experience.isNotEmpty) const SizedBox(height: 16),

        // ── Manifesto ────────────────────────────────────────────
        if (manifestoPoints.isNotEmpty)
          Card(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            elevation: 0,
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Key Manifesto Points',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  ...manifestoPoints.map((point) => Padding(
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
                                point,
                                style: TextStyle(
                                    fontSize: 14, color: Colors.grey[700]),
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _avatarFallback() {
    return Container(
      color: Colors.grey[300],
      child: const Icon(Icons.person, size: 50, color: Colors.white),
    );
  }

  Widget _buildContactRow(String label, String value, Color valueColor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 14, color: valueColor),
          ),
        ),
      ],
    );
  }
}