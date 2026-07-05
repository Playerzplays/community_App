import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
 
Future<String> getAuthToken() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString('auth_token') ?? '';
}

// ─────────────────────────────────────────────────────────────────
//  Brand colors — Malaysia theme
// ─────────────────────────────────────────────────────────────────
//
//  Inspired by the Jalur Gemilang (navy, red, gold). Used as the
//  app-wide accent palette; see ThemeData below for where these are
//  wired into the primary/secondary/error slots.
//
const kColorNavy       = Color(0xFF0A1F6B); // primary brand color
const kColorNavyDark   = Color(0xFF051C4D); // secondary / pressed states
const kColorGold       = Color(0xFFD4A017); // accent / highlights / borders
const kColorGoldLight  = Color(0xFFFDF3D9); // light gold tint (default fills)
const kColorGoldMid    = Color(0xFFFCE7A1); // medium gold tint (hover/selected fills)
const kColorFlagRed    = Color(0xFFCC0001); // alerts / emergency / errors
const kColorWarmBg     = Color(0xFFFAF8F3); // warm off-white background

// ─────────────────────────────────────────────────────────────────
//  App-wide configuration
// ─────────────────────────────────────────────────────────────────
//
//  HOW TO SET YOUR BASE URL:
//  • Android Emulator  → use 'http://10.0.2.2:8000'
//  • iOS Simulator     → use 'http://127.0.0.1:8000'
//  • Physical Device   → use your PC's LAN IP, e.g. 'http://192.168.0.123:8000'
//    (run `ipconfig` on Windows or `ifconfig` on Mac/Linux to find it)
//
const String kBaseUrl = 'https://ekita-web.onrender.com';
const String smBaseUrl = 'https://icetech.my';
// const String kBaseUrl = 'https://ekita-web.onrender.com';
// const String kBaseUrl = 'http://10.0.2.2:8000';
// ─────────────────────────────────────────────────────────────────
//  Text sanitisation
// ─────────────────────────────────────────────────────────────────
//
//  Flutter's canvas layer requires well-formed UTF-16 strings.
//  API responses can contain lone surrogate code units (U+D800–U+DFFF)
//  that cause: ArgumentError: string is not well-formed UTF-16
//
//  Call sanitizeText() on any string from an external source before
//  passing it to a Text() or RichText() widget.
//
String sanitizeText(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final buf = StringBuffer();
  final units = raw.codeUnits;
  for (int i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      // High surrogate — valid only if followed by a low surrogate
      if (i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
        buf.writeCharCode(u);
      } else {
        buf.writeCharCode(0xFFFD); // lone high surrogate → replacement char
      }
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      // Low surrogate — valid only if preceded by a high surrogate
      if (i > 0 && units[i - 1] >= 0xD800 && units[i - 1] <= 0xDBFF) {
        buf.writeCharCode(u);
      } else {
        buf.writeCharCode(0xFFFD); // lone low surrogate → replacement char
      }
    } else {
      buf.writeCharCode(u);
    }
  }
  return buf.toString();
}
