import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Top-up package
// ─────────────────────────────────────────────────────────────────────────────

class TopUpPackage {
  final String  id;
  final int     coins;
  final double  priceRM;
  final int     baseCoins;
  final String? bonusLabel;
  final bool    isBestValue;

  const TopUpPackage({
    required this.id,
    required this.coins,
    required this.priceRM,
    required this.baseCoins,
    this.bonusLabel,
    this.isBestValue = false,
  });

  String get priceDisplay => 'RM ${priceRM.toStringAsFixed(2)}';
}

class TopUpOrder {
  final String orderId;
  final String paymentUrl;
  final int    coins;
  const TopUpOrder({required this.orderId, required this.paymentUrl, required this.coins});
}

class OrderStatus {
  final bool isPaid;
  final bool isFailed;
  final int  creditedCoins;
  final int  newBalance;
  const OrderStatus._({required this.isPaid, required this.isFailed,
      this.creditedCoins = 0, this.newBalance = 0});
  factory OrderStatus.paid(int credited, int balance) =>
      OrderStatus._(isPaid: true, isFailed: false, creditedCoins: credited, newBalance: balance);
  factory OrderStatus.failed() =>
      const OrderStatus._(isPaid: false, isFailed: true);
}

// ─────────────────────────────────────────────────────────────────────────────
//  WalletService — singleton, all balance on server
// ─────────────────────────────────────────────────────────────────────────────

class WalletService {
  static final WalletService _i = WalletService._();
  factory WalletService() => _i;
  WalletService._();

  int _balance = 0;
  int get balance => _balance;

  final _ctrl = StreamController<int>.broadcast();
  Stream<int> get balanceStream => _ctrl.stream;

  static const List<TopUpPackage> packages = [
    TopUpPackage(id:'pkg_60',    coins:60,    baseCoins:60,    priceRM:3.00),
    TopUpPackage(id:'pkg_300',   coins:300,   baseCoins:300,   priceRM:15.00),
    TopUpPackage(id:'pkg_680',   coins:710,   baseCoins:680,   priceRM:30.00,  bonusLabel:'+30 bonus'),
    TopUpPackage(id:'pkg_1500',  coins:1600,  baseCoins:1500,  priceRM:60.00,  bonusLabel:'+100 bonus',  isBestValue:true),
    TopUpPackage(id:'pkg_3280',  coins:3560,  baseCoins:3280,  priceRM:120.00, bonusLabel:'+280 bonus'),
    TopUpPackage(id:'pkg_6800',  coins:7600,  baseCoins:6800,  priceRM:240.00, bonusLabel:'+800 bonus'),
    TopUpPackage(id:'pkg_16800', coins:20600, baseCoins:16800, priceRM:600.00, bonusLabel:'+3800 bonus'),
  ];

  // ── Called by LiveStreamService when sendGift returns a balance ──
  void updateBalance(int newBalance) {
    _balance = newBalance;
    _ctrl.add(_balance);
  }

  // ── Fetch balance from server ────────────────────────────────────
  Future<int> fetchBalance() async {
    try {
      final token = await getAuthToken();
      final res   = await http.get(
        Uri.parse('$smBaseUrl/api/wallet/balance'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        _balance = (j['coins'] as num?)?.toInt() ?? 0;
        _ctrl.add(_balance);
      }
    } catch (_) {}
    return _balance;
  }

  // ── Create top-up order (Billplz default, Stripe for testing) ────
  Future<TopUpOrder> createTopUpOrder(String packageId, {String gateway = 'billplz'}) async {
    final token = await getAuthToken();
    final res   = await http.post(
      Uri.parse('$smBaseUrl/api/wallet/topup'),
      headers: {
        'Authorization': 'Bearer $token',
        'Accept':        'application/json',
        'Content-Type':  'application/json',
      },
      body: jsonEncode({'package_id': packageId, 'gateway': gateway}),
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      return TopUpOrder(
        orderId:    j['order_id']    as String,
        paymentUrl: j['payment_url'] as String,
        coins:      (j['coins'] as num).toInt(),
      );
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    throw Exception(body['error'] ?? 'Failed to create order (${res.statusCode})');
  }

  // ── Poll order status after returning from browser ───────────────
  // Returns null while still pending.
  Future<OrderStatus?> checkOrderStatus(String orderId) async {
    try {
      final token = await getAuthToken();
      final res   = await http.get(
        Uri.parse('$smBaseUrl/api/wallet/order-status/$orderId'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j      = jsonDecode(res.body) as Map<String, dynamic>;
        final status = j['status'] as String;
        if (status == 'paid') {
          _balance = (j['balance'] as num).toInt();
          _ctrl.add(_balance);
          return OrderStatus.paid((j['coins'] as num).toInt(), _balance);
        }
        if (status == 'expired') {
          return OrderStatus.failed();
        }
      }
    } catch (_) {}
    return null; // still pending
  }

  // ── Cancel a pending order (user chose "I didn't pay") ───────────
  Future<bool> cancelOrder(String orderId) async {
    try {
      final token = await getAuthToken();
      final res   = await http.post(
        Uri.parse('$smBaseUrl/api/wallet/order/$orderId/cancel'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ── Silently watch for a late webhook credit after user dismisses ─
  void watchForLateCredit(String orderId) {
    int attempts = 0;
    Timer.periodic(const Duration(seconds: 10), (t) async {
      attempts++;
      try {
        final token = await getAuthToken();
        final res   = await http.get(
          Uri.parse('$smBaseUrl/api/wallet/order-status/$orderId'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 10));

        if (res.statusCode == 200) {
          final j      = jsonDecode(res.body) as Map<String, dynamic>;
          final status = j['status'] as String;
          if (status == 'paid') {
            t.cancel();
            _balance = (j['balance'] as num).toInt();
            _ctrl.add(_balance);
            return;
          }
        }
      } catch (_) {}

      if (attempts >= 12) t.cancel();
    });
  }

  // ── Deduct coins server-side before sending a gift ───────────────
  //
  // [giftId] should be the gift slug (e.g. 'gift-470') so the server
  // stores it as the transaction reference and the history can JOIN the
  // gifts table to show the gift name and image.
  //
  // Returns true on success, false if insufficient.
  Future<bool> deductCoins(int coins, {String giftId = '', String reference = ''}) async {
    try {
      final token = await getAuthToken();
      final res   = await http.post(
        Uri.parse('$smBaseUrl/api/wallet/deduct'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept':        'application/json',
          'Content-Type':  'application/json',
        },
        body: jsonEncode({
          'coins':     coins,
          'gift_id':   giftId.isNotEmpty ? giftId : reference,   // prefer gift_id
          'reference': giftId.isNotEmpty ? giftId : reference,   // keep for back-compat
        }),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j  = jsonDecode(res.body) as Map<String, dynamic>;
        _balance = (j['coins'] as num).toInt();
        _ctrl.add(_balance);
        return true;
      }
    } catch (_) {}
    return false;
  }

  // ── Record a zero-coin transaction for non-deduction events ─────
  //
  // Used for lucky_draw_prize (prize gift sent from lucky draw result)
  // and backpack_send (backpack item sent as a live gift).
  // These don't change the wallet balance but must appear in history.
  //
  // [type]      — transaction type string (e.g. 'lucky_draw_prize')
  // [reference] — gift slug or instance id
  Future<void> recordTransaction({
    required String type,
    required String reference,
  }) async {
    try {
      final token = await getAuthToken();
      await http.post(
        Uri.parse('$smBaseUrl/api/wallet/record'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept':        'application/json',
          'Content-Type':  'application/json',
        },
        body: jsonEncode({'type': type, 'reference': reference}),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Fire-and-forget — history may miss this entry but wallet is unaffected.
    }
  }

  // ── Fetch paginated transaction history ─────────────────────────
  Future<TransactionPage> fetchTransactions({int page = 1, int perPage = 20}) async {
    try {
      final token = await getAuthToken();
      final res   = await http.get(
        Uri.parse('$smBaseUrl/api/wallet/transactions?page=$page&per_page=$perPage'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        return TransactionPage.fromJson(j);
      }
    } catch (_) {}
    return const TransactionPage(items: [], currentPage: 1, lastPage: 1, total: 0);
  }

  static String fmt(int coins) {
    if (coins >= 10000) { final w = coins/10000; return '${w%1==0?w.toInt():w.toStringAsFixed(1)}w'; }
    if (coins >= 1000)  { final k = coins/1000;  return '${k%1==0?k.toInt():k.toStringAsFixed(1)}k'; }
    return '$coins';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  WalletTransaction
// ─────────────────────────────────────────────────────────────────────────────

class WalletTransaction {
  final int     id;
  final String  type;       // topup | spend | refund | adjustment | gift_received | backpack_discard | lucky_draw_prize | backpack_send
  final int     coins;      // positive = credit, negative = debit
  final String  reference;  // gift slug, order id, etc.
  final DateTime createdAt;

  /// Populated by the server JOIN on gifts.slug = reference.
  /// Non-null for spend / gift_received / backpack_discard rows where
  /// the reference is a known gift slug.  Null for topup rows.
  final String? giftName;
  final String? giftImage;  // static_resource URL from the gifts table

  const WalletTransaction({
    required this.id,
    required this.type,
    required this.coins,
    required this.reference,
    required this.createdAt,
    this.giftName,
    this.giftImage,
  });

  factory WalletTransaction.fromJson(Map<String, dynamic> j) => WalletTransaction(
    id:        (j['id'] as num).toInt(),
    type:      j['type']      as String? ?? 'adjustment',
    coins:     (j['coins']    as num).toInt(),
    reference: j['reference'] as String? ?? '',
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
    giftName:  j['gift_name']  as String?,
    giftImage: j['gift_image'] as String?,
  );

  bool get isCredit => coins > 0;

  /// Human-readable label shown in the history list.
  String get label {
    switch (type) {
      case 'topup':            return 'Top Up';
      case 'spend':            return 'Gift Sent';
      case 'gift_received':    return 'Gift Received';
      case 'backpack_discard': return 'Item Discarded';
      case 'lucky_draw_prize': return 'Lucky Draw Prize Sent';
      case 'backpack_send':    return 'Backpack Gift Sent';
      case 'refund':           return 'Refund';
      case 'adjustment':       return 'Adjustment';
      default:                 return type;
    }
  }

  /// Emoji icon — used as fallback when no gift image is available.
  String get icon {
    switch (type) {
      case 'topup':            return '💳';
      case 'spend':            return '🎁';
      case 'gift_received':    return '🎀';
      case 'backpack_discard': return '♻️';
      case 'lucky_draw_prize': return '🎲';
      case 'backpack_send':    return '🎒';
      case 'refund':           return '↩️';
      default:                 return '🪙';
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  TransactionPage  — one page from the paginated API response
// ─────────────────────────────────────────────────────────────────────────────

class TransactionPage {
  final List<WalletTransaction> items;
  final int currentPage;
  final int lastPage;
  final int total;

  const TransactionPage({
    required this.items,
    required this.currentPage,
    required this.lastPage,
    required this.total,
  });

  bool get hasMore => currentPage < lastPage;

  factory TransactionPage.fromJson(Map<String, dynamic> j) => TransactionPage(
    items:       (j['data'] as List? ?? [])
        .map((e) => WalletTransaction.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    currentPage: (j['current_page'] as num?)?.toInt() ?? 1,
    lastPage:    (j['last_page']    as num?)?.toInt() ?? 1,
    total:       (j['total']        as num?)?.toInt() ?? 0,
  );
}