import 'package:flutter/material.dart';
import '../config.dart';
import '../services/bookmark_service.dart';
import '../widgets/news_card.dart';

class SavedScreen extends StatefulWidget {
  const SavedScreen({Key? key}) : super(key: key);

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  List<Map<String, dynamic>> _bookmarks = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final bookmarks = await BookmarkService.getBookmarks();
    if (mounted) {
      setState(() {
        _bookmarks = bookmarks;
        _loading = false;
      });
    }
  }

  Future<void> _removeBookmark(String id) async {
    await BookmarkService.removeBookmark(id);
    setState(() => _bookmarks.removeWhere((a) => a['id'] == id));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bookmark removed')),
      );
    }
  }

  Widget _buildBookmarksTab() {
    if (_bookmarks.isEmpty) {
      return const _EmptyState(
        icon: Icons.bookmark_border_rounded,
        title: 'No Bookmarks Yet',
        message: 'Tap the bookmark icon on any news card to save it here.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _bookmarks.length,
      itemBuilder: (_, i) {
        final article = _bookmarks[i];
        final id = article['id'] as String?;

        return Stack(
          children: [
            NewsCard(
              key: ValueKey(id ?? 'bookmark_$i'),
              title: sanitizeText(article['title'] as String?),
              excerpt: (() {
                final content = sanitizeText(article['content'] as String?);
                if (content.length > 120) {
                  return '${content.substring(0, 120)}...';
                }
                return content;
              })(),
              fullContent: sanitizeText(article['content'] as String?),
              date: article['date'] as String? ?? '',
              type: article['type'] as String? ?? 'news',
              imageUrl: article['image'] as String?,
              showBookmarkButton: false,
            ),
            if (id != null)
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: () => _removeBookmark(id),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.9),
                      shape: BoxShape.circle,
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.bookmark_remove_rounded,
                          color: Color(0xFF0A1F6B), size: 20),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved Bookmarks',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
      ),
      body: _buildBookmarksTab(),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(message,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}