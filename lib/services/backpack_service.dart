import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../config.dart';           // smBaseUrl + getAuthToken()
import 'live_stream_service.dart'; // GiftItem catalogue for resolveDisplay()
import 'wallet_service.dart';      // recordTransaction() for backpack_send

// ─────────────────────────────────────────────────────────────────────────────
//  LuckyPrize  — a prize won from a lucky draw
// ─────────────────────────────────────────────────────────────────────────────

class LuckyPrize {
  final String  id;          // unique id (snake_case)
  final String  name;        // Chinese display name
  final int     coins;       // coin value
  final String  emoji;       // fallback emoji
  final String? imageUrl;    // optional remote image
  /// If non-null, this prize maps to an existing catalog GiftItem id and can
  /// be sent via the regular /api/live/gift endpoint.
  final String? catalogId;

  const LuckyPrize({
    required this.id,
    required this.name,
    required this.coins,
    required this.emoji,
    this.imageUrl,
    this.catalogId,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
//  BackpackItem  — a single won-prize instance stored in the backpack
// ─────────────────────────────────────────────────────────────────────────────

class BackpackItem {
  final String     instanceId;   // uuid
  final LuckyPrize prize;
  final String     wonFrom;      // gift slug that was drawn (e.g. 'gift-470')
  final DateTime   wonAt;

  // ── Server-resolved display fields (populated by index() JOIN) ────────────
  // When non-null these take priority over the static _allPrizes catalogue
  // data and over the LiveStreamService gift catalogue, so the UI is always
  // correct even if fetchGifts() hasn't finished yet.
  final String? serverName;      // real gift name from gifts table
  final int?    serverCoins;     // real coin value from gifts table
  final String? serverEmoji;     // fallback_emoji from gifts table
  final String? serverImageUrl;  // static_resource URL from gifts table
  final String? serverWonFromName; // display name of the draw gift

  const BackpackItem({
    required this.instanceId,
    required this.prize,
    required this.wonFrom,
    required this.wonAt,
    this.serverName,
    this.serverCoins,
    this.serverEmoji,
    this.serverImageUrl,
    this.serverWonFromName,
  });

  Map<String, dynamic> toJson() => {
    'instance_id': instanceId,
    'prize_id':    prize.id,
    'won_from':    wonFrom,
    'won_at':      wonAt.toIso8601String(),
  };

  static BackpackItem? fromJson(
      Map<String, dynamic> j, LuckyPrize? Function(String) lookupPrize) {
    final prizeId = (j['prize_id'] ?? j['prizeId']) as String? ?? '';
    final prize   = lookupPrize(prizeId)
        // Graceful fallback: build a minimal LuckyPrize so the item is still
        // visible even when the static table doesn't have this id yet.
        ?? LuckyPrize(
             id:       prizeId,
             name:     prizeId,
             coins:    (j['gift_coins'] as num?)?.toInt() ?? 0,
             emoji:    (j['fallback_emoji'] as String?)?.isNotEmpty == true
                           ? j['fallback_emoji'] as String
                           : '🎁',
             imageUrl: j['static_resource'] as String?,
             catalogId: prizeId,
           );

    return BackpackItem(
      instanceId:        (j['instance_id']  ?? j['instanceId'])  as String,
      prize:             prize,
      wonFrom:           (j['won_from']     ?? j['wonFrom'])      as String? ?? '',
      wonAt:             DateTime.tryParse(
                             (j['won_at'] ?? j['wonAt']) as String? ?? '',
                         ) ?? DateTime.now(),
      // Server-resolved fields — present when index() JOIN succeeds
      serverName:        j['gift_name']       as String?,
      serverCoins:       (j['gift_coins']     as num?)?.toInt(),
      serverEmoji:       j['fallback_emoji']  as String?,
      serverImageUrl:    j['static_resource'] as String?,
      serverWonFromName: j['won_from_name']   as String?,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  DiscardResult
// ─────────────────────────────────────────────────────────────────────────────

class DiscardResult {
  final bool   success;
  final int    coinsCredited;
  final int    newBalance;
  final String? warning;

  const DiscardResult({
    required this.success,
    required this.coinsCredited,
    required this.newBalance,
    this.warning,
  });

  factory DiscardResult.fromJson(Map<String, dynamic> j) => DiscardResult(
    success:       (j['success'] as bool?) ?? false,
    coinsCredited: (j['coins_credited'] as num?)?.toInt() ?? 0,
    newBalance:    (j['balance']        as num?)?.toInt() ?? 0,
    warning:       j['warning']  as String?,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  _DrawEntry  — one row in a probability table
// ─────────────────────────────────────────────────────────────────────────────

class _DrawEntry {
  final LuckyPrize prize;
  final double     weight;
  const _DrawEntry(this.prize, this.weight);
}

// ─────────────────────────────────────────────────────────────────────────────
//  BackpackService  — singleton
// ─────────────────────────────────────────────────────────────────────────────

class BackpackService {
  static final BackpackService _i = BackpackService._();
  factory BackpackService() => _i;
  BackpackService._();

  final _rng = Random.secure();

  List<BackpackItem> _items = [];
  List<BackpackItem> get items => List.unmodifiable(_items);

  final _ctrl = StreamController<List<BackpackItem>>.broadcast();
  Stream<List<BackpackItem>> get stream => _ctrl.stream;

  // ─────────────────────────────────────────────────────────────────
  //  All prizes referenced by any draw table  (keyed by prize.id)
  // ─────────────────────────────────────────────────────────────────
  static const List<LuckyPrize> _allPrizes = [

    // ── gift-470 prizes (slug-based catalog gifts) ───────────────
    LuckyPrize(id:'gift-876',  name:'gift-876',  coins:0, emoji:'🎁', catalogId:'gift-876'),
    LuckyPrize(id:'gift-1316', name:'gift-1316', coins:0, emoji:'🎁', catalogId:'gift-1316'),
    LuckyPrize(id:'gift-1315', name:'gift-1315', coins:0, emoji:'🎁', catalogId:'gift-1315'),
    LuckyPrize(id:'gift-1313', name:'gift-1313', coins:0, emoji:'🎁', catalogId:'gift-1313'),
    LuckyPrize(id:'gift-849',  name:'gift-849',  coins:0, emoji:'🎁', catalogId:'gift-849'),
    LuckyPrize(id:'gift-1057', name:'gift-1057', coins:0, emoji:'🎁', catalogId:'gift-1057'),
    LuckyPrize(id:'gift-1309', name:'gift-1309', coins:0, emoji:'🎁', catalogId:'gift-1309'),
    LuckyPrize(id:'gift-1054', name:'gift-1054', coins:0, emoji:'🎁', catalogId:'gift-1054'),

    // ── gift-471 prizes ──────────────────────────────────────────
    LuckyPrize(id:'gift-845',  name:'gift-845',  coins:0, emoji:'🎁', catalogId:'gift-845'),
    LuckyPrize(id:'gift-1319', name:'gift-1319', coins:0, emoji:'🎁', catalogId:'gift-1319'),
    LuckyPrize(id:'gift-1318', name:'gift-1318', coins:0, emoji:'🎁', catalogId:'gift-1318'),
    LuckyPrize(id:'gift-706',  name:'gift-706',  coins:0, emoji:'🎁', catalogId:'gift-706'),
    LuckyPrize(id:'gift-625',  name:'gift-625',  coins:0, emoji:'🎁', catalogId:'gift-625'),
    LuckyPrize(id:'gift-1077', name:'gift-1077', coins:0, emoji:'🎁', catalogId:'gift-1077'),
    LuckyPrize(id:'gift-829',  name:'gift-829',  coins:0, emoji:'🎁', catalogId:'gift-829'),
    LuckyPrize(id:'gift-825',  name:'gift-825',  coins:0, emoji:'🎁', catalogId:'gift-825'),
    LuckyPrize(id:'gift-947',  name:'gift-947',  coins:0, emoji:'🎁', catalogId:'gift-947'),

    // ── gift-616 prizes ──────────────────────────────────────────
    LuckyPrize(id:'gift-1322', name:'gift-1322', coins:0, emoji:'🎁', catalogId:'gift-1322'),
    LuckyPrize(id:'gift-1089', name:'gift-1089', coins:0, emoji:'🎁', catalogId:'gift-1089'),
    LuckyPrize(id:'gift-1320', name:'gift-1320', coins:0, emoji:'🎁', catalogId:'gift-1320'),
    LuckyPrize(id:'gift-886',  name:'gift-886',  coins:0, emoji:'🎁', catalogId:'gift-886'),
    LuckyPrize(id:'gift-884',  name:'gift-884',  coins:0, emoji:'🎁', catalogId:'gift-884'),
    LuckyPrize(id:'gift-833',  name:'gift-833',  coins:0, emoji:'🎁', catalogId:'gift-833'),
    LuckyPrize(id:'gift-739',  name:'gift-739',  coins:0, emoji:'🎁', catalogId:'gift-739'),
    LuckyPrize(id:'gift-830',  name:'gift-830',  coins:0, emoji:'🎁', catalogId:'gift-830'),
    LuckyPrize(id:'gift-875',  name:'gift-875',  coins:0, emoji:'🎁', catalogId:'gift-875'),
    LuckyPrize(id:'gift-779',  name:'gift-779',  coins:0, emoji:'🎁', catalogId:'gift-779'),
    LuckyPrize(id:'gift-1312', name:'gift-1312', coins:0, emoji:'🎁', catalogId:'gift-1312'),

    // ── gift-606 prizes ──────────────────────────────────────────
    LuckyPrize(id:'gift-643',  name:'gift-643',  coins:0, emoji:'🎁', catalogId:'gift-643'),
    LuckyPrize(id:'gift-642',  name:'gift-642',  coins:0, emoji:'🎁', catalogId:'gift-642'),
    LuckyPrize(id:'gift-641',  name:'gift-641',  coins:0, emoji:'🎁', catalogId:'gift-641'),
    LuckyPrize(id:'gift-640',  name:'gift-640',  coins:0, emoji:'🎁', catalogId:'gift-640'),
    LuckyPrize(id:'gift-639',  name:'gift-639',  coins:0, emoji:'🎁', catalogId:'gift-639'),
    LuckyPrize(id:'gift-638',  name:'gift-638',  coins:0, emoji:'🎁', catalogId:'gift-638'),
    LuckyPrize(id:'gift-637',  name:'gift-637',  coins:0, emoji:'🎁', catalogId:'gift-637'),
    LuckyPrize(id:'gift-636',  name:'gift-636',  coins:0, emoji:'🎁', catalogId:'gift-636'),
    LuckyPrize(id:'gift-635',  name:'gift-635',  coins:0, emoji:'🎁', catalogId:'gift-635'),
    LuckyPrize(id:'gift-647',  name:'gift-647',  coins:0, emoji:'🎁', catalogId:'gift-647'),

    // ── gift-1049 prizes ─────────────────────────────────────────
    LuckyPrize(id:'gift-469',  name:'gift-469',  coins:0, emoji:'🎁', catalogId:'gift-469'),
    LuckyPrize(id:'gift-808',  name:'gift-808',  coins:0, emoji:'🎁', catalogId:'gift-808'),
    LuckyPrize(id:'gift-547',  name:'gift-547',  coins:0, emoji:'🎁', catalogId:'gift-547'),
    LuckyPrize(id:'gift-1082', name:'gift-1082', coins:0, emoji:'🎁', catalogId:'gift-1082'),
    LuckyPrize(id:'gift-807',  name:'gift-807',  coins:0, emoji:'🎁', catalogId:'gift-807'),
    LuckyPrize(id:'gift-789',  name:'gift-789',  coins:0, emoji:'🎁', catalogId:'gift-789'),
    LuckyPrize(id:'gift-682',  name:'gift-682',  coins:0, emoji:'🎁', catalogId:'gift-682'),
    LuckyPrize(id:'gift-502',  name:'gift-502',  coins:0, emoji:'🎁', catalogId:'gift-502'),
    LuckyPrize(id:'gift-1036', name:'gift-1036', coins:0, emoji:'🎁', catalogId:'gift-1036'),
    LuckyPrize(id:'gift-542',  name:'gift-542',  coins:0, emoji:'🎁', catalogId:'gift-542'),
    LuckyPrize(id:'gift-604',  name:'gift-604',  coins:0, emoji:'🎁', catalogId:'gift-604'),
    LuckyPrize(id:'gift-1035', name:'gift-1035', coins:0, emoji:'🎁', catalogId:'gift-1035'),

    // ── gift-1048 prizes ─────────────────────────────────────────
    LuckyPrize(id:'gift-480',  name:'gift-480',  coins:0, emoji:'🎁', catalogId:'gift-480'),
    LuckyPrize(id:'gift-712',  name:'gift-712',  coins:0, emoji:'🎁', catalogId:'gift-712'),
    LuckyPrize(id:'gift-856',  name:'gift-856',  coins:0, emoji:'🎁', catalogId:'gift-856'),
    LuckyPrize(id:'gift-567',  name:'gift-567',  coins:0, emoji:'🎁', catalogId:'gift-567'),
    LuckyPrize(id:'gift-651',  name:'gift-651',  coins:0, emoji:'🎁', catalogId:'gift-651'),
    LuckyPrize(id:'gift-505',  name:'gift-505',  coins:0, emoji:'🎁', catalogId:'gift-505'),
    LuckyPrize(id:'gift-855',  name:'gift-855',  coins:0, emoji:'🎁', catalogId:'gift-855'),
    LuckyPrize(id:'gift-750',  name:'gift-750',  coins:0, emoji:'🎁', catalogId:'gift-750'),
    LuckyPrize(id:'gift-666',  name:'gift-666',  coins:0, emoji:'🎁', catalogId:'gift-666'),
  ];

  static final Map<String, LuckyPrize> _prizeMap = {
    for (final p in _allPrizes) p.id: p,
  };

  static LuckyPrize? findPrize(String id) => _prizeMap[id];

  /// Enriches a LuckyPrize with the best available display data.
  ///
  /// Priority order (highest to lowest):
  ///   1. Server-resolved fields from index() JOIN  — always current, no race.
  ///   2. LiveStreamService gift catalogue           — if already fetched.
  ///   3. Static _allPrizes table                   — slug fallback.
  ///
  /// Pass [item] to allow the server fields to be used; when called without
  /// it (legacy path) the behaviour is identical to before.
  static LuckyPrize resolveDisplay(LuckyPrize prize, {BackpackItem? item}) {
    // ── 1. Server fields win when present ──────────────────────────────────
    if (item != null) {
      final sName  = item.serverName;
      final sCoins = item.serverCoins;
      final sEmoji = item.serverEmoji;
      final sImage = item.serverImageUrl;
      if (sName != null && sName.isNotEmpty && sCoins != null) {
        return LuckyPrize(
          id:        prize.id,
          catalogId: prize.catalogId,
          name:      sName,
          coins:     sCoins,
          emoji:     (sEmoji?.isNotEmpty == true) ? sEmoji! : prize.emoji,
          imageUrl:  (sImage?.isNotEmpty == true) ? sImage  : prize.imageUrl,
        );
      }
    }

    // ── 2. Gift catalogue (LiveStreamService) ─────────────────────────────
    final cid  = prize.catalogId;
    if (cid != null) {
      final gift = LiveStreamService().findById(cid);
      if (gift != null) {
        return LuckyPrize(
          id:        prize.id,
          catalogId: prize.catalogId,
          name:      gift.name,
          coins:     gift.coins,
          emoji:     gift.fallbackEmoji,
          imageUrl:  gift.imageUrl.isNotEmpty ? gift.imageUrl : null,
        );
      }
    }

    // ── 3. Static table / raw prize ───────────────────────────────────────
    return prize;
  }

  // ─────────────────────────────────────────────────────────────────
  //  Draw tables  (gift_id → list of entries with weights)
  // ─────────────────────────────────────────────────────────────────
  static LuckyPrize _p(String id) =>
      _prizeMap[id] ?? LuckyPrize(id: id, name: id, coins: 0, emoji: '🎁');

  static final Map<String, List<_DrawEntry>> _tables = {
    'candy_heartbeat': [
      _DrawEntry(_p('frozen_ears'),     0.81),
      _DrawEntry(_p('snowman_bell'),    1.75),
      _DrawEntry(_p('first_snow_vow'),  3.85),
      _DrawEntry(_p('magic_snowball'),  5.56),
      _DrawEntry(_p('swiss_roll'),      7.69),
      _DrawEntry(_p('heart_airplane'), 20.51),
      _DrawEntry(_p('ice_rose'),       29.06),
      _DrawEntry(_p('love_love'),      30.77),
    ],
    'candy_temptation': [
      _DrawEntry(_p('blue_crystal_love'),   0.05),
      _DrawEntry(_p('king_crown'),          0.14),
      _DrawEntry(_p('ice_snow_sweetheart'), 0.26),
      _DrawEntry(_p('sweet_honey'),         0.70),
      _DrawEntry(_p('window_girl'),         1.40),
      _DrawEntry(_p('flower_fairy'),        3.80),
      _DrawEntry(_p('ice_sealed_rose'),     7.55),
      _DrawEntry(_p('radiant_key'),        15.10),
      _DrawEntry(_p('first_snow_vow'),     20.00),
      _DrawEntry(_p('magic_snowball'),     23.40),
      _DrawEntry(_p('crystal_fish_lamp'), 27.60),
    ],
    'wish_confession': [
      _DrawEntry(_p('cherry_bloom'),       0.00001),
      _DrawEntry(_p('heart_flutter'),      0.18),
      _DrawEntry(_p('romantic_archer'),    0.61),
      _DrawEntry(_p('flower_fairy'),       1.47),
      _DrawEntry(_p('flowing_dream_boat'), 0.98),
      _DrawEntry(_p('happy_planet'),       3.67),
      _DrawEntry(_p('cute_spring_trip'),   4.90),
      _DrawEntry(_p('unicorn'),            7.35),
      _DrawEntry(_p('happy_meeting'),     12.25),
      _DrawEntry(_p('sagittarius_baby'),  19.60),
      _DrawEntry(_p('yaoyao_chair'),      24.49),
      _DrawEntry(_p('happy_burst'),       24.49),
    ],
    'wish_true_love': [
      _DrawEntry(_p('sparkling_encounter'), 0.00001),
      _DrawEntry(_p('scorpio_love'),        0.31),
      _DrawEntry(_p('romantic_trail'),      1.39),
      _DrawEntry(_p('sakura_garden'),       2.77),
      _DrawEntry(_p('romantic_scorpio'),    2.31),
      _DrawEntry(_p('death_scythe'),        5.39),
      _DrawEntry(_p('love_brush'),          9.24),
      _DrawEntry(_p('spring_fan'),         19.26),
      _DrawEntry(_p('cute_spring_trip'),   19.26),
      _DrawEntry(_p('dream_blue_whale'),   19.26),
      _DrawEntry(_p('wish_bottle'),        11.56),
      _DrawEntry(_p('happy_meeting'),       9.24),
    ],
    'candy_romantic': [
      _DrawEntry(_p('divine_awakening'),    0.04),
      _DrawEntry(_p('starry_dream'),        0.12),
      _DrawEntry(_p('queen_crown'),         0.30),
      _DrawEntry(_p('winter_warmth'),       0.70),
      _DrawEntry(_p('snow_bunny_spirit'),   1.54),
      _DrawEntry(_p('love_snow_fly'),       3.10),
      _DrawEntry(_p('apricot_drizzle'),     7.70),
      _DrawEntry(_p('carnival_rocket'),    12.20),
      _DrawEntry(_p('snowflake_dance'),    20.70),
      _DrawEntry(_p('peach_fox'),          20.70),
      _DrawEntry(_p('first_snow_vow'),     17.60),
      _DrawEntry(_p('ice_crystal_pendant'),15.30),
    ],
    'gift-470': [
      _DrawEntry(_p('gift-876'),  0.81),
      _DrawEntry(_p('gift-1316'), 1.75),
      _DrawEntry(_p('gift-1315'), 3.85),
      _DrawEntry(_p('gift-1313'), 5.56),
      _DrawEntry(_p('gift-849'),  7.69),
      _DrawEntry(_p('gift-1057'), 20.51),
      _DrawEntry(_p('gift-1309'), 29.06),
      _DrawEntry(_p('gift-1054'), 30.77),
    ],
    'gift-471': [
      _DrawEntry(_p('gift-845'),  0.05),
      _DrawEntry(_p('gift-1319'), 0.14),
      _DrawEntry(_p('gift-1318'), 0.26),
      _DrawEntry(_p('gift-706'),  0.70),
      _DrawEntry(_p('gift-625'),  1.40),
      _DrawEntry(_p('gift-1077'), 3.80),
      _DrawEntry(_p('gift-829'),  7.55),
      _DrawEntry(_p('gift-825'),  15.10),
      _DrawEntry(_p('gift-1315'), 20.00),
      _DrawEntry(_p('gift-1313'), 23.40),
      _DrawEntry(_p('gift-947'),  27.60),
    ],
    'gift-616': [
      _DrawEntry(_p('gift-1322'), 0.04),
      _DrawEntry(_p('gift-1089'), 0.12),
      _DrawEntry(_p('gift-1320'), 0.30),
      _DrawEntry(_p('gift-886'),  0.70),
      _DrawEntry(_p('gift-884'),  1.54),
      _DrawEntry(_p('gift-833'),  3.10),
      _DrawEntry(_p('gift-739'),  7.70),
      _DrawEntry(_p('gift-830'),  12.20),
      _DrawEntry(_p('gift-875'),  20.70),
      _DrawEntry(_p('gift-779'),  20.70),
      _DrawEntry(_p('gift-1315'), 17.60),
      _DrawEntry(_p('gift-1312'), 15.30),
    ],
    'gift-606': [
      _DrawEntry(_p('gift-643'),  0.10),
      _DrawEntry(_p('gift-642'),  0.25),
      _DrawEntry(_p('gift-641'),  0.71),
      _DrawEntry(_p('gift-640'),  1.42),
      _DrawEntry(_p('gift-639'),  4.01),
      _DrawEntry(_p('gift-638'),  8.01),
      _DrawEntry(_p('gift-637'),  16.02),
      _DrawEntry(_p('gift-636'),  21.37),
      _DrawEntry(_p('gift-635'),  23.15),
      _DrawEntry(_p('gift-647'),  24.93),
    ],
    'gift-1049': [
      _DrawEntry(_p('gift-469'),  0.01),
      _DrawEntry(_p('gift-808'),  0.31),
      _DrawEntry(_p('gift-547'),  1.39),
      _DrawEntry(_p('gift-1082'), 2.77),
      _DrawEntry(_p('gift-807'),  2.31),
      _DrawEntry(_p('gift-789'),  5.39),
      _DrawEntry(_p('gift-682'),  9.24),
      _DrawEntry(_p('gift-502'),  19.26),
      _DrawEntry(_p('gift-1036'), 19.26),
      _DrawEntry(_p('gift-542'),  19.26),
      _DrawEntry(_p('gift-604'),  11.56),
      _DrawEntry(_p('gift-1035'), 9.24),
    ],
    'gift-1048': [
      _DrawEntry(_p('gift-480'),  0.01),
      _DrawEntry(_p('gift-712'),  0.18),
      _DrawEntry(_p('gift-856'),  0.61),
      _DrawEntry(_p('gift-1077'), 1.47),
      _DrawEntry(_p('gift-567'),  0.98),
      _DrawEntry(_p('gift-651'),  3.67),
      _DrawEntry(_p('gift-1036'), 4.90),
      _DrawEntry(_p('gift-505'),  7.35),
      _DrawEntry(_p('gift-1035'), 12.25),
      _DrawEntry(_p('gift-855'),  19.60),
      _DrawEntry(_p('gift-750'),  24.49),
      _DrawEntry(_p('gift-666'),  24.49),
    ],
  };

  static const Set<String> luckyDrawGiftIds = {
    'candy_heartbeat',
    'candy_temptation',
    'wish_confession',
    'candy_romantic',
    'wish_true_love',
    'gift-470',
    'gift-471',
    'gift-616',
    'gift-606',
    'gift-1049',
    'gift-1048',
  };

  static bool isLuckyDraw(String giftId) => luckyDrawGiftIds.contains(giftId);

  // ─────────────────────────────────────────────────────────────────
  //  Draw
  // ─────────────────────────────────────────────────────────────────
  LuckyPrize draw(String giftId) {
    final table = _tables[giftId];
    if (table == null || table.isEmpty) return _p('love_love');
    final totalWeight = table.fold<double>(0, (s, e) => s + e.weight);
    double pick = _rng.nextDouble() * totalWeight;
    for (final entry in table) {
      pick -= entry.weight;
      if (pick <= 0) return entry.prize;
    }
    return table.last.prize;
  }

  static List<_DrawEntry> tableFor(String giftId) {
    final t = _tables[giftId] ?? [];
    return [...t]..sort((a, b) => b.prize.coins.compareTo(a.prize.coins));
  }

  // ─────────────────────────────────────────────────────────────────
  //  HTTP helpers
  // ─────────────────────────────────────────────────────────────────

  Future<Map<String, String>> _headers() async {
    final token = await getAuthToken();
    return {
      'Authorization': 'Bearer $token',
      'Accept':        'application/json',
      'Content-Type':  'application/json',
    };
  }

  // ─────────────────────────────────────────────────────────────────
  //  init() / refresh()
  // ─────────────────────────────────────────────────────────────────

  Future<void> init() async {
    try {
      final res = await http.get(
        Uri.parse('$smBaseUrl/api/backpack'),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (body['data'] as List? ?? []);
        _items = list
            .map((j) => BackpackItem.fromJson(
                Map<String, dynamic>.from(j as Map), findPrize))
            .whereType<BackpackItem>()
            .toList();
      }
    } catch (_) {
      // Non-fatal — show empty backpack, user can pull to refresh.
    }
    _ctrl.add(items);
  }

  Future<void> refresh() => init();

  // ─────────────────────────────────────────────────────────────────
  //  addItem()
  // ─────────────────────────────────────────────────────────────────

  Future<void> addItem(LuckyPrize prize, String wonFrom) async {
    final instanceId =
        '${DateTime.now().millisecondsSinceEpoch}_${_rng.nextInt(9999)}';
    final wonAt = DateTime.now();

    final item = BackpackItem(
      instanceId: instanceId,
      prize:      prize,
      wonFrom:    wonFrom,
      wonAt:      wonAt,
    );
    _items.add(item);
    _ctrl.add(items);

    try {
      await http.post(
        Uri.parse('$smBaseUrl/api/backpack/add'),
        headers: await _headers(),
        body: jsonEncode({
          'instance_id': instanceId,
          'prize_id':    prize.id,
          'won_from':    wonFrom,
          'won_at':      wonAt.toIso8601String(),
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Fire-and-forget — item stays local if server sync fails.
    }
  }

  // ─────────────────────────────────────────────────────────────────
  //  removeItemLocally()
  //  Removes an item from the in-memory list and notifies listeners.
  //  Only call this AFTER the server has confirmed the operation —
  //  never call it optimistically before the network round-trip.
  // ─────────────────────────────────────────────────────────────────

  void removeItemLocally(String instanceId) {
    _items.removeWhere((i) => i.instanceId == instanceId);
    _ctrl.add(items);
  }

  // ─────────────────────────────────────────────────────────────────
  //  sendBackpackGift()
  //
  //  Sends a backpack item as a live-stream gift via
  //  POST /api/backpack/{instanceId}/send.
  //
  //  The server atomically:
  //    1. Verifies ownership and that at least one other user is present.
  //    2. Removes the item from the backpack.
  //    3. Fires a LiveGiftEvent so the animation plays for everyone.
  //
  //  No coins are deducted — backpack items were already paid for
  //  via a lucky draw.
  //
  //  Throws [NoRecipientsException] when the sender is alone.
  //  Throws [Exception] on any other HTTP error.
  //  On success, removes the item from the local cache.
  // ─────────────────────────────────────────────────────────────────

  /// Sends a backpack item as a live-stream gift.
  ///
  /// [receiverUid] is the DB user-id of a specific recipient.
  /// When null/empty the gift is broadcast to everyone in the room.
  ///
  /// The server credits floor(prize.coins × 0.70) to each receiver —
  /// no coins are deducted from the sender.
  Future<void> sendBackpackGift(
    String instanceId,
    String channel, {
    bool    isPc        = false,
    String? receiverUid,
    String? receiverName,
  }) async {
    final body = <String, dynamic>{'channel': channel, 'pc': isPc};
    if (receiverUid != null && receiverUid.isNotEmpty) {
      body['receiver_uid']  = receiverUid;
      body['receiver_name'] = receiverName ?? '';
    }

    final res = await http.post(
      Uri.parse('$smBaseUrl/api/backpack/$instanceId/send'),
      headers: await _headers(),
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode == 422) {
      final j    = jsonDecode(res.body) as Map<String, dynamic>;
      final code = j['code'] as String? ?? '';
      if (code == 'no_recipients') throw NoRecipientsException();
      throw Exception(j['error'] ?? 'Send failed (422)');
    }
    if (res.statusCode == 409) {
      throw Exception('This item was already sent or removed.');
    }
    if (res.statusCode == 404) {
      throw Exception('Item not found in your backpack.');
    }
    if (res.statusCode != 200) {
      throw Exception('Send failed (HTTP ${res.statusCode})');
    }

    // Capture the gift id BEFORE removing the item locally.
    final giftId = _items
        .firstWhere(
          (i) => i.instanceId == instanceId,
          orElse: () => BackpackItem(
            instanceId: instanceId,
            prize: LuckyPrize(id: instanceId, name: '', coins: 0, emoji: ''),
            wonFrom: '',
            wonAt: DateTime.now(),
          ),
        )
        .prize
        .catalogId ?? instanceId;

    // Server confirmed removal — now safe to update local state.
    removeItemLocally(instanceId);

    // Record a backpack_send transaction in wallet history so the user
    // can see which item was sent and when (no coin deduction involved).
    unawaited(WalletService().recordTransaction(
      type:      'backpack_send',
      reference: giftId,
    ));
  }

  // ─────────────────────────────────────────────────────────────────
  //  discardItem()
  //  Sends POST /api/backpack/{instanceId}/discard which credits 70 %
  //  of the prize's coin value to the wallet, then removes the item.
  //
  //  Returns a [DiscardResult] with the credited amount and new
  //  wallet balance so the caller can update WalletService without
  //  an extra round-trip.
  //
  //  Throws on HTTP error so the caller can show an error message.
  // ─────────────────────────────────────────────────────────────────

  Future<DiscardResult> discardItem(String instanceId) async {
    // Optimistic local removal for instant UI feedback
    _items.removeWhere((i) => i.instanceId == instanceId);
    _ctrl.add(items);

    final res = await http.post(
      Uri.parse('$smBaseUrl/api/backpack/$instanceId/discard'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      // Rollback is not straightforward here — refresh from server instead.
      await refresh();
      throw Exception('Discard failed (HTTP ${res.statusCode})');
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return DiscardResult.fromJson(json);
  }
}