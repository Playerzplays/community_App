import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../config.dart';
import 'userAuth/change_password_screen.dart';
import '../widgets/toast_notification.dart';
import '../services/history_service.dart';

class UserProfileScreen extends StatefulWidget {
  final String email;
  final String region;

  const UserProfileScreen({
    Key? key,
    required this.email,
    required this.region,
  }) : super(key: key);

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  String  _historyFilter    = 'events';
  late    TextEditingController _usernameController;
  bool    _isSavingUsername = false;
  bool    _isUploadingPhoto = false;

  // Cloudinary URL fetched from Laravel API
  String? _photoUrl;

  List<Map<String, String>> _attendedEvents = [];
  List<Map<String, String>> _votedPolls     = [];
  bool _historyLoading = true;

  String get _username {
    final displayName = FirebaseAuth.instance.currentUser?.displayName;
    if (displayName != null && displayName.isNotEmpty) return displayName;
    final parts = widget.email.split('@');
    return parts.isNotEmpty ? parts[0] : widget.email;
  }

  String? get _firebaseUid => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController(text: _username);
    _loadHistory();
    _loadPhotoFromServer();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  // ── Load photo URL from Laravel ───────────────────────────────────────────

  Future<void> _loadPhotoFromServer() async {
    final uid = _firebaseUid;
    if (uid == null) return;
    try {
      final res = await http
          .get(Uri.parse('$kBaseUrl/api/user/photo/$uid'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final url  = json['photo_url'] as String?;
        if (mounted) setState(() => _photoUrl = url);
      }
    } catch (_) {}
  }

  // ── Photo picker ──────────────────────────────────────────────────────────

  Future<void> _pickProfilePhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Change Profile Photo',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.photo_library_rounded,
                    color: Color(0xFF0A1F6B)),
              ),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.camera_alt_rounded,
                    color: Color(0xFF0A1F6B)),
              ),
              title: const Text('Take a Photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            if (_photoUrl != null)
              ListTile(
                leading: Container(
                  width: 40, height: 40,
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.delete_outline_rounded,
                      color: Colors.red),
                ),
                title: const Text('Remove Photo',
                    style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(context, null),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );

    // null = "Remove Photo" tapped (only shown when photo exists)
    if (source == null && _photoUrl != null) {
      await _removePhoto();
      return;
    }
    if (source == null) return;

    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: source,
      imageQuality: 80,
      maxWidth: 512,
      maxHeight: 512,
    );
    if (picked == null) return;

    await _uploadPhoto(picked);
  }

  // ── Upload to Laravel → Cloudinary ───────────────────────────────────────

  Future<void> _uploadPhoto(XFile file) async {
    final uid = _firebaseUid;
    if (uid == null) return;

    setState(() => _isUploadingPhoto = true);
    try {
      final bytes = await file.readAsBytes();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$kBaseUrl/api/user/photo'),
      );
      request.fields['firebase_uid'] = uid;
      request.files.add(http.MultipartFile.fromBytes(
        'photo',
        bytes,
        filename: file.name,
      ));

      final streamed = await request.send()
          .timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);

      if (res.statusCode == 200) {
        final json     = jsonDecode(res.body);
        final photoUrl = json['photo_url'] as String?;
        if (mounted) {
          setState(() => _photoUrl = photoUrl);
          ToastNotification.show(context,
              message: 'Profile photo updated', isSuccess: true);
        }
      } else {
        throw Exception('Server returned ${res.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        ToastNotification.show(context,
            message: 'Failed to upload photo. Please try again.',
            isSuccess: false);
      }
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  // ── Remove photo ──────────────────────────────────────────────────────────

  Future<void> _removePhoto() async {
    final uid = _firebaseUid;
    if (uid == null) return;
    setState(() => _isUploadingPhoto = true);
    try {
      await http
          .delete(Uri.parse('$kBaseUrl/api/user/photo/$uid'))
          .timeout(const Duration(seconds: 10));
      if (mounted) {
        setState(() => _photoUrl = null);
        ToastNotification.show(context,
            message: 'Profile photo removed', isSuccess: true);
      }
    } catch (_) {
      if (mounted) {
        ToastNotification.show(context,
            message: 'Failed to remove photo.', isSuccess: false);
      }
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  // ── Username save ─────────────────────────────────────────────────────────

  Future<void> _saveUsername() async {
    final newName = _usernameController.text.trim();
    if (newName.isEmpty) {
      ToastNotification.show(context,
          message: 'Username cannot be empty', isSuccess: false);
      return;
    }
    if (newName == _username) return;
    setState(() => _isSavingUsername = true);
    try {
      await FirebaseAuth.instance.currentUser?.updateDisplayName(newName);
      if (mounted) {
        setState(() {});
        ToastNotification.show(context,
            message: 'Username updated successfully', isSuccess: true);
      }
    } catch (e) {
      if (mounted) {
        ToastNotification.show(context,
            message: 'Failed to update username. Please try again.',
            isSuccess: false);
      }
    } finally {
      if (mounted) setState(() => _isSavingUsername = false);
    }
  }

  Future<void> _loadHistory() async {
    final events = await HistoryService.getAttendedEvents();
    final polls  = await HistoryService.getVotedPolls();
    if (mounted) {
      setState(() {
        _attendedEvents = events;
        _votedPolls     = polls;
        _historyLoading = false;
      });
    }
  }

  String _formatDate(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return '';
    try {
      final dt = DateTime.parse(isoDate).toLocal();
      return '${dt.day}/${dt.month}/${dt.year}';
    } catch (_) {
      return '';
    }
  }

  // ── Avatar widget ─────────────────────────────────────────────────────────

  Widget _buildAvatar() {
    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.grey.shade300, width: 2),
          ),
          child: ClipOval(
            child: _isUploadingPhoto
                ? Container(
                    color: Colors.grey[200],
                    child: const Padding(
                      padding: EdgeInsets.all(28),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _photoUrl != null
                    ? Image.network(
                        _photoUrl!,
                        fit: BoxFit.cover,
                        loadingBuilder: (_, child, progress) =>
                            progress == null
                                ? child
                                : Container(
                                    color: Colors.grey[200],
                                    child: const Center(
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2)),
                                  ),
                        errorBuilder: (_, __, ___) => _defaultAvatar(),
                      )
                    : _defaultAvatar(),
          ),
        ),
        // Camera badge
        GestureDetector(
          onTap: _isUploadingPhoto ? null : _pickProfilePhoto,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: const Color(0xFF0A1F6B),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.camera_alt_rounded,
                size: 14, color: Colors.white),
          ),
        ),
      ],
    );
  }

  Widget _defaultAvatar() => Container(
        color: Colors.grey[200],
        child: const Icon(Icons.person, size: 50, color: Colors.grey),
      );

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Avatar + name + email + region ──────────────────────
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                GestureDetector(
                  onTap: _isUploadingPhoto ? null : _pickProfilePhoto,
                  child: _buildAvatar(),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _isUploadingPhoto ? null : _pickProfilePhoto,
                  icon: const Icon(Icons.edit, size: 14),
                  label: const Text('Edit Photo',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF0A1F6B),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                  ),
                ),
                const SizedBox(height: 8),
                Text(_username,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(widget.email,
                    style: TextStyle(
                        fontSize: 14, color: Colors.grey[600])),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.location_on,
                        size: 14, color: Colors.grey[500]),
                    const SizedBox(width: 4),
                    Text(widget.region,
                        style: TextStyle(
                            fontSize: 13, color: Colors.grey[500])),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // ── Account Settings ─────────────────────────────────────
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Account Settings',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  const Text('Username',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _usernameController,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed:
                              _isSavingUsername ? null : _saveUsername,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0A1F6B),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                            elevation: 0,
                          ),
                          child: _isSavingUsername
                              ? const SizedBox(
                                  width: 18, height: 18,
                                  child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2))
                              : const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('Region',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: widget.region,
                    readOnly: true,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      filled: true,
                      fillColor: Colors.grey[100],
                      suffixIcon: Icon(Icons.lock_outline,
                          size: 16, color: Colors.grey[400]),
                    ),
                    style: TextStyle(color: Colors.grey[700]),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Change your region from the main screen dropdown.',
                    style: TextStyle(
                        fontSize: 11, color: Colors.grey[400]),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ChangePasswordScreen()),
                      ),
                      child: const Text('Change Password'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ── User History ─────────────────────────────────────────
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('User History',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.refresh, size: 20),
                        onPressed: () {
                          setState(() => _historyLoading = true);
                          _loadHistory();
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        color: Colors.grey[500],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: _historyFilter,
                      isExpanded: true,
                      underline: const SizedBox(),
                      items: const [
                        DropdownMenuItem(
                            value: 'events',
                            child: Text('Event Attendance History')),
                        DropdownMenuItem(
                            value: 'polls',
                            child: Text('Poll Participation History')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _historyFilter = value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Events ───────────────────────────────────────
                  if (_historyFilter == 'events')
                    _historyLoading
                        ? const Center(
                            child: CircularProgressIndicator())
                        : _attendedEvents.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No event attendance history yet.\nStart attending events to see them here!',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: Colors.grey[500]),
                                  ),
                                ),
                              )
                            : Column(
                                children:
                                    _attendedEvents.map((event) {
                                  return Container(
                                    margin: const EdgeInsets.only(
                                        bottom: 12),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.grey[50],
                                      borderRadius:
                                          BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(event['title'] ?? '',
                                            style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight:
                                                    FontWeight.w600)),
                                        const SizedBox(height: 6),
                                        Row(children: [
                                          Icon(Icons.location_on,
                                              size: 14,
                                              color: Colors.grey[600]),
                                          const SizedBox(width: 4),
                                          Text(event['region'] ?? '',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      Colors.grey[600])),
                                        ]),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Event date: ${event['date'] ?? ''}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[600]),
                                        ),
                                        Text(
                                          'Registered on ${_formatDate(event['saved_at'])}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.grey[400]),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),

                  // ── Polls ─────────────────────────────────────────
                  if (_historyFilter == 'polls')
                    _historyLoading
                        ? const Center(
                            child: CircularProgressIndicator())
                        : _votedPolls.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No poll participation history yet.\nVote in a poll to see it here!',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: Colors.grey[500]),
                                  ),
                                ),
                              )
                            : Column(
                                children: _votedPolls.map((poll) {
                                  return Container(
                                    margin: const EdgeInsets.only(
                                        bottom: 12),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.grey[50],
                                      borderRadius:
                                          BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(poll['title'] ?? '',
                                            style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight:
                                                    FontWeight.w600)),
                                        const SizedBox(height: 6),
                                        Row(children: [
                                          Icon(Icons.how_to_vote,
                                              size: 14,
                                              color: Colors.grey[600]),
                                          const SizedBox(width: 4),
                                          Text('Survey / Poll',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      Colors.grey[600])),
                                        ]),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Voted on ${_formatDate(poll['saved_at'])}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[600]),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: () {},
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Delete Account',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }
}