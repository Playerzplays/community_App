import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'screens/userAuth/login_screen.dart';
import 'screens/notifications_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'firebase_options.dart';
import 'services/backpack_service.dart';

// Handle background messages (Android only)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

// Global navigator key
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Holds a pending tab for cold-start (app was killed, user tapped notification).
int? pendingNotificationTab;

/// ValueNotifier that MainScreen listens to for tab switches triggered by
/// notification taps. Using ValueNotifier instead of Flutter Notification
/// because Notification.dispatch() bubbles UP the tree (to ancestors), but
/// the listener is BELOW (a descendant) — so it never fires. ValueNotifier
/// has no such constraint.
///   -1  → open NotificationsScreen
///   0–3 → switch to that bottom-nav tab index
final ValueNotifier<int?> tabSwitchNotifier = ValueNotifier<int?>(null);

/// Maps the FCM 'type' field (sent by Laravel) to a tab index.
///   info / emergency    → -1 (open NotificationsScreen)
///   news / announcement → 0  (Home tab)
///   event               → 1  (Events tab)
///   poll                → 2  (Polls tab)
///   aid                 → 3  (More tab)
int tabForType(String type) {
  switch (type) {
    case 'info':
    case 'emergency': return -1;
    case 'event':     return 1;
    case 'poll':      return 2;
    case 'aid':       return 3;
    default:          return 0;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Pre-load backpack prizes from SharedPreferences
  await BackpackService().init();

  // FirebaseMessaging is disabled on iOS to avoid known crashes, and on web
  // (web push requires separate service-worker + VAPID key setup that's out
  // of scope for this test build).
  // All push-notification wiring below is Android-only.
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    // Cold-start: app was terminated, user tapped a notification
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      final type = initialMessage.data['type'] as String? ?? '';
      pendingNotificationTab = tabForType(type);
      debugPrint('Cold-start notification – type: $type → tab $pendingNotificationTab');
    }

    // Background-start: app was in background, user tapped a notification
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      final type = message.data['type'] as String? ?? '';
      final tab  = tabForType(type);
      debugPrint('Background notification tapped – type: $type → tab $tab');

      navigatorKey.currentState?.popUntil((route) => route.isFirst);
      Future.delayed(const Duration(milliseconds: 200), () {
        if (tab == -1) {
          navigatorKey.currentState?.push(MaterialPageRoute(
            builder: (_) => const NotificationsScreen(),
          ));
        } else {
          tabSwitchNotifier.value = tab;
        }
      });
    });
  }

  runApp(const CommunityApp());
}

class CommunityApp extends StatelessWidget {
  const CommunityApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'e-KITA Community App',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: ThemeData(
        primaryColor: const Color(0xFF0A1F6B),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0A1F6B),
          primary: const Color(0xFF0A1F6B),
          secondary: const Color(0xFF051C4D),
          error: const Color(0xFFCC0001),
          surface: const Color(0xFFFAF8F3),
        ),
        scaffoldBackgroundColor: const Color(0xFFFAF8F3),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.grey.shade200),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0A1F6B),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            elevation: 0,
          ),
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}