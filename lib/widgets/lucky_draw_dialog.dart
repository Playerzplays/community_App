// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../services/backpack_service.dart';
import '../services/live_stream_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  LuckyDrawResult
// ─────────────────────────────────────────────────────────────────────────────

enum LuckyDrawAction { saved, sent, dismissed }

class LuckyDrawResult {
  /// All prizes drawn this session (length == qty).
  final List<LuckyPrize> prizes;

  /// What the user chose to do with the FIRST prize.
  final LuckyDrawAction action;

  const LuckyDrawResult(this.prizes, this.action);

  /// Convenience — first (or only) prize.
  LuckyPrize get prize => prizes.first;
}

// ─────────────────────────────────────────────────────────────────────────────
//  showLuckyDraw  — entry point
// ─────────────────────────────────────────────────────────────────────────────

Future<LuckyDrawResult?> showLuckyDraw({
  required BuildContext context,
  required String       giftId,
  required String       giftName,
  bool canSendNow = false,
  int  qty        = 1,   // total draws for this open
  /// Number of OTHER users currently in the live stream (i.e. potential
  /// receivers).  Used to cap how many prizes can be sent so that every
  /// receiver gets a whole-number share.  Only meaningful when
  /// [canSendNow] is true.  0 or negative means no cap is applied.
  int  receiverCount = 0,
  /// Called when the user taps "Open Now".  Must deduct coins and return
  /// true (proceed) or false (insufficient — abort the spin).
  /// Defaults to always-true so the dialog works standalone without a caller.
  Future<bool> Function()? onOpenNow,
}) {
  return showModalBottomSheet<LuckyDrawResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    enableDrag: false,
    builder: (_) => _LuckyDrawSheet(
      giftId:        giftId,
      giftName:      giftName,
      canSendNow:    canSendNow,
      qty:           qty.clamp(1, 20),
      receiverCount: receiverCount.clamp(0, 999),
      onOpenNow:     onOpenNow ?? () async => true,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  _LuckyDrawSheet
// ─────────────────────────────────────────────────────────────────────────────

class _LuckyDrawSheet extends StatefulWidget {
  final String giftId;
  final String giftName;
  final bool   canSendNow;
  final int    qty;
  /// Number of other live-stream participants (excluding the sender).
  /// 0 means "everyone / no cap".
  final int    receiverCount;

  final Future<bool> Function() onOpenNow;

  const _LuckyDrawSheet({
    required this.giftId,
    required this.giftName,
    required this.canSendNow,
    required this.qty,
    required this.receiverCount,
    required this.onOpenNow,
  });

  @override
  State<_LuckyDrawSheet> createState() => _LuckyDrawSheetState();
}

enum _Phase { idle, spinning, reveal }

class _LuckyDrawSheetState extends State<_LuckyDrawSheet>
    with TickerProviderStateMixin {

  final _bpSvc = BackpackService();

  late AnimationController _spinCtrl;
  late AnimationController _revealCtrl;
  late Animation<double>   _spinAnim;
  late Animation<double>   _scaleAnim;
  late Animation<double>   _fadeAnim;

  _Phase           _phase     = _Phase.idle;
  List<LuckyPrize> _prizes    = [];
  bool             _showTable = false;

  // Selection state — populated once reveal starts, capped to _maxSendable.
  Set<int> _selectedIndices         = {};
  bool     _showNoSelectionAlert    = false;
  bool     _showMaxSelectionAlert   = false;
  Timer?   _alertTimer;
  Timer?   _maxAlertTimer;

  int    _slotIndex = 0;
  Timer? _slotTimer;
  final  _rng = Random();
  List<LuckyPrize> _tableItems = [];

  // ── How many prizes may be selected for sending ───────────────────────────
  //
  // With N prizes and R receivers the maximum sendable count is
  //   floor(N / R) * R
  // so that each receiver gets exactly floor(N/R) prizes (a whole number).
  //
  // Examples:
  //   5 prizes, 2 receivers  →  floor(5/2)*2 = 4  (1 forced to backpack)
  //   5 prizes, 3 receivers  →  floor(5/3)*3 = 3  (2 forced to backpack)
  //   5 prizes, 5 receivers  →  5                 (all can be sent)
  //   5 prizes, 0 receivers  →  5                 (no cap — "send to everyone")
  int get _maxSendable {
    if (!widget.canSendNow) return _prizes.length;
    final r = widget.receiverCount;
    if (r <= 0 || r >= _prizes.length) return _prizes.length;
    return (_prizes.length ~/ r) * r;
  }

  /// Prizes that will be saved to the backpack because they cannot be sent
  /// (i.e. _prizes.length − _maxSendable).
  int get _forcedBackpackCount => _prizes.length - _maxSendable;

  @override
  void initState() {
    super.initState();
    _tableItems = BackpackService.tableFor(widget.giftId)
        .map((e) => BackpackService.resolveDisplay(e.prize))
        .toList();

    _spinCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2200));
    _spinAnim = CurvedAnimation(parent: _spinCtrl, curve: Curves.easeInOut);

    _revealCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.3), weight: 60),
      TweenSequenceItem(tween: Tween(begin: 1.3, end: 1.0), weight: 40),
    ]).animate(CurvedAnimation(parent: _revealCtrl, curve: Curves.easeOut));
    _fadeAnim = Tween<double>(begin: 0, end: 1)
        .animate(CurvedAnimation(parent: _revealCtrl, curve: Curves.easeIn));
  }

  @override
  void dispose() {
    _slotTimer?.cancel();
    _alertTimer?.cancel();
    _maxAlertTimer?.cancel();
    _spinCtrl.dispose();
    _revealCtrl.dispose();
    super.dispose();
  }

  // ── Commits the draw; user cannot go back after this ──
  Future<void> _startSpin() async {
    if (_phase != _Phase.idle) return;

    final ok = await widget.onOpenNow();
    if (!ok || !mounted) return;

    setState(() => _phase = _Phase.spinning);

    _prizes = List.generate(widget.qty, (_) => _bpSvc.draw(widget.giftId));

    _slotTimer = Timer.periodic(const Duration(milliseconds: 80), (t) {
      if (mounted && _tableItems.isNotEmpty) {
        setState(() => _slotIndex = _rng.nextInt(_tableItems.length));
      }
    });

    _spinCtrl.forward().then((_) async {
      _slotTimer?.cancel();
      setState(() {
        _phase = _Phase.reveal;
        // Pre-select prizes up to _maxSendable (first N prizes are selected
        // by default; any prizes beyond the cap start deselected so the
        // user is not confused about why "Send Now" might be blocked).
        final cap = _maxSendable;
        _selectedIndices = Set.from(List.generate(cap, (i) => i));
      });
      await _revealCtrl.forward();
    });
  }

  void _toggleSelection(int index) {
    setState(() {
      if (_selectedIndices.contains(index)) {
        // De-selecting is always allowed.
        _selectedIndices.remove(index);
        _showNoSelectionAlert  = false;
        _showMaxSelectionAlert = false;
        _alertTimer?.cancel();
        _maxAlertTimer?.cancel();
      } else {
        // Enforce the receiver-count cap before adding.
        if (_selectedIndices.length >= _maxSendable) {
          _showMaxSelectionAlert = true;
          _maxAlertTimer?.cancel();
          _maxAlertTimer = Timer(const Duration(seconds: 3), () {
            if (mounted) setState(() => _showMaxSelectionAlert = false);
          });
          return; // Do NOT add to selection.
        }
        _selectedIndices.add(index);
        _showNoSelectionAlert  = false;
        _alertTimer?.cancel();
      }
    });
  }

  void _saveAll() {
    if (_prizes.isEmpty) return;
    for (final p in _prizes) {
      _bpSvc.addItem(p, widget.giftId);
    }
    Navigator.pop(context, LuckyDrawResult(_prizes, LuckyDrawAction.saved));
  }

  void _sendSelected() {
    if (_prizes.isEmpty) return;

    // No prizes selected.
    if (_selectedIndices.isEmpty) {
      setState(() => _showNoSelectionAlert = true);
      _alertTimer?.cancel();
      _alertTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showNoSelectionAlert = false);
      });
      return;
    }

    // Save deselected prizes to the backpack before popping.
    for (int i = 0; i < _prizes.length; i++) {
      if (!_selectedIndices.contains(i)) {
        _bpSvc.addItem(_prizes[i], widget.giftId);
      }
    }

    final toSend = [
      for (int i = 0; i < _prizes.length; i++)
        if (_selectedIndices.contains(i)) _prizes[i],
    ];

    // NOTE: recordTransaction('lucky_draw_prize') is intentionally NOT called
    // here.  The dialog does not know whether sendGift will succeed — if the
    // stream ends or the call throws, the prizes fall back to the backpack and
    // no transaction should be recorded.  The caller (live_stream_screen) calls
    // recordTransaction after each successful sendGift instead.

    Navigator.pop(context, LuckyDrawResult(toSend, LuckyDrawAction.sent));
  }

  // ── Hint text shown below the send buttons ────────────────────────────────
  String get _sendHintText {
    if (_prizes.length <= 1) {
      return 'Tap the prize to toggle sending it.';
    }
    final forced = _forcedBackpackCount;
    if (forced > 0) {
      final r = widget.receiverCount;
      return 'Only $forced prize${forced > 1 ? 's' : ''} '
          'will be saved to backpack — '
          'max $_maxSendable can be sent to $r receiver${r > 1 ? 's' : ''} '
          '(${_maxSendable ~/ r} each).';
    }
    return 'Tap a prize to deselect it — only bordered prizes are sent.';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _phase == _Phase.idle,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF12122A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Container(width: 40, height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 16),

            // Title + qty badge
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(widget.giftName,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                if (widget.qty > 1) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFF6C3FBB), Color(0xFFE040FB)]),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('×${widget.qty}',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 13,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),

            // Lucky Draw toggle (only in idle)
            if (_phase == _Phase.idle)
              GestureDetector(
                onTap: () => setState(() => _showTable = !_showTable),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('Lucky Draw',
                      style: TextStyle(color: Colors.purple[200], fontSize: 13)),
                  const SizedBox(width: 4),
                  Icon(_showTable
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      color: Colors.purple[200], size: 16),
                ]),
              ),
            if (_showTable && _phase == _Phase.idle) ...[
              const SizedBox(height: 10),
              _PrizeTable(giftId: widget.giftId),
            ],
            const SizedBox(height: 24),

            // Spin / reveal widget
            _SpinArea(
              phase:           _phase,
              qty:             widget.qty,
              slotPrize:       _tableItems.isNotEmpty
                  ? _tableItems[_slotIndex % _tableItems.length]
                  : null,
              prizes:          _prizes,
              spinAnim:        _spinAnim,
              scaleAnim:       _scaleAnim,
              fadeAnim:        _fadeAnim,
              selectedIndices: _selectedIndices,
              onToggle:        _phase == _Phase.reveal ? _toggleSelection : null,
            ),
            const SizedBox(height: 16),

            // ── No-selection alert ──────────────────────────────────────────
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _showNoSelectionAlert
                  ? const _InlineAlert(
                      key: ValueKey('no-sel-alert'),
                      color: Colors.redAccent,
                      message: 'Select at least one prize to send.',
                    )
                  : const SizedBox(key: ValueKey('no-sel-empty'), height: 0),
            ),

            // ── Max-selection alert (receiver cap) ──────────────────────────
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _showMaxSelectionAlert
                  ? _InlineAlert(
                      key: const ValueKey('max-sel-alert'),
                      color: Colors.orangeAccent,
                      message: () {
                        final r = widget.receiverCount;
                        final max = _maxSendable;
                        final forced = _forcedBackpackCount;
                        if (r > 0 && forced > 0) {
                          return 'You can only send $max prize${max > 1 ? 's' : ''} '
                              'to $r receiver${r > 1 ? 's' : ''} '
                              '(${max ~/ r} each). '
                              '$forced prize${forced > 1 ? 's' : ''} '
                              'must stay in your backpack.';
                        }
                        return 'You have reached the maximum number of prizes that can be sent.';
                      }(),
                    )
                  : const SizedBox(key: ValueKey('max-sel-empty'), height: 0),
            ),
            const SizedBox(height: 8),

            // Buttons
            if (_phase == _Phase.idle) ...[
              const Text(
                'You can close this before tapping — you can still quit now.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 10),
              ),
              const SizedBox(height: 10),
              _GradientButton(
                label: widget.qty > 1
                    ? '✨  Open Now  (×${widget.qty})'
                    : '✨  Open Now',
                onTap: () => _startSpin(),
              ),
            ] else if (_phase == _Phase.reveal && _prizes.isNotEmpty) ...[
              Row(children: [
                Expanded(
                  child: _GhostButton(
                    label: _prizes.length > 1
                        ? '🎒  Save All (×${_prizes.length})'
                        : '🎒  Save to Backpack',
                    onTap: _saveAll,
                  ),
                ),
                if (widget.canSendNow) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _GradientButton(
                      label: _selectedIndices.length > 1
                          ? '🎁  Send (${_selectedIndices.length})'
                          : '🎁  Send Now',
                      onTap: _sendSelected,
                    ),
                  ),
                ],
              ]),
              if (widget.canSendNow) ...[
                const SizedBox(height: 6),
                Text(
                  _sendHintText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white38, fontSize: 10),
                ),
              ],
            ] else ...[
              const SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator(
                    color: Colors.purpleAccent, strokeWidth: 2)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  _InlineAlert  — reusable inline alert banner
// ─────────────────────────────────────────────────────────────────────────────

class _InlineAlert extends StatelessWidget {
  final String message;
  final Color  color;
  const _InlineAlert({super.key, required this.message, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      // ignore: deprecated_member_use
      color: color.withOpacity(0.12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withOpacity(0.45)),
    ),
    child: Row(children: [
      Icon(Icons.info_outline, color: color, size: 16),
      const SizedBox(width: 8),
      Expanded(
        child: Text(message,
            style: TextStyle(color: color, fontSize: 12)),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  _SpinArea
// ─────────────────────────────────────────────────────────────────────────────

class _SpinArea extends StatelessWidget {
  final _Phase             phase;
  final int                qty;
  final LuckyPrize?        slotPrize;
  final List<LuckyPrize>   prizes;
  final Animation<double>  spinAnim;
  final Animation<double>  scaleAnim;
  final Animation<double>  fadeAnim;
  final Set<int>           selectedIndices;
  final void Function(int)? onToggle;

  const _SpinArea({
    required this.phase,
    required this.qty,
    required this.slotPrize,
    required this.prizes,
    required this.spinAnim,
    required this.scaleAnim,
    required this.fadeAnim,
    required this.selectedIndices,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.purpleAccent.withOpacity(0.25)),
      ),
      child: AnimatedBuilder(
        animation: Listenable.merge([spinAnim, scaleAnim, fadeAnim]),
        builder: (_, __) {
          // ── Idle ──
          if (phase == _Phase.idle) {
            return Column(children: [
              const Text('🎲', style: TextStyle(fontSize: 52)),
              const SizedBox(height: 8),
              Text(
                qty > 1
                    ? 'Tap "Open Now" to reveal your $qty prizes!'
                    : 'Tap "Open Now" to reveal your prize!',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ]);
          }

          // ── Spinning ──
          if (phase == _Phase.spinning) {
            final p = slotPrize;
            return Column(children: [
              Transform.rotate(
                angle: spinAnim.value * 2 * pi * 4,
                child: p?.imageUrl != null
                    ? Image.network(p!.imageUrl!, width: 60, height: 60,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) =>
                            Text(p.emoji, style: const TextStyle(fontSize: 60)))
                    : Text(p?.emoji ?? '🎁', style: const TextStyle(fontSize: 60)),
              ),
              const SizedBox(height: 8),
              Text(p?.name ?? '...',
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      fontWeight: FontWeight.w600)),
              if (qty > 1) ...[
                const SizedBox(height: 4),
                Text('Drawing $qty prizes…',
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ]);
          }

          // ── Reveal ──
          if (prizes.isEmpty) return const SizedBox.shrink();

          // Single prize — classic centered.
          if (qty == 1) {
            final p        = BackpackService.resolveDisplay(prizes.first);
            final selected = selectedIndices.contains(0);
            return Column(children: [
              ScaleTransition(
                scale: scaleAnim,
                child: FadeTransition(
                  opacity: fadeAnim,
                  child: GestureDetector(
                    onTap: () => onToggle?.call(0),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: selected
                            ? [BoxShadow(
                                color: Colors.purpleAccent.withOpacity(0.55),
                                blurRadius: 20,
                                spreadRadius: 6,
                              )]
                            : [],
                      ),
                      child: Opacity(
                        opacity: selected ? 1.0 : 0.4,
                        child: _PrizeCircle(
                            prize: p, size: 72, selected: selected),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeTransition(
                opacity: fadeAnim,
                child: Text(p.name,
                    style: TextStyle(
                        color: selected ? Colors.white : Colors.white38,
                        fontSize: 18,
                        fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 4),
              FadeTransition(
                opacity: fadeAnim,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Text('🪙', style: TextStyle(fontSize: 14)),
                  const SizedBox(width: 4),
                  Text('${p.coins} coins',
                      style: TextStyle(
                          color: selected
                              ? const Color(0xFFFFD700)
                              : Colors.white24,
                          fontSize: 14)),
                ]),
              ),
            ]);
          }

          // Multi-prize — horizontal scroll.
          return FadeTransition(
            opacity: fadeAnim,
            child: Column(children: [
              Text('You won ${prizes.length} prizes! 🎉',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              SizedBox(
                height: 130,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  itemCount: prizes.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final p        = BackpackService.resolveDisplay(prizes[i]);
                    final selected = selectedIndices.contains(i);
                    return ScaleTransition(
                      scale: scaleAnim,
                      child: GestureDetector(
                        onTap: () => onToggle?.call(i),
                        child: _PrizeTile(prize: p, selected: selected),
                      ),
                    );
                  },
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  _PrizeCircle  — single-prize reveal widget
// ─────────────────────────────────────────────────────────────────────────────

class _PrizeCircle extends StatelessWidget {
  final LuckyPrize prize;
  final double     size;
  final bool       selected;
  const _PrizeCircle({required this.prize, required this.size, this.selected = true});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.purpleAccent.withOpacity(selected ? 0.15 : 0.05),
      border: Border.all(
        color: selected
            ? Colors.purpleAccent.withOpacity(0.8)
            : Colors.white12,
        width: selected ? 2.5 : 1,
      ),
      boxShadow: selected
          ? [BoxShadow(
              color: Colors.purpleAccent.withOpacity(0.3),
              blurRadius: 24,
              spreadRadius: 4,
            )]
          : [],
    ),
    child: prize.imageUrl != null
        ? Image.network(prize.imageUrl!, width: size, height: size,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                Text(prize.emoji, style: TextStyle(fontSize: size * 0.8)))
        : Text(prize.emoji, style: TextStyle(fontSize: size * 0.8)),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  _PrizeTile  — compact card in multi-prize scroll row
// ─────────────────────────────────────────────────────────────────────────────

class _PrizeTile extends StatelessWidget {
  final LuckyPrize prize;
  final bool       selected;
  const _PrizeTile({required this.prize, this.selected = true});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    width: 90,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    decoration: BoxDecoration(
      color: selected
          ? Colors.purpleAccent.withOpacity(0.15)
          : Colors.white.withOpacity(0.04),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: selected
            ? Colors.purpleAccent.withOpacity(0.8)
            : Colors.white12,
        width: selected ? 2 : 1,
      ),
      boxShadow: selected
          ? [BoxShadow(
              color: Colors.purpleAccent.withOpacity(0.25),
              blurRadius: 10,
              spreadRadius: 1,
            )]
          : [],
    ),
    child: Opacity(
      opacity: selected ? 1.0 : 0.35,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          prize.imageUrl != null
              ? Image.network(prize.imageUrl!, width: 44, height: 44,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Text(prize.emoji, style: const TextStyle(fontSize: 36)))
              : Text(prize.emoji, style: const TextStyle(fontSize: 36)),
          const SizedBox(height: 6),
          Text(prize.name,
              style: const TextStyle(
                  color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600),
              maxLines: 2, overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center),
          const SizedBox(height: 3),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Text('🪙', style: TextStyle(fontSize: 9)),
            const SizedBox(width: 2),
            Text('${prize.coins}',
                style: const TextStyle(color: Color(0xFFFFD700), fontSize: 9)),
          ]),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  _PrizeTable  — expandable probability list
// ─────────────────────────────────────────────────────────────────────────────

class _PrizeTable extends StatelessWidget {
  final String giftId;
  const _PrizeTable({required this.giftId});

  @override
  Widget build(BuildContext context) {
    final rows = BackpackService.tableFor(giftId);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(children: [
        const Row(children: [
          Expanded(child: Text('Prize', style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w600))),
          SizedBox(width: 50, child: Center(child: Text('Coins', style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w600)))),
          SizedBox(width: 55, child: Center(child: Text('Chance', style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w600)))),
        ]),
        const Divider(color: Colors.white12, height: 12),
        ...rows.map((e) {
          final p   = BackpackService.resolveDisplay(e.prize);
          final pct = e.weight < 0.01 ? '~0%' : '${e.weight.toStringAsFixed(2)}%';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(
                width: 28, height: 28,
                child: p.imageUrl != null
                    ? Image.network(p.imageUrl!, fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) =>
                            Text(p.emoji, style: const TextStyle(fontSize: 20)))
                    : Text(p.emoji, style: const TextStyle(fontSize: 20)),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(p.name,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              SizedBox(width: 50, child: Center(
                child: Text('${p.coins}',
                    style: const TextStyle(color: Color(0xFFFFD700), fontSize: 11)),
              )),
              SizedBox(width: 55, child: Center(
                child: Text(pct,
                    style: TextStyle(
                        color: e.weight > 15 ? Colors.greenAccent : Colors.white54,
                        fontSize: 11, fontWeight: FontWeight.w600)),
              )),
            ]),
          );
        }),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Buttons
// ─────────────────────────────────────────────────────────────────────────────

class _GradientButton extends StatelessWidget {
  final String       label;
  final VoidCallback onTap;
  const _GradientButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: double.infinity, height: 50,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFF6C3FBB), Color(0xFFE040FB)]),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [BoxShadow(
            color: const Color(0xFFAB47BC).withOpacity(0.4),
            blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Center(child: Text(label,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
    ),
  );
}

class _GhostButton extends StatelessWidget {
  final String       label;
  final VoidCallback onTap;
  const _GhostButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 50,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.purpleAccent.withOpacity(0.6)),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Center(child: Text(label,
          style: const TextStyle(
              color: Colors.purpleAccent,
              fontWeight: FontWeight.w600,
              fontSize: 13))),
    ),
  );
}