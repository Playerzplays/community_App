import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HistoryService {
  static const _eventsKeySuffix = 'attended_events';
  static const _pollsKeySuffix  = 'voted_polls';

  /// Returns the current Firebase user's UID, or 'anonymous' as a fallback.
  static String get _uid =>
      FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';

  /// SharedPreferences keys are scoped to the logged-in user's UID so that
  /// different accounts on the same device never share history.
  static String get _eventsKey => '${_uid}_$_eventsKeySuffix';
  static String get _pollsKey  => '${_uid}_$_pollsKeySuffix';

  // ── Events ────────────────────────────────────────────────────────────────

  static Future<List<Map<String, String>>> getAttendedEvents() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_eventsKey) ?? [];
    return raw
        .map((e) => Map<String, String>.from(jsonDecode(e)))
        .toList()
        .reversed
        .toList();
  }

  static Future<void> addAttendedEvent({
    required String id,
    required String title,
    required String region,
    required String date,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_eventsKey) ?? [];
    final existing = raw.map((e) => jsonDecode(e) as Map).toList();
    if (existing.any((e) => e['id'] == id)) return;
    raw.add(jsonEncode({
      'id':       id,
      'title':    title,
      'region':   region,
      'date':     date,
      'saved_at': DateTime.now().toIso8601String(),
    }));
    await prefs.setStringList(_eventsKey, raw);
  }

  static Future<void> removeAttendedEvent(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_eventsKey) ?? [];
    raw.removeWhere((e) => (jsonDecode(e) as Map)['id'] == id);
    await prefs.setStringList(_eventsKey, raw);
  }

  static Future<Set<String>> getAttendingEventIds() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_eventsKey) ?? [];
    return raw.map((e) => (jsonDecode(e) as Map)['id'] as String).toSet();
  }

  // ── Polls ─────────────────────────────────────────────────────────────────

  static Future<List<Map<String, String>>> getVotedPolls() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_pollsKey) ?? [];
    return raw
        .map((e) => Map<String, String>.from(
              (jsonDecode(e) as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              ),
            ))
        .toList()
        .reversed
        .toList();
  }

  static Future<void> addVotedPoll({
    required String id,
    required String title,
    Map<String, String>? answers,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_pollsKey) ?? [];
    final existing = raw.map((e) => jsonDecode(e) as Map).toList();
    if (existing.any((e) => e['id'] == id)) return;
    raw.add(jsonEncode({
      'id':       id,
      'title':    title,
      'answers':  answers ?? <String, String>{},
      'saved_at': DateTime.now().toIso8601String(),
    }));
    await prefs.setStringList(_pollsKey, raw);
  }

  static Future<Set<String>> getVotedPollIds() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_pollsKey) ?? [];
    return raw.map((e) => (jsonDecode(e) as Map)['id'] as String).toSet();
  }

  /// Returns the user's saved answers for a poll (questionId -> optionId),
  /// or null if the user has not voted on this poll.
  static Future<Map<String, String>?> getVotedPollAnswers(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_pollsKey) ?? [];
    for (final e in raw) {
      final map = jsonDecode(e) as Map;
      if (map['id'] == id) {
        final answers = map['answers'];
        if (answers is Map) {
          return Map<String, String>.from(
            answers.map((k, v) => MapEntry(k.toString(), v.toString())),
          );
        }
        return <String, String>{};
      }
    }
    return null;
  }
}