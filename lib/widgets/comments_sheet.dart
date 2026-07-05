import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../services/reverb_service.dart';

class CommentsSheet extends StatefulWidget {
  final String                      postId;
  // Called with the new TOTAL comment count (including replies)
  // so the card counter always shows the real number.
  final void Function(int newTotal) onNewComment;

  const CommentsSheet({
    Key? key,
    required this.postId,
    required this.onNewComment,
  }) : super(key: key);

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _ctrl   = TextEditingController();
  final _focus  = FocusNode();
  final _scroll = ScrollController();
  final _reverb = ReverbService();

  List<Map<String, dynamic>> _comments = [];
  bool    _loading     = false;
  bool    _sending     = false;
  String? _replyToId;    // parent comment id (string) or null = top-level
  String? _replyToName;

  String  _myName   = 'You';
  String? _myAvatar;

  // ── Lifecycle ──────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _loadComments();
    _loadMyProfile();
    _reverb.subscribeToPost(widget.postId, onComment: _onIncomingComment);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── Helpers ────────────────────────────────────────────────────

  // Total comments visible locally including all nested replies.
  int get _localTotal {
    int n = 0;
    for (final c in _comments) {
      n++;
      n += ((c['replies'] as List?)?.length ?? 0);
    }
    return n;
  }

  // Make a comment map fully mutable and ensure 'replies' key exists.
  Map<String, dynamic> _normalise(Map<String, dynamic> c) {
    final copy = Map<String, dynamic>.from(c);
    final raw  = copy['replies'];
    copy['replies'] = raw is List
        ? raw.cast<Map<String, dynamic>>().map(_normalise).toList()
        : <Map<String, dynamic>>[];
    return copy;
  }

  // ── Data loading ───────────────────────────────────────────────
  Future<void> _loadMyProfile() async {
    try {
      final token = await getAuthToken();
      if (token.isEmpty) return;
      final res = await http.get(
        Uri.parse('$smBaseUrl/api/user'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final j = jsonDecode(res.body);
        setState(() {
          _myName   = j['name']   as String? ?? 'You';
          _myAvatar = j['avatar'] as String?;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    setState(() => _loading = true);
    try {
      final token = await getAuthToken();
      final res = await http.get(
        Uri.parse('$smBaseUrl/api/posts/${widget.postId}/comments'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final j    = jsonDecode(res.body);
        final data = (j['data'] as List)
            .cast<Map<String, dynamic>>()
            .map(_normalise)
            .toList();
        setState(() => _comments = data);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Send comment / reply ───────────────────────────────────────
  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;

    final parentId   = _replyToId;
    final parentName = _replyToName;

    final optimistic = <String, dynamic>{
      'id':         null,
      'post_id':    widget.postId,
      'body':       text,
      'parent_id':  parentId,
      'created_at': DateTime.now().toIso8601String(),
      'replies':    <Map<String, dynamic>>[],
      '_pending':   true,
      'user': {
        'id':     0,
        'name':   _myName,
        'avatar': _myAvatar,
      },
    };

    setState(() {
      _sending     = true;
      _replyToId   = null;
      _replyToName = null;
    });
    _ctrl.clear();

    if (parentId == null) {
      setState(() => _comments.insert(0, optimistic));
      _scrollToTop();
    } else {
      setState(() => _insertOptimisticReply(parentId, optimistic));
    }

    // Optimistic count shown on the card while waiting for server
    widget.onNewComment(_localTotal);

    try {
      final token = await getAuthToken();
      final res = await http.post(
        Uri.parse('$smBaseUrl/api/posts/${widget.postId}/comments'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type':  'application/json',
        },
        body: jsonEncode({
          'body':      text,
          'parent_id': parentId,
        }),
      );

      if (res.statusCode == 201 && mounted) {
        final confirmed = _normalise(
            Map<String, dynamic>.from(jsonDecode(res.body) as Map));

        // Server returns the real total (includes all replies)
        final serverTotal =
            (confirmed['comment_count'] as num?)?.toInt();

        setState(() {
          if (parentId == null) {
            final idx =
                _comments.indexWhere((c) => c['_pending'] == true);
            if (idx != -1) _comments[idx] = confirmed;
          } else {
            _replaceOptimisticReply(confirmed);
          }
        });

        if (serverTotal != null) widget.onNewComment(serverTotal);
      } else if (mounted) {
        _removeOptimistic(
            parentId: parentId,
            restoreText: text,
            restoreName: parentName);
      }
    } catch (_) {
      if (mounted) {
        _removeOptimistic(
            parentId: parentId,
            restoreText: text,
            restoreName: parentName);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ── Nested reply helpers ───────────────────────────────────────
  void _insertOptimisticReply(
      String parentId, Map<String, dynamic> reply) {
    for (final c in _comments) {
      if (c['id']?.toString() == parentId) {
        (c['replies'] as List).add(reply);
        return;
      }
      // Reply to a reply — attach to the top-level parent
      for (final r in List.from(c['replies'] as List)) {
        if ((r as Map)['id']?.toString() == parentId) {
          (c['replies'] as List).add(reply);
          return;
        }
      }
    }
    // Parent not found locally — fall back to top-level
    _comments.insert(0, reply);
  }

  void _replaceOptimisticReply(Map<String, dynamic> confirmed) {
    for (final c in _comments) {
      final replies = c['replies'] as List;
      final idx =
          replies.indexWhere((r) => (r as Map)['_pending'] == true);
      if (idx != -1) {
        replies[idx] = confirmed;
        return;
      }
    }
  }

  void _removeOptimistic({
    String? parentId,
    String  restoreText = '',
    String? restoreName,
  }) {
    if (parentId == null) {
      _comments.removeWhere((c) => c['_pending'] == true);
    } else {
      for (final c in _comments) {
        (c['replies'] as List)
            .removeWhere((r) => (r as Map)['_pending'] == true);
      }
    }
    setState(() {
      if (restoreText.isNotEmpty) {
        _ctrl.text   = restoreText;
        _replyToId   = parentId;
        _replyToName = restoreName;
      }
    });
    widget.onNewComment(_localTotal);
  }

  // ── WebSocket: incoming comment from another user ──────────────
  void _onIncomingComment(Map data) {
    if (!mounted) return;
    final incoming = _normalise(
        Map<String, dynamic>.from(data['comment'] as Map? ?? data));

    final id       = incoming['id'];
    final parentId = incoming['parent_id']?.toString();

    setState(() {
      if (parentId == null) {
        // Top-level — deduplicate
        final exists = id != null &&
            _comments
                .any((c) => c['id']?.toString() == id.toString());
        if (!exists) _comments.insert(0, incoming);
      } else {
        // Reply — nest under correct parent
        bool placed = false;
        for (final c in _comments) {
          if (c['id']?.toString() == parentId) {
            final replies = c['replies'] as List;
            final exists = id != null &&
                replies.any((r) =>
                    (r as Map)['id']?.toString() == id.toString());
            if (!exists) replies.add(incoming);
            placed = true;
            break;
          }
        }
        if (!placed) _comments.insert(0, incoming);
      }
    });

    widget.onNewComment(_localTotal);
  }

  void _startReply(int commentId, String name) {
    setState(() {
      _replyToId   = commentId.toString();
      _replyToName = name;
    });
    _focus.requestFocus();
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut);
      }
    });
  }

  // ── Build ──────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.75 + bottom,
      decoration: const BoxDecoration(
        color: Color(0xFF1A1A1A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '$_localTotal Comments',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          const Divider(color: Colors.white12, height: 16),

          // ── Comment list ────────────────────────────────────────
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                        color: Colors.white54))
                : _comments.isEmpty
                    ? const Center(
                        child: Text('Be the first to comment!',
                            style:
                                TextStyle(color: Colors.white54)))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 4),
                        itemCount: _comments.length,
                        itemBuilder: (_, i) => _CommentTile(
                          comment: _comments[i],
                          onReply: _startReply,
                        ),
                      ),
          ),

          // ── Reply hint bar ──────────────────────────────────────
          if (_replyToId != null)
            Container(
              color: Colors.white10,
              padding: const EdgeInsets.symmetric(
                  horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.reply,
                      color: Colors.pinkAccent, size: 14),
                  const SizedBox(width: 6),
                  Text('Replying to $_replyToName',
                      style: const TextStyle(
                          color: Colors.white60, fontSize: 12)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() {
                      _replyToId   = null;
                      _replyToName = null;
                    }),
                    child: const Icon(Icons.close,
                        color: Colors.white54, size: 16),
                  ),
                ],
              ),
            ),

          // ── Input bar ───────────────────────────────────────────
          Container(
            padding:
                EdgeInsets.fromLTRB(12, 8, 12, bottom + 12),
            decoration: const BoxDecoration(
              border:
                  Border(top: BorderSide(color: Colors.white12)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundImage: _myAvatar != null
                      ? NetworkImage(_myAvatar!)
                      : null,
                  backgroundColor: Colors.white24,
                  child: _myAvatar == null
                      ? Text(
                          _myName.isNotEmpty
                              ? _myName[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13))
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    focusNode:  _focus,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14),
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      hintText: _replyToId != null
                          ? 'Reply to $_replyToName...'
                          : 'Add a comment...',
                      hintStyle: const TextStyle(
                          color: Colors.white38, fontSize: 14),
                      filled:      true,
                      fillColor:   Colors.white12,
                      contentPadding:
                          const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _sending ? null : _send,
                  child: _sending
                      ? const SizedBox(
                          width: 32,
                          height: 32,
                          child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.pinkAccent))
                      : Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: Colors.pinkAccent,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.send_rounded,
                              color: Colors.white, size: 18),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Comment tile ───────────────────────────────────────────────────────────
class _CommentTile extends StatelessWidget {
  final Map<String, dynamic>               comment;
  final void Function(int id, String name) onReply;
  final bool                               isReply;

  const _CommentTile({
    required this.comment,
    required this.onReply,
    this.isReply = false,
  });

  @override
  Widget build(BuildContext context) {
    final user    = comment['user']       as Map?    ?? {};
    final rawName = sanitizeText(user['name'] as String?);
    final name     = rawName.isEmpty ? 'User' : rawName;
    final avatar   = user['avatar'] as String?;
    final body     = sanitizeText(comment['body'] as String?);
    final time    = comment['created_at'] as String? ?? '';
    final id      = (comment['id'] as num?)?.toInt() ?? 0;
    final pending = comment['_pending']   as bool?   ?? false;
    final replies = (comment['replies']   as List?)
            ?.cast<Map<String, dynamic>>() ?? [];

    final avatarR = isReply ? 13.0 : 18.0;

    return Padding(
      padding: EdgeInsets.only(bottom: isReply ? 8 : 16),
      child: Opacity(
        opacity: pending ? 0.5 : 1.0,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: avatarR,
              backgroundImage:
                  avatar != null ? NetworkImage(avatar) : null,
              backgroundColor:
                  isReply ? Colors.white12 : Colors.white24,
              child: avatar == null
                  ? Text(
                      name.isNotEmpty
                          ? name[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: isReply ? 10 : 13))
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(name,
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: isReply ? 12 : 13)),
                      const SizedBox(width: 6),
                      Text(
                        pending ? 'sending...' : _relTime(time),
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(body,
                      style: TextStyle(
                          color: Colors.white70,
                          fontSize: isReply ? 13 : 14)),
                  // Reply button only on top-level confirmed comments
                  if (!pending && !isReply) ...[
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: () => onReply(id, name),
                      child: const Text('Reply',
                          style: TextStyle(
                              color: Colors.pinkAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w500)),
                    ),
                  ],
                  if (replies.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ...replies.map((r) => _CommentTile(
                          comment: r,
                          onReply: onReply,
                          isReply: true,
                        )),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _relTime(String iso) {
    try {
      final d    = DateTime.parse(iso);
      final diff = DateTime.now().difference(d);
      if (diff.inSeconds < 60)  return 'just now';
      if (diff.inMinutes < 60)  return '${diff.inMinutes}m';
      if (diff.inHours < 24)    return '${diff.inHours}h';
      return '${diff.inDays}d';
    } catch (_) {
      return '';
    }
  }
}