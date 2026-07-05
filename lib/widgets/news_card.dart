import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../config.dart';
import '../services/reverb_service.dart';
import '../services/ai_service.dart';
import 'comments_sheet.dart';
import '../services/bookmark_service.dart';

class NewsCard extends StatefulWidget {
  final String  title;
  final String  excerpt;
  final String  fullContent;
  final String  date;
  final String  type;        // 'news' | 'announcement' | 'facebook' | 'twitter'
  final String? subtype;     // 'post' | 'reel'
  final String? imageUrl;
  final List<String>? images;
  final Map<String, dynamic>? reactions;
  final String? postUrl;
  final String? embedUrl;
  final String? author;
  final String? sharedBy;
  final String? shareUrl;
  final String? videoUrl;   // direct playable URL (HLS or MP4) — used by Twitter & FB
  final String? postId;
  final bool showBookmarkButton;

  const NewsCard({
    Key? key,
    required this.title,
    required this.excerpt,
    required this.fullContent,
    required this.date,
    required this.type,
    this.subtype,
    this.imageUrl,
    this.images,
    this.reactions,
    this.postUrl,
    this.embedUrl,
    this.author,
    this.sharedBy,
    this.shareUrl,
    this.videoUrl,
    this.postId,
    this.showBookmarkButton = true,
  }) : super(key: key);

  @override
  State<NewsCard> createState() => _NewsCardState();
}

class _NewsCardState extends State<NewsCard> {
  // ── Like & comment state ───────────────────────────────────────
  int  _likeCount    = 0;
  bool _liked        = false;
  int  _commentCount = 0;
  bool _likeLoading  = false;
  bool _hovered      = false;
  bool _isBookmarked = false;

  // ── AI Summary & Translate state ──────────────────────────────
  String? _aiSummary;
  bool    _summaryLoading     = false;
  bool    _showSummary        = false;

  String? _translation;
  bool    _translateLoading   = false;
  bool    _showTranslation    = false;
  String  _translatedLangCode = '';

  final _reverb = ReverbService();

  static const _emojiMap = {
    'like':    '👍',
    'love':    '❤️',
    'haha':    '😂',
    'wow':     '😮',
    'sad':     '😢',
    'angry':   '😡',
    'retweet': '🔁',
    'reply':   '💬',
  };

  // ── Lifecycle ──────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _loadBookmarkState();
    if ((widget.type == 'facebook' || widget.type == 'twitter') &&
        widget.postId != null) {
      _loadLikeStatus();
      _reverb.subscribeToPost(
        widget.postId!,
        onLike:    _onRemoteLike,
        onComment: _onRemoteComment,
      );
    }
  }

  @override
  void dispose() {
    if ((widget.type == 'facebook' || widget.type == 'twitter') &&
        widget.postId != null) {
      _reverb.unsubscribeFromPost(
        widget.postId!,
        onLike:    _onRemoteLike,
        onComment: _onRemoteComment,
      );
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(NewsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If the card is reused by Flutter for a different article (e.g. after a
    // search filters the list), the State object is kept but widget data changes.
    // We must re-check the bookmark status for the NEW article identity.
    final oldId = oldWidget.postId ?? '${oldWidget.type}_${oldWidget.title.hashCode}';
    final newId = widget.postId   ?? '${widget.type}_${widget.title.hashCode}';
    if (oldId != newId) {
      _isBookmarked = false; // reset immediately so stale icon never flashes
      _loadBookmarkState();
    }
  }

  // ── Bookmark helpers ───────────────────────────────────────────
  Future<void> _loadBookmarkState() async {
    final id = widget.postId ?? '${widget.type}_${widget.title.hashCode}';
    final saved = await BookmarkService.isBookmarked(id);
    if (mounted) setState(() => _isBookmarked = saved);
  }

  Future<void> _toggleBookmark() async {
    final id = widget.postId ?? '${widget.type}_${widget.title.hashCode}';
    final article = {
      'id': id,
      'title': widget.title,
      'type': widget.type,
      'image': widget.imageUrl,
      'date': widget.date,
      'content': widget.fullContent,
    };
    final nowBookmarked = await BookmarkService.toggleBookmark(article);
    if (mounted) {
      setState(() => _isBookmarked = nowBookmarked);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(nowBookmarked ? 'Article bookmarked' : 'Bookmark removed'),
        duration: const Duration(seconds: 2),
      ));
    }
  }

  // ── Like helpers ───────────────────────────────────────────────
  Future<void> _loadLikeStatus() async {
    try {
      final token = await getAuthToken();
      final res = await http.get(
        Uri.parse('$smBaseUrl/api/posts/${widget.postId}/likes'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final j = jsonDecode(res.body);
        setState(() {
          _likeCount    = (j['like_count']    as num?)?.toInt() ?? 0;
          _liked        = j['liked']          as bool? ?? false;
          _commentCount = (j['comment_count'] as num?)?.toInt() ?? _commentCount;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleLike() async {
    if (_likeLoading) return;
    setState(() {
      _liked       = !_liked;
      _likeCount  += _liked ? 1 : -1;
      _likeLoading = true;
    });
    try {
      final token = await getAuthToken();
      final res = await http.post(
        Uri.parse('$smBaseUrl/api/posts/${widget.postId}/like'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final j = jsonDecode(res.body);
        setState(() {
          _likeCount = (j['like_count'] as num?)?.toInt() ?? _likeCount;
          _liked     = j['liked'] as bool? ?? _liked;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _liked      = !_liked;
          _likeCount += _liked ? 1 : -1;
        });
      }
    } finally {
      if (mounted) setState(() => _likeLoading = false);
    }
  }

  void _onRemoteLike(Map data) {
    if (!mounted) return;
    setState(() {
      _likeCount = (data['like_count'] as num?)?.toInt() ?? _likeCount;
      final cc   = (data['comment_count'] as num?)?.toInt();
      if (cc != null) _commentCount = cc;
    });
  }

  void _onRemoteComment(Map data) {
    if (!mounted) return;
    final cc = (data['comment_count'] as num?)?.toInt();
    setState(() => _commentCount = cc ?? (_commentCount + 1));
  }

  void _openComments() {
    if (widget.postId == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CommentsSheet(
        postId: widget.postId!,
        onNewComment: (int newTotal) {
          if (mounted) setState(() => _commentCount = newTotal);
        },
      ),
    );
  }

  // ── Reaction helpers ───────────────────────────────────────────
  List<MapEntry<String, int>> get _activeReactions {
    final r = widget.reactions;
    if (r == null) return [];
    return _emojiMap.keys
        .map((k) => MapEntry(k, (r[k] as num?)?.toInt() ?? 0))
        .where((e) => e.value > 0)
        .toList();
  }

  int get _totalReactions => _activeReactions.fold(0, (s, e) => s + e.value);

  String _fmt(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000)    return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  // ── Flags ──────────────────────────────────────────────────────
  bool get _isReel => widget.subtype == 'reel';
  bool get _isSharePost => widget.shareUrl != null;

  bool get _isTwitterVideo =>
      widget.type == 'twitter' && (widget.videoUrl?.isNotEmpty ?? false);

  bool get _isEmptyPost =>
      widget.type == 'facebook' &&
      !_isReel &&
      widget.fullContent.isEmpty &&
      !_isSharePost &&
      widget.sharedBy == null &&
      (widget.images == null || widget.images!.isEmpty) &&
      widget.imageUrl == null;

  bool get _captionless =>
      widget.fullContent.isEmpty || widget.fullContent == '(No caption)';

  List<String> get _allImages =>
      widget.images ?? (widget.imageUrl != null ? [widget.imageUrl!] : []);

  String? get _fbPostUrl {
    final url = widget.postUrl;
    if (url == null) return null;
    final uri  = Uri.tryParse(url);
    if (uri == null) return null;
    final last = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : null;
    if (last != null && last.contains('_')) {
      final parts = last.split('_');
      if (parts.length >= 2) {
        return 'https://www.facebook.com/${parts[0]}/posts/${parts[1]}';
      }
    }
    return null;
  }

  // ── Share domain helpers ───────────────────────────────────────
  String get _shareDomain {
    final url = widget.shareUrl ?? '';
    if (url.contains('tiktok.com') || url.contains('vt.tiktok.com')) return 'TikTok';
    if (url.contains('youtube.com') || url.contains('youtu.be'))      return 'YouTube';
    if (url.contains('instagram.com'))                                 return 'Instagram';
    if (url.contains('twitter.com') || url.contains('x.com'))         return 'X / Twitter';
    if (url.contains('linkedin.com'))                                  return 'LinkedIn';
    try { return Uri.parse(url).host.replaceFirst('www.', ''); }
    catch (_) { return 'External link'; }
  }

  IconData get _shareIcon {
    final url = widget.shareUrl ?? '';
    if (url.contains('tiktok.com') || url.contains('vt.tiktok.com')) return Icons.music_video;
    if (url.contains('youtube.com') || url.contains('youtu.be'))      return Icons.play_circle_filled;
    if (url.contains('instagram.com'))                                 return Icons.camera_alt;
    return Icons.open_in_new;
  }

  // ── Badge helpers ──────────────────────────────────────────────
  String _badgeLabel() {
    if (_isReel) return 'REEL';
    switch (widget.type) {
      case 'announcement': return 'ANNOUNCEMENT';
      case 'facebook':     return 'FACEBOOK';
      case 'twitter':      return 'TWITTER';
      default:             return 'NEWS';
    }
  }

  Color _badgeFgColor() {
    if (_isReel) return const Color(0xFFB91C1C);
    switch (widget.type) {
      case 'announcement': return const Color(0xFFB91C1C);
      case 'facebook':     return const Color(0xFF1877F2);
      case 'twitter':      return const Color(0xFF000000);
      default:             return const Color(0xFF051C4D);
    }
  }

  Color _badgeBgColor() {
    if (_isReel) return const Color(0xFFFEE2E2);
    switch (widget.type) {
      case 'announcement': return const Color(0xFFFEE2E2);
      case 'facebook':     return const Color(0xFFE7F0FD);
      case 'twitter':      return const Color(0xFFE7E7E7);
      default:             return const Color(0xFFFCE7A1);
    }
  }

  Color _badgeSolidColor() {
    if (_isReel) return const Color(0xFFCC0001);
    switch (widget.type) {
      case 'announcement': return const Color(0xFFCC0001);
      case 'facebook':     return const Color(0xFF1877F2);
      case 'twitter':      return const Color(0xFF000000);
      default:             return const Color(0xFF0A1F6B);
    }
  }

  // ── AI: Summarise ─────────────────────────────────────────────
  Future<void> _generateSummary() async {
    if (_showSummary) {
      setState(() => _showSummary = false);
      return;
    }
    if (_aiSummary != null) {
      setState(() => _showSummary = true);
      return;
    }
    setState(() => _summaryLoading = true);
    try {
      final result = await AiService.summarise(
        title:   widget.title,
        content: widget.fullContent.trim().isNotEmpty
            ? widget.fullContent
            : widget.title,
      );
      if (mounted) {
        setState(() {
          _aiSummary      = result;
          _showSummary    = true;
          _summaryLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _summaryLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ));
      }
    }
  }

  // ── AI: Translate ─────────────────────────────────────────────
  Future<void> _translateTo(AiLanguage lang) async {
    if (_aiSummary == null) return;

    // Toggle off if already showing this language
    if (_translatedLangCode == lang.code && _showTranslation) {
      setState(() => _showTranslation = false);
      return;
    }

    // Reuse cached translation for the same language
    if (_translatedLangCode == lang.code && _translation != null) {
      setState(() => _showTranslation = true);
      return;
    }

    setState(() {
      _translateLoading   = true;
      _translation        = null;
      _translatedLangCode = lang.code;
    });

    try {
      final result = await AiService.translate(
        text:         _aiSummary!,
        languageCode: lang.code,
      );
      if (mounted) {
        setState(() {
          _translation        = result;
          _showTranslation    = true;
          _translateLoading   = false;
          _translatedLangCode = lang.code;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _translateLoading   = false;
          _translatedLangCode = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ));
      }
    }
  }

  // ── AI Panel widget ────────────────────────────────────────────
  Widget _buildAiPanel() {
    // Only show for post types that have readable text content
    final hasContent =
        widget.fullContent.trim().isNotEmpty || widget.title.isNotEmpty;
    if (!hasContent) return const SizedBox.shrink();

    // Decide card styling: translation takes priority over summary colours
    final showCard       = _showSummary;
    final cardText       = (_showTranslation && _translation != null)
        ? _translation!
        : _aiSummary;
    final chosenLang     = kSupportedLanguages
        .cast<AiLanguage?>()
        .firstWhere((l) => l!.code == _translatedLangCode, orElse: () => null);
    final isTranslated   = _showTranslation && chosenLang != null;

    final cardLabel      = isTranslated
        ? '${chosenLang.flag}  ${chosenLang.label}'
        : 'AI Summary';
    final cardLabelColor = isTranslated
        ? const Color(0xFF0891B2)
        : const Color(0xFF7C3AED);
    final cardBgColor    = isTranslated
        ? const Color(0xFFECFEFF)
        : const Color(0xFFF5F3FF);
    final cardBorderColor = isTranslated
        ? const Color(0xFFA5F3FC)
        : const Color(0xFFDDD6FE);
    final cardTextColor  = isTranslated
        ? const Color(0xFF164E63)
        : const Color(0xFF4C1D95);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          // ── Button row ──────────────────────────────────────────
          Row(
            children: [
              // AI Summary button
              _AiChipButton(
                icon:    Icons.auto_awesome_rounded,
                label:   _summaryLoading
                    ? 'Summarising...'
                    : _showSummary
                        ? 'Hide Summary'
                        : 'AI Summary',
                loading: _summaryLoading,
                active:  _showSummary,
                color:   const Color(0xFF7C3AED),
                onTap:   _summaryLoading ? null : _generateSummary,
              ),

              // Translate button — only shown once a summary exists
              if (_aiSummary != null && _showSummary) ...[
                const SizedBox(width: 8),
                PopupMenuButton<AiLanguage>(
                  enabled:    !_translateLoading,
                  offset:     const Offset(0, 36),
                  shape:      RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  elevation:  3,
                  onSelected: _translateTo,
                  itemBuilder: (_) => kSupportedLanguages.map((lang) {
                    final isActive =
                        _translatedLangCode == lang.code && _showTranslation;
                    return PopupMenuItem<AiLanguage>(
                      value: lang,
                      child: Row(
                        children: [
                          Text(lang.flag,
                              style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 10),
                          Text(
                            lang.label,
                            style: TextStyle(
                              fontSize:   14,
                              fontWeight: isActive
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isActive
                                  ? const Color(0xFF0891B2)
                                  : null,
                            ),
                          ),
                          if (isActive) ...[
                            const Spacer(),
                            const Icon(Icons.check_rounded,
                                size: 16, color: Color(0xFF0891B2)),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                  child: _AiChipButton(
                    icon:    Icons.translate_rounded,
                    label:   _translateLoading ? 'Translating...' : 'Translate',
                    loading: _translateLoading,
                    active:  _showTranslation,
                    color:   const Color(0xFF0891B2),
                    onTap:   null, // handled by PopupMenuButton
                  ),
                ),
              ],
            ],
          ),

          // ── Result card (Summary or Translation) ───────────────
          if (showCard && cardText != null) ...[
            const SizedBox(height: 10),
            _AiResultCard(
              icon:        isTranslated
                  ? Icons.translate_rounded
                  : Icons.auto_awesome_rounded,
              label:       cardLabel,
              content:     cardText,
              bgColor:     cardBgColor,
              borderColor: cardBorderColor,
              textColor:   cardTextColor,
              labelColor:  cardLabelColor,
              onDismiss: () => setState(() {
                _showSummary     = false;
                _showTranslation = false;
              }),
            ),
          ],
        ],
      ),
    );
  }

  // ── URL launcher ───────────────────────────────────────────────
  Future<void> _launch(String? url) async {
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      try { await launchUrl(uri, mode: LaunchMode.inAppBrowserView); }
      catch (_) {}
    }
  }

  // ── Reaction row widgets ───────────────────────────────────────
  Widget _reactionRow() {
    final active = _activeReactions;
    if (active.isEmpty) return const SizedBox.shrink();
    final overlap = active.length.clamp(1, 3);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          SizedBox(
            width: overlap * 18.0 + 8,
            height: 24,
            child: Stack(
              children: active.take(3).toList().asMap().entries.map((e) {
                return Positioned(
                  left: e.key * 14.0,
                  child: Container(
                    width: 22, height: 22,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 3,
                      )],
                    ),
                    child: Center(
                      child: Text(_emojiMap[e.value.key]!,
                          style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(width: 4),
          Text(_fmt(_totalReactions),
              style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        ],
      ),
    );
  }

  Widget _dialogReactionRow() {
    final active = _activeReactions;
    if (active.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 12, runSpacing: 6,
        children: active.map((e) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_emojiMap[e.key]!, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 4),
            Text(_fmt(e.value),
                style: TextStyle(fontSize: 13, color: Colors.grey[700])),
          ],
        )).toList(),
      ),
    );
  }

  // ── Author row ─────────────────────────────────────────────────
  Widget _authorRow({bool small = true}) {
    final author   = widget.author;
    final sharedBy = widget.sharedBy;
    if (author == null && sharedBy == null) return const SizedBox.shrink();
    final fontSize = small ? 12.0 : 13.0;

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.person_outline, size: fontSize + 2, color: Colors.grey[500]),
          const SizedBox(width: 4),
          Expanded(
            child: sharedBy != null
                ? RichText(
                    text: TextSpan(
                      style: TextStyle(fontSize: fontSize, color: Colors.grey[600]),
                      children: [
                        const TextSpan(text: 'Shared by '),
                        TextSpan(text: sharedBy,
                            style: const TextStyle(fontWeight: FontWeight.w500)),
                        if (author != null) ...[
                          const TextSpan(text: ' · Original by '),
                          TextSpan(text: author,
                              style: const TextStyle(fontWeight: FontWeight.w500)),
                        ],
                      ],
                    ),
                  )
                : Text(author ?? '',
                    style: TextStyle(
                      fontSize: fontSize,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  // ── Share link card ────────────────────────────────────────────
  Widget _shareLinkCard({bool compact = true}) {
    if (!_isSharePost) return const SizedBox.shrink();
    const color = Color(0xFF6366F1);

    return GestureDetector(
      onTap: () => _launch(widget.shareUrl),
      child: Container(
        margin: EdgeInsets.only(top: compact ? 8 : 12, bottom: compact ? 0 : 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF0F0FF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFCBCBF5)),
        ),
        child: Row(
          children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(_shareIcon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_shareDomain,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: Color(0xFF4338CA))),
                  Text(
                    compact ? 'Tap to open' : (widget.shareUrl ?? ''),
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.open_in_new, size: 16, color: color),
          ],
        ),
      ),
    );
  }

  // ── Image gallery ──────────────────────────────────────────────
  Widget _imageGallery(List<String> imgs) {
    if (imgs.isEmpty) return const SizedBox.shrink();
    if (imgs.length == 1) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: _netImage(imgs[0], fit: BoxFit.contain),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.count(
        crossAxisCount: 2,
        crossAxisSpacing: 6, mainAxisSpacing: 6,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: imgs.map((src) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: _netImage(src, fit: BoxFit.cover),
        )).toList(),
      ),
    );
  }

  Widget _netImage(String src, {BoxFit fit = BoxFit.cover}) =>
      Image.network(
        src,
        fit: fit,
        errorBuilder: (_, __, ___) => Container(
          color: Colors.grey[200],
          child: const Icon(Icons.image, color: Colors.grey),
        ),
      );

  // ── Inline video player widget ─────────────────────────────────
  Widget _inlineVideoPlayer(String videoUrl, {double height = 240}) {
    return _VideoPlayerWidget(videoUrl: videoUrl, height: height);
  }

  // ── Dialogs ────────────────────────────────────────────────────
  void _showReelDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        final screenH = MediaQuery.of(ctx).size.height;
        final maxH    = (screenH * 0.85).clamp(420.0, 700.0);

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFCC0001),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text('REEL',
                            style: TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(widget.date,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[500])),
                      ),
                      if (_activeReactions.isNotEmpty) ...[
                        ..._activeReactions.take(3).map((e) => Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: Text(_emojiMap[e.key]!,
                              style: const TextStyle(fontSize: 14)),
                        )),
                        const SizedBox(width: 4),
                        Text(_fmt(_totalReactions),
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[600])),
                        const SizedBox(width: 6),
                      ],
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 16),
                if (widget.imageUrl != null)
                  ClipRRect(
                    child: Stack(
                      children: [
                        Image.network(
                          widget.imageUrl!,
                          width: double.infinity,
                          height: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            height: 220,
                            color: const Color(0xFFFEF2F2),
                            child: const Icon(Icons.play_circle_outline,
                                size: 64, color: Color(0xFFCC0001)),
                          ),
                        ),
                        Positioned.fill(
                          child: Container(
                            color: Colors.black26,
                            child: const Center(
                              child: CircleAvatar(
                                radius: 32,
                                backgroundColor: Colors.white30,
                                child: Icon(Icons.play_arrow_rounded,
                                    color: Colors.white, size: 40),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    height: 120,
                    color: const Color(0xFFFEF2F2),
                    child: const Center(
                      child: Icon(Icons.play_circle_outline,
                          size: 64, color: Color(0xFFCC0001)),
                    ),
                  ),
                if (!_captionless)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _authorRow(small: false),
                          const SizedBox(height: 6),
                          Text(
                            widget.fullContent,
                            style: TextStyle(
                                fontSize: 14,
                                height: 1.6,
                                color: Colors.grey[800]),
                          ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: ElevatedButton.icon(
                    onPressed: () => _launch(widget.videoUrl),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Watch on Facebook'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFCC0001),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showTwitterVideoDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        final screenH = MediaQuery.of(ctx).size.height;
        final maxH    = (screenH * 0.90).clamp(480.0, 780.0);

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 600, maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text('TWITTER',
                            style: TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(widget.date,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[500])),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _inlineVideoPlayer(widget.videoUrl!, height: 260),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _authorRow(small: false),
                              const SizedBox(height: 8),
                              _dialogReactionRow(),
                              if (!_captionless) ...[
                                Text(
                                  widget.fullContent,
                                  style: TextStyle(
                                      fontSize: 15,
                                      height: 1.6,
                                      color: Colors.grey[800]),
                                ),
                                const SizedBox(height: 12),
                              ],
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _launch(widget.postUrl);
                                },
                                icon: const Icon(Icons.open_in_new, size: 16),
                                label: const Text('Watch on X'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.black,
                                  side: const BorderSide(
                                      color: Colors.black26),
                                  minimumSize:
                                      const Size(double.infinity, 44),
                                  shape: RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius.circular(10)),
                                ),
                              ),
                              const SizedBox(height: 16),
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
  }

  void _showDialog(BuildContext context) {
    final imgs = _allImages;

    showDialog(
      context: context,
      builder: (ctx) {
        final screenH = MediaQuery.of(ctx).size.height;
        final maxH    = (screenH * 0.85).clamp(400.0, 700.0);

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 600, maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          20,
                          widget.title.isNotEmpty ? 20 : 8,
                          48,
                          widget.title.isNotEmpty ? 12 : 8),
                      child: widget.title.isNotEmpty
                          ? Text(
                              widget.title,
                              style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  height: 1.3),
                            )
                          : const SizedBox(height: 28),
                    ),
                    Positioned(
                      top: 8, right: 8,
                      child: IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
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
                        if (imgs.isNotEmpty) ...[
                          _imageGallery(imgs),
                          const SizedBox(height: 4),
                        ],
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(20, 12, 20, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: _badgeSolidColor(),
                                      borderRadius:
                                          BorderRadius.circular(4),
                                    ),
                                    child: Text(_badgeLabel(),
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 0.5)),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(widget.date,
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey[600])),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _authorRow(small: false),
                              const SizedBox(height: 8),
                              _dialogReactionRow(),
                              if (!_captionless)
                                Text(
                                  widget.fullContent,
                                  style: TextStyle(
                                      fontSize: 15,
                                      height: 1.6,
                                      color: Colors.grey[800]),
                                )
                              else if (widget.sharedBy != null)
                                Text(
                                  '(No caption)',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontStyle: FontStyle.italic,
                                      color: Colors.grey[400]),
                                ),
                              _shareLinkCard(compact: false),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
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
  }

  // ── Build ──────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    VoidCallback? onTap;
    if (_isReel) {
      onTap = () => _showReelDialog(context);
    } else if (_isEmptyPost) {
      onTap = () => _launch(_fbPostUrl ?? widget.embedUrl);
    } else if (_isTwitterVideo) {
      onTap = () => _showTwitterVideoDialog(context);
    } else {
      onTap = () => _showDialog(context);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit:  (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: _hovered
              ? [BoxShadow(
                  color: Colors.black.withValues(alpha: 0.09),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                )]
              : [],
        ),
        child: Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          color: _hovered ? const Color(0xFFFAF8F3) : Colors.white,
          child: InkWell(
            hoverColor: Colors.transparent,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                // ── Cover image / video thumbnail ──────────────────
                if (widget.imageUrl != null)
                  Stack(
                    children: [
                      Image.network(
                        widget.imageUrl!,
                        width: double.infinity,
                        height: 180,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          height: 180,
                          color: Colors.grey[300],
                          child: const Icon(Icons.image,
                              size: 50, color: Colors.grey),
                        ),
                      ),
                      if (_allImages.length > 1 && !_isReel)
                        Positioned(
                          bottom: 8, right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.photo_library,
                                    size: 14, color: Colors.white),
                                const SizedBox(width: 4),
                                Text('${_allImages.length}',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      if (_isReel)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.45),
                                ],
                              ),
                            ),
                            child: const Center(
                              child: CircleAvatar(
                                radius: 28,
                                backgroundColor: Colors.white24,
                                child: Icon(Icons.play_arrow_rounded,
                                    color: Colors.white, size: 36),
                              ),
                            ),
                          ),
                        ),
                      if (_isTwitterVideo) ...[
                        Positioned.fill(
                          child: Container(
                            color: Colors.black38,
                            child: const Center(
                              child: CircleAvatar(
                                radius: 28,
                                backgroundColor: Colors.black54,
                                child: Icon(Icons.play_arrow_rounded,
                                    color: Colors.white, size: 36),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 8, right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_circle_outline,
                                    size: 12, color: Colors.white),
                                SizedBox(width: 4),
                                Text('Video',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                if (_isReel && widget.imageUrl == null)
                  Container(
                    height: 100,
                    color: const Color(0xFFFEF2F2),
                    child: const Center(
                      child: Icon(Icons.play_circle_outline,
                          size: 48, color: Color(0xFFCC0001)),
                    ),
                  ),

                // ── Card body ──────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _badgeBgColor(),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(_badgeLabel(),
                                style: TextStyle(
                                    fontSize: 10,
                                    color: _badgeFgColor(),
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.5)),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.access_time,
                              size: 14, color: Colors.grey[600]),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(widget.date,
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey[600]),
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),

                      _authorRow(),
                      const SizedBox(height: 8),

                      if (widget.title.isNotEmpty) ...[
                        Text(
                          widget.title,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              height: 1.3),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                      ],

                      if (!_captionless)
                        Text(
                          widget.excerpt,
                          style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[600],
                              height: 1.4),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),

                      _shareLinkCard(compact: true),
                      _reactionRow(),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Text(
                            _isReel
                                ? 'Watch on Facebook'
                                : _isEmptyPost
                                    ? 'View on Facebook'
                                    : _isTwitterVideo
                                        ? 'Play video'
                                        : 'Read more',
                            style: TextStyle(
                                fontSize: 14,
                                color: _isReel
                                    ? const Color(0xFFCC0001)
                                    : _isEmptyPost
                                        ? const Color(0xFF1877F2)
                                        : Theme.of(context).primaryColor,
                                fontWeight: FontWeight.w500),
                          ),
                          Icon(
                            (_isReel || _isEmptyPost)
                                ? Icons.open_in_new
                                : _isTwitterVideo
                                    ? Icons.play_circle_outline
                                    : Icons.chevron_right,
                            size: 16,
                            color: _isReel
                                ? const Color(0xFFCC0001)
                                : _isEmptyPost
                                    ? const Color(0xFF1877F2)
                                    : Theme.of(context).primaryColor,
                          ),
                          const Spacer(),
                          if (widget.showBookmarkButton)
                            GestureDetector(
                              onTap: _toggleBookmark,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: Icon(
                                  _isBookmarked
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  key: ValueKey(_isBookmarked),
                                  size: 22,
                                  color: _isBookmarked
                                      ? const Color(0xFF0A1F6B)
                                      : Colors.grey.shade400,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                // ── AI Summary + Translate panel ───────────────────
                _buildAiPanel(),

                // ── Like & Comment bar ─────────────────────────────
                if ((widget.type == 'facebook' || widget.type == 'twitter') &&
                    widget.postId != null)
                  _LikeCommentBar(
                    likeCount:    _likeCount,
                    liked:        _liked,
                    commentCount: _commentCount,
                    onLike:       _toggleLike,
                    onComment:    _openComments,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Self-contained inline video player ───────────────────────────────────────
class _VideoPlayerWidget extends StatefulWidget {
  final String videoUrl;
  final double height;

  const _VideoPlayerWidget({
    required this.videoUrl,
    this.height = 240,
  });

  @override
  State<_VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<_VideoPlayerWidget> {
  VideoPlayerController? _ctrl;
  bool _initialised  = false;
  bool _error        = false;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final uri = Uri.tryParse(widget.videoUrl);
    if (uri == null) {
      if (mounted) setState(() => _error = true);
      return;
    }
    try {
      final ctrl = VideoPlayerController.networkUrl(uri);
      await ctrl.initialize();
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      _ctrl = ctrl;
      setState(() => _initialised = true);
      _ctrl!.play();
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    setState(() {
      ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
      _showControls = true;
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && ctrl.value.isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error) {
      return Container(
        height: widget.height,
        color: Colors.black,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: Colors.white54, size: 40),
              SizedBox(height: 8),
              Text('Could not load video',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
            ],
          ),
        ),
      );
    }

    if (!_initialised || _ctrl == null) {
      return Container(
        height: widget.height,
        color: Colors.black,
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white54),
        ),
      );
    }

    return GestureDetector(
      onTap: _togglePlay,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: widget.height,
            color: Colors.black,
            child: Center(
              child: AspectRatio(
                aspectRatio: _ctrl!.value.aspectRatio,
                child: VideoPlayer(_ctrl!),
              ),
            ),
          ),
          if (_showControls || !_ctrl!.value.isPlaying)
            AnimatedOpacity(
              opacity: (_showControls || !_ctrl!.value.isPlaying) ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 250),
              child: Container(
                width: 56, height: 56,
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _ctrl!.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            ),
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _ctrl!,
              builder: (_, value, __) {
                final total    = value.duration.inMilliseconds;
                final pos      = value.position.inMilliseconds;
                final progress = total > 0 ? pos / total : 0.0;
                return LinearProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  backgroundColor: Colors.white24,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Colors.white),
                  minHeight: 3,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── LikeCommentBar ─────────────────────────────────────────────────────────
class _LikeCommentBar extends StatelessWidget {
  final int  likeCount;
  final bool liked;
  final int  commentCount;
  final VoidCallback onLike;
  final VoidCallback onComment;

  const _LikeCommentBar({
    required this.likeCount,
    required this.liked,
    required this.commentCount,
    required this.onLike,
    required this.onComment,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {},
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          children: [
            GestureDetector(
              onTap: onLike,
              child: Row(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(liked),
                      color: liked ? Colors.red : Colors.grey[500],
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    likeCount > 0 ? _fmt(likeCount) : 'Like',
                    style: TextStyle(
                      fontSize: 13,
                      color: liked ? Colors.red : Colors.grey[500],
                      fontWeight:
                          liked ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            GestureDetector(
              onTap: onComment,
              child: Row(
                children: [
                  Icon(Icons.chat_bubble_outline_rounded,
                      color: Colors.grey[500], size: 19),
                  const SizedBox(width: 4),
                  Text(
                    commentCount > 0 ? _fmt(commentCount) : 'Comment',
                    style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fmt(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000)    return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }
}

// ── AI Chip Button ──────────────────────────────────────────────────────────
class _AiChipButton extends StatelessWidget {
  final IconData      icon;
  final String        label;
  final bool          loading;
  final bool          active;
  final Color         color;
  final VoidCallback? onTap;

  const _AiChipButton({
    required this.icon,
    required this.label,
    required this.loading,
    required this.active,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg     = active ? color : Colors.white;
    final fg     = active ? Colors.white : color;
    final border = active ? color : color.withValues(alpha: 0.4);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color:        bg,
          borderRadius: BorderRadius.circular(20),
          border:       Border.all(color: border, width: 1.4),
          boxShadow: active
              ? [BoxShadow(
                  color:      color.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset:     const Offset(0, 2),
                )]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            loading
                ? SizedBox(
                    width: 14, height: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: fg),
                  )
                : Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize:   12,
                fontWeight: FontWeight.w600,
                color:      fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── AI Result Card ──────────────────────────────────────────────────────────
class _AiResultCard extends StatelessWidget {
  final IconData     icon;
  final String       label;
  final String       content;
  final Color        bgColor;
  final Color        borderColor;
  final Color        textColor;
  final Color        labelColor;
  final VoidCallback onDismiss;

  const _AiResultCard({
    required this.icon,
    required this.label,
    required this.content,
    required this.bgColor,
    required this.borderColor,
    required this.textColor,
    required this.labelColor,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve:    Curves.easeOut,
      child: Container(
        width:   double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color:        bgColor,
          borderRadius: BorderRadius.circular(10),
          border:       Border.all(color: borderColor, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: labelColor),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize:     11,
                    fontWeight:   FontWeight.bold,
                    color:        labelColor,
                    letterSpacing: 0.3,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: onDismiss,
                  child: Icon(Icons.close_rounded,
                      size: 15, color: labelColor),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              content,
              style:
                  TextStyle(fontSize: 13, color: textColor, height: 1.55),
            ),
          ],
        ),
      ),
    );
  }
}