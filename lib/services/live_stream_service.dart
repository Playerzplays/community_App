import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import 'wallet_service.dart';

/// Converts an empty string to null; non-empty strings pass through.
extension _NullIfEmpty on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// Thrown by [LiveStreamService.sendGift] when the server returns 402.
class InsufficientCoinsException implements Exception {
  @override
  String toString() => 'Insufficient coins';
}

/// Thrown by [LiveStreamService.sendGift] when the server returns 422
/// with code == 'no_recipients' (no one else is in the live stream).
class NoRecipientsException implements Exception {
  @override
  String toString() => 'No recipients in the live stream';
}

// ─────────────────────────────────────────────────────────────────────────────
//  LiveUser
// ─────────────────────────────────────────────────────────────────────────────

class LiveUser {
  final String uid;
  final String name;
  final String? avatar;
  final bool isBroadcaster;
  bool micApproved;
  bool camApproved;
  bool handRaised;
  bool isMicMuted;

  LiveUser({
    required this.uid,
    required this.name,
    this.avatar,
    this.isBroadcaster = false,
    this.micApproved   = false,
    this.camApproved   = false,
    this.handRaised    = false,
    this.isMicMuted    = false,
  });

  factory LiveUser.fromJson(Map<String, dynamic> j) => LiveUser(
        uid:           j['uid']?.toString()  ?? '',
        name:          j['name']  as String? ?? 'User',
        avatar:        j['avatar'] as String?,
        isBroadcaster: j['is_broadcaster'] == true,
        micApproved:   j['mic_approved']   == true,
        camApproved:   j['cam_approved']   == true,
        handRaised:    j['hand_raised']    == true,
        isMicMuted:    j['mic_muted']      == true,
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  ChatMessage
// ─────────────────────────────────────────────────────────────────────────────

class ChatMessage {
  final String  userId;
  final String  userName;
  final String? userAvatar;
  final String  text;
  final DateTime time;
  final bool isSystem;

  ChatMessage({
    required this.userId,
    required this.userName,
    this.userAvatar,
    required this.text,
    DateTime? time,
    this.isSystem = false,
  }) : time = time ?? DateTime.now();
}

// ─────────────────────────────────────────────────────────────────────────────
//  GiftAnimation — resolved animation descriptor from server broadcast payload
//
//  type == 'svga'   → play SVGA at [url]
//  type == 'vap'    → VAP compositor: [url] (MP4) + [configUrl] (JSON with
//                     aFrame/rgbFrame coordinates for alpha compositing)
//  type == 'static' → show PNG thumbnail only
// ─────────────────────────────────────────────────────────────────────────────

class GiftAnimation {
  final String  type;           // 'svga' | 'vap' | 'static'
  final String  url;
  final String? configUrl;      // VAP config: remote URL to fetch
  final String? configJsonStr;  // VAP config: inline JSON (pc_dynamic_vap_config)

  const GiftAnimation({
    required this.type,
    required this.url,
    this.configUrl,
    this.configJsonStr,
  });

  bool get isSvga   => type == 'svga'   && url.isNotEmpty;
  bool get isVap    => type == 'vap'    && url.isNotEmpty;
  bool get isStatic => type == 'static' || url.isEmpty;

  factory GiftAnimation.fromMap(Map<String, dynamic> m, {String? fallbackConfigUrl}) {
    // pc_dynamic_vap_config may be an inline JSON string (starts with '{')
    // or a remote URL. Split into separate fields so the player can use the
    // JSON directly without a network round-trip.
    final raw = (m['pc_dynamic_vap_config'] as String?)?.nullIfEmpty;
    final String? inlineJson = (raw != null && raw.trimLeft().startsWith('{')) ? raw : null;
    final String? remoteRaw  = (raw != null && inlineJson == null) ? raw : null;

    // Also detect if the fallback itself is inline JSON (GiftItem.vapConfigUrl)
    final fallbackIsJson = fallbackConfigUrl != null &&
        fallbackConfigUrl.trimLeft().startsWith('{');

    final configUrl =
        (m['config']     as String?)?.nullIfEmpty ??
        (m['config_url'] as String?)?.nullIfEmpty ??
        remoteRaw ??
        (fallbackIsJson ? null : fallbackConfigUrl?.nullIfEmpty);

    return GiftAnimation(
      type:          m['type'] as String? ?? 'static',
      url:           m['url']  as String? ?? '',
      configUrl:     configUrl,
      configJsonStr: inlineJson ?? (fallbackIsJson ? fallbackConfigUrl : null),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  GiftItem — a single entry from the server gift catalogue
//
//  Populated entirely from GET /api/live/gifts — no hardcoded values here.
//
//  Animation priority (from server's resolveAnimation):
//    1. svgaUrl  → plays transparently via SVGA renderer
//    2. vapUrl   → VAP MP4 with alpha compositor (needs vapConfigUrl)
//    3. imageUrl → static PNG fallback
// ─────────────────────────────────────────────────────────────────────────────

class GiftItem {
  final String  id;            // slug from DB, e.g. 'gift-1249'
  final String  name;
  final String  imageUrl;
  final String? svgaUrl;
  final String? vapUrl;
  final String? vapConfigUrl;
  final String  fallbackEmoji;
  final int     coins;
  final int     broadcastLevel;
  final String? bannerResource;
  final String? bannerText;

  const GiftItem({
    required this.id,
    required this.name,
    required this.imageUrl,
    this.svgaUrl,
    this.vapUrl,
    this.vapConfigUrl,
    this.fallbackEmoji = '🎁',
    required this.coins,
    this.broadcastLevel = 0,
    this.bannerResource,
    this.bannerText,
  });

  bool get hasAnimation =>
      (svgaUrl != null && svgaUrl!.isNotEmpty) ||
      (vapUrl  != null && vapUrl!.isNotEmpty);

  bool get hasSvga => svgaUrl != null && svgaUrl!.isNotEmpty;
  bool get hasVap  => vapUrl  != null && vapUrl!.isNotEmpty;

  /// Resolve a [GiftAnimation] from the server broadcast payload's
  /// `animation` object.  Falls back to local catalogue fields if absent.
  GiftAnimation resolveAnimation({Map<String, dynamic>? serverAnimation}) {
    if (serverAnimation != null && serverAnimation['type'] != null) {
      // Pass the local vapConfigUrl as a fallback so that even if the broadcast
      // payload omits the config key, the URL from the catalogue is used.
      // Without this, VAP gifts would fall back to the crop fallback because
      // _VapPainter never receives the aFrame/rgbFrame coordinates.
      return GiftAnimation.fromMap(
        serverAnimation,
        fallbackConfigUrl: vapConfigUrl,
      );
    }
    if (hasSvga) return GiftAnimation(type: 'svga', url: svgaUrl!);
    if (hasVap) {
      final vc = vapConfigUrl; // local copy enables null promotion in all Dart versions
      final isJson = vc != null && vc.trimLeft().startsWith('{');
      return GiftAnimation(
        type: 'vap',
        url:  vapUrl!,
        configUrl:     isJson ? null : vc,
        configJsonStr: isJson ? vc   : null,
      );
    }
    return GiftAnimation(type: 'static', url: imageUrl);
  }

  factory GiftItem.fromJson(Map<String, dynamic> j) {
    // animation block from server (may or may not be present)
    final anim = j['animation'] as Map<String, dynamic>?;
    final animType = anim?['type'] as String? ?? '';
    final animUrl  = anim?['url']  as String? ?? '';

    // Derive svgaUrl / vapUrl from the animation block or direct fields
    String? svgaUrl;
    String? vapUrl;
    String? vapConfigUrl;

    if (animType == 'svga' && animUrl.isNotEmpty) {
      svgaUrl = animUrl;
    } else if (animType == 'vap' && animUrl.isNotEmpty) {
      vapUrl       = animUrl;
      vapConfigUrl = anim?['config'] as String?;
    }

    // Also allow raw fields as fallback
    final rawSvga = j['dynamic_resource']     as String? ?? '';
    final rawVap  = j['dynamic_vap_resource'] as String? ?? '';
    final rawConf = j['pc_dynamic_vap_config'] as String? ?? '';

    svgaUrl      ??= rawSvga.isNotEmpty ? rawSvga : null;
    vapUrl       ??= rawVap.isNotEmpty  ? rawVap  : null;
    vapConfigUrl ??= rawConf.isNotEmpty ? rawConf : null;

    return GiftItem(
      id:             j['slug']           as String? ?? '',
      name:           j['name']           as String? ?? '',
      imageUrl:       j['static_resource'] as String? ?? '',
      svgaUrl:        svgaUrl,
      vapUrl:         vapUrl,
      vapConfigUrl:   vapConfigUrl,
      fallbackEmoji:  j['fallback_emoji'] as String? ?? '🎁',
      coins:          (j['coins']          as num?)?.toInt() ?? 0,
      broadcastLevel: (j['broadcast_level'] as num?)?.toInt() ?? 0,
      bannerResource: j['banner_resource'] as String?,
      bannerText:     j['banner_text']     as String?,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  LiveStreamService
// ─────────────────────────────────────────────────────────────────────────────

class LiveStreamService {
  static final LiveStreamService _i = LiveStreamService._();
  factory LiveStreamService() => _i;
  LiveStreamService._();

  // ── WebSocket — live channel ─────────────────────────────────────
  WebSocketChannel? _ws;
  bool _wsConnected  = false;
  bool _wsConnecting = false;
  bool _disposed     = false;

  // ── WebSocket — session updates (home tab) ───────────────────────
  WebSocketChannel? _sessionWs;
  bool _sessionWsConnected   = false;
  bool _sessionWsConnecting  = false;
  bool _sessionWsDisposed    = false;
  bool _sessionWsSubscribed  = false;   // true once Pusher ACKs the subscribe
  int  _sessionWsConnectMs   = 0;       // epoch-ms when connecting started

  final _chatCtrl     = StreamController<ChatMessage>.broadcast();
  final _userCtrl     = StreamController<List<LiveUser>>.broadcast();
  final _signalCtrl   = StreamController<Map<String, dynamic>>.broadcast();
  final _giftCtrl     = StreamController<Map<String, dynamic>>.broadcast();
  final _sessionsCtrl = StreamController<List<Map<String, dynamic>>>.broadcast();

  Stream<ChatMessage>                get chatStream    => _chatCtrl.stream;
  Stream<List<LiveUser>>             get userStream     => _userCtrl.stream;
  Stream<Map<String, dynamic>>       get signalStream   => _signalCtrl.stream;
  Stream<Map<String, dynamic>>       get giftStream     => _giftCtrl.stream;
  Stream<List<Map<String, dynamic>>> get sessionsStream => _sessionsCtrl.stream;

  String? _currentChannel;
  String? _myUid;
  String? _myName;
  String? _myFirebaseUid;
  String? _sessionRegion;

  // ─────────────────────────────────────────────────────────────────
  //  Gift catalogue — fetched from DB once per session, then cached
  //  in memory.  Call [fetchGifts] on app start (or before opening
  //  the gift picker).  All other code reads [gifts] and [findById].
  // ─────────────────────────────────────────────────────────────────

  List<GiftItem> _gifts         = [];
  bool           _giftsFetched  = false;
  bool           _giftsFetching = false;

  /// In-memory catalogue (empty until [fetchGifts] resolves).
  List<GiftItem> get gifts         => _gifts;
  bool           get giftsFetching => _giftsFetching;
  bool           get giftsFetched  => _giftsFetched;

  /// Fetch and cache the gift catalogue from the server.
  /// Safe to call multiple times — only hits the network once per session.
  /// Pass force:true to re-fetch (e.g. after a cache clear).
  Future<List<GiftItem>> fetchGifts({bool force = false}) async {
    if (_giftsFetching) return _gifts;          // already in flight
    if (_giftsFetched && !force) return _gifts; // already loaded

    _giftsFetching = true;
    try {
      final authToken = await getAuthToken();
      final res = await http.get(
        Uri.parse('$smBaseUrl/api/live/gifts'),
        headers: {
          'Accept':        'application/json',
          'Authorization': 'Bearer $authToken',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final j    = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (j['data'] as List? ?? [])
            .map((e) => GiftItem.fromJson(e as Map<String, dynamic>))
            .toList();
        _gifts        = list;
        _giftsFetched = true;
      }
    } catch (_) {
      // Leave _giftsFetched = false so caller can retry
    } finally {
      _giftsFetching = false;
    }

    return _gifts;
  }

  /// Look up a gift by its slug/id.  Returns null if the catalogue
  /// has not been fetched yet or the slug is unknown.
  GiftItem? findById(String id) {
    try {
      return _gifts.firstWhere((g) => g.id == id);
    } catch (_) {
      return null;
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  WebSocket — live channel
  // ─────────────────────────────────────────────────────────────────

  void connect({
    required String channel,
    required String myUid,
    required String myName,
    String? myFirebaseUid,
  }) {
    if (_currentChannel != channel || _disposed) {
      _ws?.sink.close();
      _ws           = null;
      _wsConnected  = false;
      _wsConnecting = false;
      _disposed     = false;
    }
    _currentChannel = channel;
    _myUid          = myUid;
    _myName         = myName;
    _myFirebaseUid  = myFirebaseUid;
    if (_wsConnected || _wsConnecting) return;
    _wsConnecting = true;
    _ws = WebSocketChannel.connect(
        Uri.parse('wss://nacc.uno/app/bnbewzrmrwa382aazygq?protocol=7'));
    _ws!.stream.listen(_onWsMessage,
        onDone: _onWsDone, onError: (_) => _onWsDone());
  }

  // ─────────────────────────────────────────────────────────────────
  //  WebSocket — session updates
  // ─────────────────────────────────────────────────────────────────

  void subscribeSessionUpdates(String region) {
    final previousRegion = _sessionRegion;
    _sessionRegion       = region;
    final regionChanged  = previousRegion != null && previousRegion != region;

    // Already connected and subscribed to this exact same region — nothing to do.
    if (_sessionWsConnected && _sessionWsSubscribed && !regionChanged) return;

    // Already connected — update subscription (region changed or not yet subscribed).
    if (_sessionWsConnected) {
      if (regionChanged && previousRegion != null) {
        // Unsubscribe from the old channel first so we don't receive stale events.
        _sessionWsSend({
          'event': 'pusher:unsubscribe',
          'data': {'channel': 'live-sessions.${previousRegion.toLowerCase()}'},
        });
      }
      _sessionWsSubscribed = false;
      _sessionWsSend({
        'event': 'pusher:subscribe',
        'data': {'channel': 'live-sessions.${region.toLowerCase()}'},
      });
      return;
    }

    // If we're already connecting, skip — UNLESS the region changed or it has
    // been more than 10 s without establishing a connection (stuck socket).
    if (_sessionWsConnecting) {
      final elapsedMs = DateTime.now().millisecondsSinceEpoch - _sessionWsConnectMs;
      if (elapsedMs < 10000 && !regionChanged) return; // still within grace period
      // Stuck or region changed — fall through and force a fresh socket.
      _sessionWsConnecting = false;
      _sessionWs?.sink.close();
      _sessionWs = null;
    }

    // (Re-)connect from scratch.
    _sessionWsDisposed   = false;
    _sessionWsConnected  = false;
    _sessionWsSubscribed = false;
    _sessionWsConnecting = true;
    _sessionWsConnectMs  = DateTime.now().millisecondsSinceEpoch;
    _sessionWs?.sink.close();
    _sessionWs = null;
    _sessionWs = WebSocketChannel.connect(
        Uri.parse('wss://nacc.uno/app/bnbewzrmrwa382aazygq?protocol=7'));
    _sessionWs!.stream.listen(
      _onSessionWsMessage,
      onDone:  _onSessionWsDone,
      onError: (_) => _onSessionWsDone(),
    );
  }

  /// Called whenever the Pusher subscription is confirmed (initial connect,
  /// region change, or reconnect after a drop).  Fetches the current session
  /// list via HTTP and pushes it onto [sessionsStream] so the home tab always
  /// reflects the true server state — even if `sessions.updated` events fired
  /// while the WebSocket was still handshaking.
  Future<void> _syncSessionsFromHttp() async {
    if (_sessionRegion == null) return;
    try {
      final sessions = await fetchActiveSessions(_sessionRegion!);
      if (!_sessionWsDisposed) _sessionsCtrl.add(sessions);
    } catch (_) {}
  }

  void _onSessionWsDone() {
    _sessionWsConnected  = false;
    _sessionWsConnecting = false;
    _sessionWsSubscribed = false;
    if (!_sessionWsDisposed && _sessionRegion != null) {
      Future.delayed(const Duration(seconds: 3), () {
        if (!_sessionWsDisposed && _sessionRegion != null) {
          subscribeSessionUpdates(_sessionRegion!);
        }
      });
    }
  }

  void _onSessionWsMessage(dynamic raw) {
    try {
      final msg   = jsonDecode(raw as String) as Map<String, dynamic>;
      final event = msg['event'] as String? ?? '';
      final data  = msg['data'];
      final Map<String, dynamic> payload = data is String
          ? (jsonDecode(data) as Map<String, dynamic>)
          : (data as Map<String, dynamic>? ?? {});

      if (event == 'pusher:connection_established') {
        _sessionWsConnected  = true;
        _sessionWsConnecting = false;
        _sessionWsSubscribed = false;
        if (_sessionRegion != null) {
          _sessionWsSend({
            'event': 'pusher:subscribe',
            'data': {'channel': 'live-sessions.${_sessionRegion!.toLowerCase()}'},
          });
        }
        return;
      }

      if (event == 'pusher:ping') {
        _sessionWsSend({'event': 'pusher:pong', 'data': {}});
        return;
      }

      // Pusher sends this when the channel subscription is confirmed.
      // Do an HTTP sync immediately so any sessions.updated events that fired
      // while the WebSocket was still handshaking are not missed.
      if (event == 'pusher_internal:subscription_succeeded') {
        _sessionWsSubscribed = true;
        _syncSessionsFromHttp();
        return;
      }

      if (event == 'sessions.updated') {
        final sessions = (payload['sessions'] as List?)
            ?.map((s) => Map<String, dynamic>.from(s as Map))
            .toList() ?? [];
        _sessionsCtrl.add(sessions);
      }
    } catch (_) {}
  }

  void _sessionWsSend(Map<String, dynamic> data) =>
      _sessionWs?.sink.add(jsonEncode(data));

  void disconnectSessionUpdates() {
    _sessionWsDisposed   = true;
    _sessionWsConnected  = false;
    _sessionWsConnecting = false;
    _sessionWsSubscribed = false;
    _sessionRegion       = null;
    _sessionWs?.sink.close();
    _sessionWs = null;
  }

  // ─────────────────────────────────────────────────────────────────
  //  WebSocket message handlers
  // ─────────────────────────────────────────────────────────────────

  void _onWsDone() {
    _wsConnected  = false;
    _wsConnecting = false;
    if (!_disposed && _currentChannel != null) {
      Future.delayed(const Duration(seconds: 3), () {
        if (!_disposed && _currentChannel != null) {
          connect(
            channel:       _currentChannel!,
            myUid:         _myUid!,
            myName:        _myName!,
            myFirebaseUid: _myFirebaseUid,
          );
          if (_sessionRegion != null) subscribeSessionUpdates(_sessionRegion!);
        }
      });
    }
  }

  void _onWsMessage(dynamic raw) {
    try {
      final msg   = jsonDecode(raw as String) as Map<String, dynamic>;
      final event = msg['event'] as String? ?? '';
      final data  = msg['data'];
      final Map<String, dynamic> payload = data is String
          ? (jsonDecode(data) as Map<String, dynamic>)
          : (data as Map<String, dynamic>? ?? {});

      if (event == 'pusher:connection_established') {
        _wsConnected  = true;
        _wsConnecting = false;
        if (_currentChannel != null && _currentChannel!.isNotEmpty) {
          _wsSend({
            'event': 'pusher:subscribe',
            'data': {'channel': 'live.$_currentChannel'},
          });
        }
        return;
      }

      if (event == 'pusher:ping') {
        _wsSend({'event': 'pusher:pong', 'data': {}});
        return;
      }

      switch (event) {
        case 'live.chat':
          _chatCtrl.add(ChatMessage(
            userId:     payload['user_id']?.toString() ?? '',
            userName:   payload['user_name']  as String? ?? 'User',
            userAvatar: payload['user_avatar'] as String?,
            text:       payload['text']        as String? ?? '',
          ));
          break;

        case 'live.users_updated':
          _userCtrl.add(
            ((payload['users'] as List?) ?? [])
                .map((u) => LiveUser.fromJson(u as Map<String, dynamic>))
                .toList(),
          );
          break;

        case 'live.user_joined':
          _chatCtrl.add(ChatMessage(
            userId:   payload['uid']?.toString() ?? '',
            userName: payload['name'] as String? ?? 'User',
            text:     '${payload['name']} joined the stream',
            isSystem: true,
          ));
          break;

        case 'live.user_left':
          _chatCtrl.add(ChatMessage(
            userId:   payload['uid']?.toString() ?? '',
            userName: payload['name'] as String? ?? 'User',
            text:     '${payload['name']} left',
            isSystem: true,
          ));
          break;

        case 'live.gift':
          _giftCtrl.add(payload);

          // ── Real-time balance update for ALL receivers ────────────────────
          //
          // The server embeds receiver_balances: { "<uid>": <new_balance> }.
          //
          // IMPORTANT: use (raw is Map) guard — when PHP encodes an empty
          // associative array it produces [] (JSON array), not {} (JSON object).
          // Casting a List to Map<String, dynamic> throws a TypeError which is
          // swallowed by the outer catch({}), killing the chat message below.
          // The stdClass fix on the PHP side prevents this, but we defend here
          // too for robustness.
          final senderId = payload['sender_id']?.toString();

          // ── UID resolution ────────────────────────────────────────────────
          // sender_id and receiver_balances keys are Laravel DB user IDs
          // (e.g. "42").  _myFirebaseUid stores that same string — despite its
          // name it is set from _myLaravelId in HomeTab.  _myUid holds the
          // Agora UID computed via (laravelId & 0x7FFFFFFF) which can differ
          // from the DB ID for any user ID larger than 2^31-1, and also
          // diverges when _myLaravelId is not a plain integer.
          // Always use the DB ID for server-side key lookups.
          final myDbId   = (_myFirebaseUid?.isNotEmpty == true)
              ? _myFirebaseUid
              : _myUid;
          final isSender = senderId != null && myDbId != null
              && senderId == myDbId;

          if (!isSender) {
            // Fast path: server embedded the new balance in the event payload.
            // Key format: { "<laravel_db_user_id>": <new_balance_int> }
            bool updatedFromPayload = false;
            final raw = payload['receiver_balances'];
            if (raw is Map) {
              final balances     = Map<String, dynamic>.from(raw);
              final myNewBalance = myDbId != null
                  ? (balances[myDbId] as num?)?.toInt()
                  : null;
              if (myNewBalance != null) {
                WalletService().updateBalance(myNewBalance);
                updatedFromPayload = true;
              }
            }
            // Fallback: fetch from server if the fast path did not match.
            // Guarantees the balance is always correct even if myDbId is still
            // null at the moment the event fires (race on first connect).
            if (!updatedFromPayload) {
              WalletService().fetchBalance();
            }
          }
          // ─────────────────────────────────────────────────────────────────

          final receiverName = payload['receiver_name'] as String?;
          final toStr = (receiverName != null && receiverName.isNotEmpty)
              ? ' to $receiverName'
              : ' to everyone';
          final giftQty   = (payload['quantity'] as num?)?.toInt() ?? 1;
          final qtyStr    = giftQty > 1 ? ' ×$giftQty' : '';
          _chatCtrl.add(ChatMessage(
            userId:   senderId ?? '',
            userName: payload['sender_name'] as String? ?? 'User',
            text:     '${payload['sender_name']} sent ${payload['gift_name']}$qtyStr$toStr!',
            isSystem: true,
          ));
          break;

        case 'live.signal':
          _signalCtrl.add(payload);
          break;
      }
    } catch (_) {}
  }

  // ─────────────────────────────────────────────────────────────────
  //  HTTP helpers
  // ─────────────────────────────────────────────────────────────────

  Future<Map<String, String>> fetchToken({
    required String channel,
    required int    uid,
  }) async {
    final authToken = await getAuthToken();
    final res = await http.post(
      Uri.parse('$smBaseUrl/api/live/token'),
      headers: _headers(authToken),
      body: jsonEncode({'channel': channel, 'uid': uid}),
    ).timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      return {
        'token':  j['token']  as String? ?? '',
        'app_id': j['app_id'] as String? ?? '',
      };
    }
    throw Exception('Token fetch failed: ${res.statusCode}');
  }

  Future<Map<String, dynamic>> startLive({
    required String  channel,
    required String  broadcasterName,
    String?          broadcasterAvatar,
    String?          region,
  }) async {
    final authToken = await getAuthToken();
    final res = await http.post(
      Uri.parse('$smBaseUrl/api/live/start'),
      headers: _headers(authToken),
      body: jsonEncode({
        'channel':            channel,
        'broadcaster_name':   broadcasterName,
        'broadcaster_avatar': broadcasterAvatar,
        'region':             region ?? '',
      }),
    ).timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) return jsonDecode(res.body) as Map<String, dynamic>;
    throw Exception('Start live failed: ${res.statusCode}');
  }

  Future<void> sendHeartbeat(String channel) async {
    try {
      final authToken = await getAuthToken();
      await http.post(
        Uri.parse('$smBaseUrl/api/live/heartbeat'),
        headers: _headers(authToken),
        body: jsonEncode({'channel': channel}),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> endLive(String channel) async {
    final authToken = await getAuthToken();
    await http.post(
      Uri.parse('$smBaseUrl/api/live/end'),
      headers: _headers(authToken),
      body: jsonEncode({'channel': channel}),
    ).timeout(const Duration(seconds: 10));
  }

  static Future<List<Map<String, dynamic>>> fetchActiveSessions(
      String region) async {
    try {
      final authToken = await getAuthToken();
      final res = await http.get(
        Uri.parse(
            '$smBaseUrl/api/live/active?region=${Uri.encodeComponent(region)}'),
        headers: {
          'Accept':        'application/json',
          'Authorization': 'Bearer $authToken',
        },
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body);
        return ((j['data'] as List?) ?? []).cast<Map<String, dynamic>>();
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>> joinAsViewer(String channel) async {
    try {
      final t = await getAuthToken();
      final res = await http.post(
        Uri.parse('$smBaseUrl/api/live/join'),
        headers: _headers(t),
        body: jsonEncode({'channel': channel}),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {};
  }

  Future<void> leaveAsViewer(String channel) async {
    try {
      final t = await getAuthToken();
      await http.post(
        Uri.parse('$smBaseUrl/api/live/leave'),
        headers: _headers(t),
        body: jsonEncode({'channel': channel}),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> updateMicMuted(bool muted) async {
    final t = await getAuthToken();
    await http.post(
      Uri.parse('$smBaseUrl/api/live/mute-mic'),
      headers: _headers(t),
      body: jsonEncode({'channel': _currentChannel, 'mic_muted': muted}),
    ).timeout(const Duration(seconds: 5));
  }

  Future<void> sendChat(String text) async {
    final t = await getAuthToken();
    await http.post(
      Uri.parse('$smBaseUrl/api/live/chat'),
      headers: _headers(t),
      body: jsonEncode({'channel': _currentChannel, 'text': text}),
    ).timeout(const Duration(seconds: 5));
  }

  /// Sends a gift and returns the updated coin balance of the sender.
  ///
  /// [quantity] is handled entirely server-side — one HTTP call regardless
  /// of how many items are sent.  The backend deducts [gift.coins × quantity]
  /// atomically and credits all receivers in one transaction.
  ///
  /// Throws [InsufficientCoinsException] on 402.
  ///
  /// [isPrize] must be set to `true` when broadcasting a lucky draw prize.
  /// The lucky draw ticket cost was already deducted by [WalletService.deductCoins]
  /// inside `onOpenNow`; passing `is_prize: true` tells the server to skip the
  /// per-gift coin deduction so the sender is not charged twice.
  Future<int?> sendGift(
    String giftId, {
    int     quantity     = 1,
    String? receiverUid,
    String? receiverName,
    // ── FIX: lucky draw prizes are already paid for by the ticket purchase.
    // Set this to true when sending won prizes so the server skips deduction.
    bool    isPrize      = false,
  }) async {
    final t    = await getAuthToken();
    final body = <String, dynamic>{
      'channel':  _currentChannel,
      'gift_id':  giftId,
      'quantity': quantity,
      'pc':       false,
      // Server must check this flag and skip coin deduction when true.
      // The lucky draw ticket cost (gift.coins × qty) was already deducted
      // by WalletService.deductCoins inside the onOpenNow callback.
      if (isPrize) 'is_prize': true,
    };
    if (receiverUid != null && receiverUid.isNotEmpty) {
      body['receiver_uid']  = receiverUid;
      body['receiver_name'] = receiverName ?? '';
    }
    final res = await http.post(
      Uri.parse('$smBaseUrl/api/live/gift'),
      headers: _headers(t),
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode == 402) throw InsufficientCoinsException();
    if (res.statusCode == 422) {
      final j    = jsonDecode(res.body) as Map<String, dynamic>;
      final code = j['code'] as String? ?? '';
      if (code == 'no_recipients') throw NoRecipientsException();
    }
    if (res.statusCode != 200) throw Exception('Gift failed: ${res.statusCode}');

    try {
      final j       = jsonDecode(res.body) as Map<String, dynamic>;
      final balance = (j['balance'] as num?)?.toInt();
      if (balance != null) WalletService().updateBalance(balance);
      return balance;
    } catch (_) {
      return null;
    }
  }

  Future<void> approveMediaRequest({
    required String viewerUid,
    required String type,
    required bool   approved,
  }) async {
    final t = await getAuthToken();
    await http.post(
      Uri.parse('$smBaseUrl/api/live/approve'),
      headers: _headers(t),
      body: jsonEncode({
        'channel':    _currentChannel,
        'viewer_uid': viewerUid,
        'type':       type,
        'approved':   approved,
      }),
    ).timeout(const Duration(seconds: 5));
  }

  Future<void> requestMedia(String type) async {
    final t = await getAuthToken();
    await http.post(
      Uri.parse('$smBaseUrl/api/live/request-media'),
      headers: _headers(t),
      body: jsonEncode({
        'channel':   _currentChannel,
        'type':      type,
        'user_name': _myName,
      }),
    ).timeout(const Duration(seconds: 5));
  }

  // ─────────────────────────────────────────────────────────────────
  //  Internals
  // ─────────────────────────────────────────────────────────────────

  Map<String, String> _headers(String token) => {
    'Content-Type':  'application/json',
    'Accept':        'application/json',
    'Authorization': 'Bearer $token',
  };

  void _wsSend(Map<String, dynamic> data) =>
      _ws?.sink.add(jsonEncode(data));

  void disconnect() {
    _disposed       = true;
    _wsConnected    = false;
    _wsConnecting   = false;
    _currentChannel = null;
    _myFirebaseUid  = null;
    _ws?.sink.close();
    _ws = null;
  }

  void disposeStreams() {
    disconnect();
    disconnectSessionUpdates();
    _chatCtrl.close();
    _userCtrl.close();
    _signalCtrl.close();
    _giftCtrl.close();
    _sessionsCtrl.close();
  }
}