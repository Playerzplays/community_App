import 'dart:convert';
import 'package:http/http.dart' as http;

const String _kGroqApiKey = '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';

const String _kGroqUrl =
    'https://api.groq.com/openai/v1/chat/completions';

// ── Language model ────
class AiLanguage {
  final String code;
  final String label;
  final String flag;
  const AiLanguage({
    required this.code,
    required this.label,
    required this.flag,
  });
}

// Supported languages shown in the translate picker.
const List<AiLanguage> kSupportedLanguages = [
  AiLanguage(code: 'en', label: 'English',       flag: '🇬🇧'),
  AiLanguage(code: 'ms', label: 'Bahasa Melayu', flag: '🇲🇾'),
  AiLanguage(code: 'zh', label: '中文 (简体)',      flag: '🇨🇳'),
];

// ── Service class ────
class AiService {

  // ── Internal: call Groq API ────
  static Future<String> _call(String prompt) async {
    if (_kGroqApiKey.isEmpty) {
      throw Exception('Groq API key not set.');
    }

    final res = await http
        .post(
          Uri.parse(_kGroqUrl),
          headers: {
            'Content-Type':  'application/json',
            'Authorization': 'Bearer $_kGroqApiKey',
          },
          body: jsonEncode({
            'model': 'llama-3.3-70b-versatile',
            'messages': [
              {'role': 'user', 'content': prompt}
            ],
            'max_tokens':  300,
            'temperature': 0.3,
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final text = data['choices']?[0]?['message']?['content'];
      if (text is String && text.trim().isNotEmpty) return text.trim();
      throw Exception('Empty response from Groq.');
    }

    // Surface a readable error message
    try {
      final err = jsonDecode(res.body);
      final msg = err['error']?['message'] ?? res.body;
      throw Exception('Groq error (${res.statusCode}): $msg');
    } catch (_) {
      throw Exception('Groq error (${res.statusCode})');
    }
  }

  // ── Public: Summarise ───
  /// Returns a 2–3 sentence summary written in the SAME language as the source.
  static Future<String> summarise({
    required String title,
    required String content,
  }) async {
    final body = content.trim().isEmpty ? title : content;
    final prompt = '''
You are a community news assistant for a Malaysian civic app called e-KITA.

Summarise the following news or announcement in 2-3 concise sentences.
- Use the SAME language as the source text (English, Malay, or Chinese).
- Focus on key facts: who, what, when, where.
- Do NOT add opinions or extra context.
- Output ONLY the summary, no heading or labels.

Title: $title
Content: $body
''';
    return _call(prompt);
  }

  // ── Public: Translate ───
  /// Translates [text] into the language identified by [languageCode].
  /// NOTE: This is designed to translate the AI summary, not the full article.
  static Future<String> translate({
    required String text,
    required String languageCode,
  }) async {
    final langName = kSupportedLanguages
        .firstWhere(
          (l) => l.code == languageCode,
          orElse: () => const AiLanguage(code: 'en', label: 'English', flag: ''),
        )
        .label;

    final prompt = '''
You are a professional translator for a Malaysian civic community app.

Translate the following text into $langName accurately and naturally.
- Preserve the original meaning and tone.
- Output ONLY the translated text — no heading, no explanation, no labels.

Text:
$text
''';
    return _call(prompt);
  }
}
