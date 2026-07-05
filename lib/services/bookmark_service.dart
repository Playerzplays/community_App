import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Handles bookmarks for news articles.
/// Data is stored locally using SharedPreferences, scoped per Firebase user UID.
/// An in-memory cache of bookmarked IDs is kept so UI reads are synchronous
/// — no async delay means the bookmark icon always reflects the correct state.
class BookmarkService {
  static const _baseKey = 'news_bookmarks';

  // ── In-memory cache ─────────────────────────────────────────────
  // Keyed by the storage key (which includes the UID), so switching
  // accounts automatically uses a different cache entry.
  static final Map<String, Set<String>> _cache = {};
  static bool _cacheLoaded = false;

  static String get _key {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null ? '${_baseKey}_$uid' : _baseKey;
  }

  /// Ensures the in-memory cache is populated for the current user.
  static Future<void> _ensureCache() async {
    final key = _key;
    if (_cacheLoaded && _cache.containsKey(key)) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(key) ?? [];
    _cache[key] = raw
        .map((e) => (jsonDecode(e) as Map)['id'] as String)
        .toSet();
    _cacheLoaded = true;
  }

  /// Call this on sign-in or sign-out to reset the cache.
  static void clearCache() {
    _cache.clear();
    _cacheLoaded = false;
  }

  // ── Bookmark helpers ────────────────────────────────────────────

  /// Returns all bookmarked articles (newest first).
  static Future<List<Map<String, dynamic>>> getBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? [];
    return raw
        .map((e) => Map<String, dynamic>.from(jsonDecode(e)))
        .toList()
        .reversed
        .toList();
  }

  /// Returns the set of bookmarked article IDs (uses cache after first load).
  static Future<Set<String>> getBookmarkedIds() async {
    await _ensureCache();
    return Set.unmodifiable(_cache[_key] ?? {});
  }

  /// Returns true if article [id] is bookmarked.
  /// Synchronous after first load — safe to call in initState.
  static Future<bool> isBookmarked(String id) async {
    await _ensureCache();
    return _cache[_key]?.contains(id) ?? false;
  }

  /// Adds an article to bookmarks. Does nothing if already bookmarked.
  static Future<void> addBookmark(Map<String, dynamic> article) async {
    final key = _key;
    await _ensureCache();
    if (_cache[key]?.contains(article['id']) == true) return;

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(key) ?? [];
    raw.add(jsonEncode({
      ...article,
      'saved_at': DateTime.now().toIso8601String(),
    }));
    await prefs.setStringList(key, raw);

    // Update cache
    _cache.putIfAbsent(key, () => {}).add(article['id'] as String);
  }

  /// Removes an article from bookmarks.
  static Future<void> removeBookmark(String id) async {
    final key = _key;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(key) ?? [];
    raw.removeWhere((e) => (jsonDecode(e) as Map)['id'] == id);
    await prefs.setStringList(key, raw);

    // Update cache
    _cache[key]?.remove(id);
  }

  /// Toggles bookmark state. Returns true if now bookmarked.
  static Future<bool> toggleBookmark(Map<String, dynamic> article) async {
    final bookmarked = await isBookmarked(article['id'] as String);
    if (bookmarked) {
      await removeBookmark(article['id'] as String);
      return false;
    } else {
      await addBookmark(article);
      return true;
    }
  }
}