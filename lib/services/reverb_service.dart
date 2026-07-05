import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

class ReverbService {
  static final ReverbService _instance = ReverbService._internal();
  factory ReverbService() => _instance;
  ReverbService._internal();

  WebSocketChannel? _channel;
  bool _connected  = false;
  bool _connecting = false;

  // Each postId maps to a LIST of handlers so multiple cards watching
  // the same post all receive the event.
  final Map<String, List<Function(Map)>> _likeHandlers    = {};
  final Map<String, List<Function(Map)>> _commentHandlers = {};

  // All currently subscribed channel names — used to re-subscribe after reconnect.
  final Set<String> _subscribedChannels = {};

  static const _wsUrl =
      'wss://nacc.uno/app/bnbewzrmrwa382aazygq?protocol=7';

  // ── Connect ────────────────────────────────────────────────────
  void connect() {
    if (_connected || _connecting) return;
    _connecting = true;

    _channel = WebSocketChannel.connect(Uri.parse(_wsUrl));

    _channel!.stream.listen(
      _onMessage,
      onDone: () {
        _connected  = false;
        _connecting = false;
        _scheduleReconnect();
      },
      onError: (_) {
        _connected  = false;
        _connecting = false;
        _scheduleReconnect();
      },
    );
  }

  void _scheduleReconnect() {
    Future.delayed(const Duration(seconds: 3), () {
      // connect() will re-open the socket; _onMessage will re-subscribe
      // all channels once pusher:connection_established is received.
      connect();
    });
  }

  // ── Subscribe ──────────────────────────────────────────────────
  void subscribeToPost(
    String postId, {
    Function(Map)? onLike,
    Function(Map)? onComment,
  }) {
    connect();

    if (onLike != null) {
      _likeHandlers.putIfAbsent(postId, () => []).add(onLike);
    }
    if (onComment != null) {
      _commentHandlers.putIfAbsent(postId, () => []).add(onComment);
    }

    final ch = 'post.$postId';
    if (!_subscribedChannels.contains(ch)) {
      _subscribedChannels.add(ch);
      // If already connected send immediately, otherwise the
      // pusher:connection_established handler will send it.
      if (_connected) {
        _send({'event': 'pusher:subscribe', 'data': {'channel': ch}});
      }
    }
  }

  // ── Unsubscribe ────────────────────────────────────────────────
  // Pass the SAME function references that were passed to subscribeToPost.
  void unsubscribeFromPost(
    String postId, {
    Function(Map)? onLike,
    Function(Map)? onComment,
  }) {
    if (onLike != null)    _likeHandlers[postId]?.remove(onLike);
    if (onComment != null) _commentHandlers[postId]?.remove(onComment);

    final noLike    = (_likeHandlers[postId]?.isEmpty    ?? true);
    final noComment = (_commentHandlers[postId]?.isEmpty ?? true);

    if (noLike && noComment) {
      _likeHandlers.remove(postId);
      _commentHandlers.remove(postId);
      final ch = 'post.$postId';
      _subscribedChannels.remove(ch);
      _send({'event': 'pusher:unsubscribe', 'data': {'channel': ch}});
    }
  }

  // ── Incoming messages ──────────────────────────────────────────
  void _onMessage(dynamic raw) {
    try {
      final msg   = jsonDecode(raw as String) as Map;
      final event = msg['event']   as String? ?? '';
      final chan   = msg['channel'] as String? ?? '';
      final data  = msg['data'];

      if (event == 'pusher:connection_established') {
        _connected  = true;
        _connecting = false;
        // Send all pending channel subscriptions now that we're connected.
        for (final ch in _subscribedChannels) {
          _send({'event': 'pusher:subscribe', 'data': {'channel': ch}});
        }
        return;
      }

      final Map payload =
          data is String ? jsonDecode(data) : (data as Map? ?? {});

      if (event == 'post.liked') {
        final postId = chan.replaceFirst('post.', '');
        for (final h in List.from(_likeHandlers[postId] ?? [])) {
          h(payload);
        }
      } else if (event == 'comment.posted') {
        final postId = chan.replaceFirst('post.', '');
        for (final h in List.from(_commentHandlers[postId] ?? [])) {
          h(payload);
        }
      }
    } catch (_) {}
  }

  void _send(Map data) {
    _channel?.sink.add(jsonEncode(data));
  }

  void dispose() {
    _channel?.sink.close();
    _connected  = false;
    _connecting = false;
  }
}