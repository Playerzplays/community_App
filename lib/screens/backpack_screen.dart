// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'package:flutter/material.dart';
import '../services/backpack_service.dart';
import '../services/live_stream_service.dart';
import '../services/wallet_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  BackpackScreen  — full-screen backpack viewer (discard only)
// ─────────────────────────────────────────────────────────────────────────────

class BackpackScreen extends StatefulWidget {
  const BackpackScreen({Key? key}) : super(key: key);

  @override
  State<BackpackScreen> createState() => _BackpackScreenState();
}

class _BackpackScreenState extends State<BackpackScreen> {
  final _svc    = BackpackService();
  final _lss    = LiveStreamService();
  final _wallet = WalletService();
  StreamSubscription<List<BackpackItem>>? _sub;
  List<BackpackItem> _items = [];

  bool _refreshing     = false;
  bool _catalogueReady = false;

  @override
  void initState() {
    super.initState();
    _items = List.from(_svc.items);
    _sub = _svc.stream.listen((items) {
      if (mounted) setState(() { _items = List.from(items); _refreshing = false; });
    });
    _initCatalogueAndRefresh();
  }

  Future<void> _initCatalogueAndRefresh() async {
    if (!_lss.giftsFetched) await _lss.fetchGifts();
    if (mounted) setState(() => _catalogueReady = true);
    await _svc.refresh();
  }

  Future<void> _onRefresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    if (!_lss.giftsFetched) {
      await _lss.fetchGifts();
      if (mounted) setState(() => _catalogueReady = true);
    }
    await _svc.refresh();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  // ── Discard: shows confirmation with coin refund info, then calls
  //    discardItem() which credits 70 % server-side and updates wallet.
  void _discard(BackpackItem item) async {
    final prize       = BackpackService.resolveDisplay(item.prize, item: item);
    final refundCoins = (prize.coins * 0.70).floor();

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Discard item?',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Remove "${prize.name}" from your backpack?',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            if (refundCoins > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD700).withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFD700).withOpacity(0.35)),
                ),
                child: Row(children: [
                  const Text('🪙', style: TextStyle(fontSize: 16)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'You will receive $refundCoins coins\n(70% of ${prize.coins} coin value)',
                      style: const TextStyle(
                          color: Color(0xFFFFD700), fontSize: 12, height: 1.4),
                    ),
                  ),
                ]),
              ),
            ] else ...[
              const Text(
                'This item has no known coin value.\nNo coins will be credited.',
                style: TextStyle(color: Colors.orange, fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard',
                  style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold))),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final result = await _svc.discardItem(item.instanceId);
      _wallet.updateBalance(result.newBalance);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1A1A2E),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: result.coinsCredited > 0
                ? Text(
                    '✅ Discarded. +${result.coinsCredited} coins added to your wallet.',
                    style: const TextStyle(color: Colors.white),
                  )
                : const Text(
                    '🗑️ Item discarded.',
                    style: TextStyle(color: Colors.white70),
                  ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: Text('Failed to discard: $e',
                style: const TextStyle(color: Colors.white)),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1A2E),
        elevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎒 ', style: TextStyle(fontSize: 18)),
            const Text('Backpack',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            if (_items.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.purpleAccent.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${_items.length}',
                    style: const TextStyle(
                        color: Colors.purpleAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
          ],
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        color: Colors.purpleAccent,
        backgroundColor: const Color(0xFF1A1A2E),
        child: !_catalogueReady
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(
                      color: Colors.purpleAccent, strokeWidth: 2),
                  SizedBox(height: 16),
                  Text('Loading gifts…',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ]),
              )
            : _items.isEmpty
                ? LayoutBuilder(
                    builder: (ctx, c) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: SizedBox(
                          height: c.maxHeight, child: const _EmptyState()),
                    ),
                  )
                : _ItemGrid(
                    items:     _items,
                    onDiscard: _discard,
                  ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Empty state
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('🎒', style: TextStyle(fontSize: 64)),
          SizedBox(height: 16),
          Text('Your backpack is empty',
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text(
            'Buy lucky draw gifts during a live stream\nto collect prizes here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 13),
          ),
        ]),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  Item grid
// ─────────────────────────────────────────────────────────────────────────────

class _ItemGrid extends StatelessWidget {
  final List<BackpackItem>          items;
  final void Function(BackpackItem) onDiscard;

  const _ItemGrid({
    required this.items,
    required this.onDiscard,
  });

  Map<String, List<BackpackItem>> get _grouped {
    final m = <String, List<BackpackItem>>{};
    for (final item in items) {
      m.putIfAbsent(item.prize.id, () => []).add(item);
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final groups = _grouped.entries.toList()
      ..sort((a, b) =>
          BackpackService.resolveDisplay(b.value.first.prize,
                  item: b.value.first)
              .coins
              .compareTo(BackpackService.resolveDisplay(
                      a.value.first.prize, item: a.value.first)
                  .coins));

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: groups.length,
      itemBuilder: (_, i) {
        final group          = groups[i];
        final representative = group.value.last;
        final available      = group.value.length;
        return _ItemTile(
          item:      representative,
          count:     available,
          onDiscard: () => onDiscard(representative),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Item tile
// ─────────────────────────────────────────────────────────────────────────────

class _ItemTile extends StatelessWidget {
  final BackpackItem item;
  final int          count;
  final VoidCallback onDiscard;

  const _ItemTile({
    required this.item,
    required this.count,
    required this.onDiscard,
  });

  void _showOptions(BuildContext context) {
    final prize        = BackpackService.resolveDisplay(item.prize, item: item);
    final refundCoins  = (prize.coins * 0.70).floor();
    final wonFromLabel = _wonFromLabel();

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A2E),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            prize.imageUrl != null
                ? Image.network(prize.imageUrl!,
                    height: 64,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) =>
                        Text(prize.emoji, style: const TextStyle(fontSize: 48)))
                : Text(prize.emoji, style: const TextStyle(fontSize: 48)),
            const SizedBox(height: 8),
            Text(prize.name,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('${prize.coins} coins',
                style: const TextStyle(color: Color(0xFFFFD700), fontSize: 13)),
            const SizedBox(height: 4),
            Text('Won from: $wonFromLabel',
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            const SizedBox(height: 20),
            _OptionRow(
              icon:  Icons.currency_exchange,
              label: refundCoins > 0
                  ? 'Discard (+$refundCoins coins refund)'
                  : 'Discard',
              color: Colors.orange,
              onTap: () { Navigator.pop(context); onDiscard(); },
            ),
          ]),
        ),
      ),
    );
  }

  String _wonFromLabel() {
    final serverLabel = item.serverWonFromName;
    if (serverLabel != null && serverLabel.isNotEmpty) return serverLabel;

    final id = item.wonFrom;

    final catalogGift = LiveStreamService().findById(id);
    if (catalogGift != null && catalogGift.name.isNotEmpty) {
      return catalogGift.name;
    }

    const legacyMap = {
      'candy_heartbeat':  '心动糖果',
      'candy_temptation': '诱惑糖果',
      'wish_confession':  '告白许愿',
      'candy_romantic':   '浪漫糖果',
      'wish_true_love':   '真爱许愿',
    };
    return legacyMap[id] ?? id;
  }

  @override
  Widget build(BuildContext context) {
    final prize = BackpackService.resolveDisplay(item.prize, item: item);
    return GestureDetector(
      onTap: () => _showOptions(context),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A2E),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.purpleAccent.withOpacity(0.2)),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: prize.imageUrl != null
                          ? Image.network(prize.imageUrl!,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Text(prize.emoji,
                                  style: const TextStyle(fontSize: 40)))
                          : Text(prize.emoji,
                              style: const TextStyle(fontSize: 40)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(prize.name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center),
                  const SizedBox(height: 2),
                  Text('${prize.coins}🪙',
                      style: const TextStyle(
                          color: Color(0xFFFFD700), fontSize: 9)),
                ],
              ),
            ),
            // Quantity badge — how many of this prize type are in the backpack
            if (count > 1)
              Positioned(
                top: 6, right: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE040FB),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('×$count',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  final IconData     icon;
  final String       label;
  final Color        color;
  final VoidCallback onTap;

  const _OptionRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        leading: Icon(icon, color: color),
        title: Text(label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        dense: true,
      );
}