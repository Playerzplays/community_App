// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app_links/app_links.dart';
import '../services/wallet_service.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({Key? key}) : super(key: key);
  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _svc      = WalletService();
  final _appLinks = AppLinks();

  StreamSubscription<int>? _balanceSub;
  StreamSubscription<Uri>? _deepLinkSub;

  int     _balance       = 0;
  String? _processingId;
  String? _pendingOrderId;
  bool    _polling       = false;
  Timer?  _pollTimer;

  // Gateway toggle — 'billplz' (production) or 'stripe' (testing)
  String _gateway = 'billplz';

  // Tab controller — 0 = Top Up, 1 = History
  late TabController _tabCtrl;

  // Transaction history state
  final List<WalletTransaction> _txns      = [];
  bool _txnsLoading = false;
  bool _txnsHasMore = true;
  int  _txnsPage    = 1;
  final _txnScroll  = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabCtrl = TabController(length: 2, vsync: this)
      ..addListener(_onTabChange);

    _balance = _svc.balance;
    _balanceSub = _svc.balanceStream.listen((b) {
      if (mounted) setState(() => _balance = b);
    });
    _svc.fetchBalance().then((b) {
      if (mounted) setState(() => _balance = b);
    });
    _deepLinkSub = _appLinks.uriLinkStream.listen(_handleDeepLink);
    _txnScroll.addListener(_onTxnScroll);
  }

  void _onTabChange() {
    if (_tabCtrl.index == 1 && _txns.isEmpty && !_txnsLoading) {
      _loadTxns(reset: true);
    }
  }

  void _onTxnScroll() {
    if (_txnScroll.position.pixels >=
        _txnScroll.position.maxScrollExtent - 120) {
      _loadTxns();
    }
  }

  Future<void> _loadTxns({bool reset = false}) async {
    if (_txnsLoading) return;
    if (!reset && !_txnsHasMore) return;

    setState(() => _txnsLoading = true);

    if (reset) {
      _txns.clear();
      _txnsPage    = 1;
      _txnsHasMore = true;
    }

    try {
      final page = await _svc.fetchTransactions(page: _txnsPage);
      if (mounted) {
        setState(() {
          _txns.addAll(page.items);
          _txnsHasMore = page.hasMore;
          _txnsPage    = page.currentPage + 1;
        });
      }
    } catch (_) {}

    if (mounted) setState(() => _txnsLoading = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabCtrl.dispose();
    _pollTimer?.cancel();
    _balanceSub?.cancel();
    _deepLinkSub?.cancel();
    _txnScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pendingOrderId != null && !_polling) {
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted && _pendingOrderId != null && !_polling) {
          _showPaymentConfirmDialog(_pendingOrderId!);
        }
      });
    }
  }

  void _handleDeepLink(Uri uri) {
    if (uri.host != 'wallet') return;
    final orderId = uri.queryParameters['order_id'];
    final status  = uri.queryParameters['status'];
    if (orderId == null) return;

    _pendingOrderId = orderId;

    if (status == 'success') {
      if (!_polling) _startPolling(orderId);
    } else if (status == 'cancel') {
      setState(() => _pendingOrderId = null);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment cancelled.'), backgroundColor: Colors.orange));
    } else {
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted && !_polling) _showPaymentConfirmDialog(orderId);
      });
    }
  }

  Future<void> _purchase(TopUpPackage pkg) async {
    if (_processingId != null) return;
    setState(() => _processingId = pkg.id);
    try {
      final order = await _svc.createTopUpOrder(pkg.id, gateway: _gateway);
      _pendingOrderId = order.orderId;
      final uri = Uri.parse(order.paymentUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('Could not open payment page');
      }
    } catch (e) {
      _pendingOrderId = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Error: $e'), backgroundColor: Colors.red[800]));
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  void _startPolling(String orderId) {
    if (_polling) return;
    setState(() => _polling = true);
    int attempts = 0;
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (t) async {
      attempts++;
      final status = await _svc.checkOrderStatus(orderId);

      if (status == null && attempts < 5) return;

      t.cancel();
      if (mounted) setState(() { _polling = false; _pendingOrderId = null; });

      if (status?.isPaid == true) {
        _loadTxns(reset: true);
        _showSuccess(status!.creditedCoins, status.newBalance);
      } else if (status?.isFailed == true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Payment not found. If you did pay, contact support.'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 6)));
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Still verifying — check back in a moment.'),
              backgroundColor: Colors.blueGrey,
              duration: Duration(seconds: 5)));
        }
      }
    });
  }

  void _showPaymentConfirmDialog(String orderId) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('💳', style: TextStyle(fontSize: 44)),
          const SizedBox(height: 14),
          const Text('Did you complete\nthe payment?',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Let us know so we can update\nyour coin balance.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('Yes, I completed payment',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              onPressed: () { Navigator.pop(context); _startPolling(orderId); },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text("No, I didn't pay",
                  style: TextStyle(fontWeight: FontWeight.w600)),
              onPressed: () { Navigator.pop(context); _cancelOrder(orderId); },
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white60,
                side: const BorderSide(color: Colors.white24),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _cancelOrder(String orderId) async {
    await _svc.cancelOrder(orderId);
    if (mounted) {
      setState(() => _pendingOrderId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Order dismissed. Balance will update if payment arrives.'),
          backgroundColor: Colors.grey,
          duration: Duration(seconds: 5),
        ),
      );
    }
    _svc.watchForLateCredit(orderId);
  }

  void _showSuccess(int credited, int newBalance) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🎉', style: TextStyle(fontSize: 52)),
          const SizedBox(height: 12),
          Text('+$credited 🪙',
              style: const TextStyle(color: Color(0xFFFFD700), fontSize: 32, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('Coins added to your wallet!',
              style: TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 4),
          Text('New balance: $newBalance 🪙',
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700), foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
              child: const Text('Great!', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ),
        ]),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  //  Build
  // ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1A2E),
        elevation: 0,
        title: const Text('My Wallet',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white54, size: 20),
            onPressed: () {
              _svc.fetchBalance().then((b) {
                if (mounted) setState(() => _balance = b);
              });
              if (_tabCtrl.index == 1) _loadTxns(reset: true);
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: const Color(0xFFFFD700),
          indicatorWeight: 2.5,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white38,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          tabs: const [
            Tab(text: '🪙  Top Up'),
            Tab(text: '📋  History'),
          ],
        ),
      ),
      body: Stack(children: [
        Column(children: [
          _BalanceCard(balance: _balance),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildTopUpTab(),
                _buildHistoryTab(),
              ],
            ),
          ),
        ]),

        if (_polling)
          Container(
            color: Colors.black54,
            child: Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 48),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A2E),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 40, height: 40,
                      child: CircularProgressIndicator(color: Color(0xFFFFD700), strokeWidth: 3)),
                  SizedBox(height: 20),
                  Text('Verifying payment…',
                      style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                  SizedBox(height: 8),
                  Text('Checking with the bank.\nThis takes up to 15 seconds.',
                      style: TextStyle(color: Colors.white54, fontSize: 12), textAlign: TextAlign.center),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────────
  //  Top-Up tab
  // ─────────────────────────────────────────────────────────────────

  Widget _buildTopUpTab() => Column(children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(children: [
          Expanded(child: _GatewayTab(
            label: '🏦  Billplz',
            sublabel: 'FPX / Bank',
            selected: _gateway == 'billplz',
            onTap: () => setState(() => _gateway = 'billplz'),
          )),
          Expanded(child: _GatewayTab(
            label: '💳  Stripe',
            sublabel: 'Card (Test)',
            selected: _gateway == 'stripe',
            onTap: () => setState(() => _gateway = 'stripe'),
            isTest: true,
          )),
        ]),
      ),
    ),
    if (_gateway == 'stripe')
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.amber.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.amber.withOpacity(0.3)),
          ),
          child: const Row(children: [
            Icon(Icons.science_outlined, color: Colors.amber, size: 14),
            SizedBox(width: 6),
            Expanded(
              child: Text('Stripe test mode — use card 4242 4242 4242 4242',
                  style: TextStyle(color: Colors.amber, fontSize: 11)),
            ),
          ]),
        ),
      ),

    Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Row(children: [
        const Text('Top Up Coins',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text('via ${_gateway == 'stripe' ? 'Stripe' : 'Billplz'}',
            style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ]),
    ),
    Expanded(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2, crossAxisSpacing: 12,
          mainAxisSpacing: 12, childAspectRatio: 1.5,
        ),
        itemCount: WalletService.packages.length,
        itemBuilder: (_, i) {
          final pkg = WalletService.packages[i];
          return _PackageTile(
            package:   pkg,
            isLoading: _processingId == pkg.id,
            onTap:     _processingId == null && !_polling
                       ? () => _purchase(pkg) : null,
          );
        },
      ),
    ),
  ]);

  // ─────────────────────────────────────────────────────────────────
  //  History tab
  // ─────────────────────────────────────────────────────────────────

  Widget _buildHistoryTab() {
    if (_txnsLoading && _txns.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFFFD700), strokeWidth: 2),
      );
    }

    if (!_txnsLoading && _txns.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('📋', style: TextStyle(fontSize: 48)),
          const SizedBox(height: 12),
          const Text('No transactions yet',
              style: TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          const Text('Your coin activity will appear here.',
              style: TextStyle(color: Colors.white38, fontSize: 12)),
          const SizedBox(height: 20),
          TextButton.icon(
            onPressed: () => _loadTxns(reset: true),
            icon: const Icon(Icons.refresh, size: 16, color: Color(0xFFFFD700)),
            label: const Text('Refresh', style: TextStyle(color: Color(0xFFFFD700))),
          ),
        ]),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadTxns(reset: true),
      color: const Color(0xFFFFD700),
      backgroundColor: const Color(0xFF1A1A2E),
      child: ListView.builder(
        controller: _txnScroll,
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: _txns.length + (_txnsHasMore ? 1 : 0),
        itemBuilder: (_, i) {
          if (i == _txns.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: SizedBox(width: 24, height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white38))),
            );
          }

          final txn      = _txns[i];
          final isFirst  = i == 0;
          final isNewDay = isFirst ||
              !_isSameDay(_txns[i - 1].createdAt, txn.createdAt);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isNewDay)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, isFirst ? 8 : 16, 16, 6),
                  child: Text(
                    _formatDay(txn.createdAt),
                    style: const TextStyle(
                        color: Colors.white38, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              _TxnTile(txn: txn),
            ],
          );
        },
      ),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatDay(DateTime dt) {
    final now   = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d     = DateTime(dt.year, dt.month, dt.day);
    if (d == today) return 'Today';
    if (d == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return '${_month(dt.month)} ${dt.day}, ${dt.year}';
  }

  static String _month(int m) => const [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ][m];
}

// ─────────────────────────────────────────────────────────────────────────────
//  _TxnTile — single transaction row
//
//  Shows the gift's static_resource image (from the server JOIN) as the
//  leading avatar when available, falling back to the emoji icon.
//  The subtitle shows gift_name when present, otherwise falls back to
//  the raw reference string.
// ─────────────────────────────────────────────────────────────────────────────

class _TxnTile extends StatelessWidget {
  final WalletTransaction txn;
  const _TxnTile({required this.txn});

  @override
  Widget build(BuildContext context) {
    final isCredit    = txn.isCredit;
    final amountText  = isCredit ? '+${txn.coins}' : '${txn.coins}';
    final amountColor = isCredit
        ? const Color(0xFF4ADE80)
        : const Color(0xFFFF6B6B);

    final bgColor = isCredit
        ? const Color(0xFF4ADE80).withOpacity(0.12)
        : const Color(0xFFFF6B6B).withOpacity(0.12);

    final dt   = txn.createdAt.toLocal();
    final hhmm =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    // ── Leading: gift image > emoji icon ─────────────────────────────
    final hasImage = txn.giftImage != null && txn.giftImage!.isNotEmpty;
    final leading = Container(
      width: 44, height: 44,
      decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
      child: hasImage
          ? ClipOval(
              child: Image.network(
                txn.giftImage!,
                width: 44, height: 44,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Center(child: Text(txn.icon, style: const TextStyle(fontSize: 20))),
              ),
            )
          : Center(child: Text(txn.icon, style: const TextStyle(fontSize: 20))),
    );

    // ── Subtitle: gift name > reference ──────────────────────────────
    final subtitleText =
        (txn.giftName?.isNotEmpty == true)
            ? txn.giftName!
            : txn.reference.isNotEmpty
                ? txn.reference
                : null;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: leading,
        title: Text(
          txn.label,
          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
        ),
        subtitle: subtitleText != null
            ? Text(
                subtitleText,
                style: const TextStyle(color: Colors.white38, fontSize: 10),
                maxLines: 1, overflow: TextOverflow.ellipsis,
              )
            : null,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '$amountText 🪙',
              style: TextStyle(color: amountColor, fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(hhmm, style: const TextStyle(color: Colors.white24, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

// ─── Gateway tab ─────────────────────────────────────────────────────────────

class _GatewayTab extends StatelessWidget {
  final String label, sublabel;
  final bool selected, isTest;
  final VoidCallback onTap;
  const _GatewayTab({required this.label, required this.sublabel,
      required this.selected, required this.onTap, this.isTest = false});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: selected
            ? (isTest ? Colors.amber.withOpacity(0.15) : Colors.purpleAccent.withOpacity(0.15))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: selected
              ? (isTest ? Colors.amber.withOpacity(0.6) : Colors.purpleAccent.withOpacity(0.6))
              : Colors.transparent,
        ),
      ),
      child: Column(children: [
        Text(label, style: TextStyle(
            color: selected ? Colors.white : Colors.white38,
            fontSize: 12, fontWeight: FontWeight.w600)),
        Text(sublabel, style: TextStyle(
            color: selected
                ? (isTest ? Colors.amber : Colors.purpleAccent)
                : Colors.white24,
            fontSize: 9)),
      ]),
    ),
  );
}

// ─── Balance card ─────────────────────────────────────────────────────────────

class _BalanceCard extends StatelessWidget {
  final int balance;
  const _BalanceCard({required this.balance});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF2D1B69), Color(0xFF11998E)],
        begin: Alignment.topLeft, end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(20),
      boxShadow: [BoxShadow(color: const Color(0xFF2D1B69).withOpacity(0.4),
          blurRadius: 20, offset: const Offset(0, 8))],
    ),
    child: Row(children: [
      Container(width: 52, height: 52,
          decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), shape: BoxShape.circle),
          child: const Center(child: Text('🪙', style: TextStyle(fontSize: 26)))),
      const SizedBox(width: 16),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Coin Balance', style: TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 4),
        Text('$balance', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
      ]),
      const Spacer(),
      const Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('1 coin', style: TextStyle(color: Colors.white60, fontSize: 10)),
        SizedBox(height: 2),
        Text('= RM 0.05', style: TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    ]),
  );
}

// ─── Package tile ─────────────────────────────────────────────────────────────

class _PackageTile extends StatelessWidget {
  final TopUpPackage package;
  final bool isLoading;
  final VoidCallback? onTap;
  const _PackageTile({required this.package, required this.isLoading, this.onTap});

  @override
  Widget build(BuildContext context) {
    final bonus = package.bonusLabel;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A2E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: package.isBestValue ? const Color(0xFFFFD700) : Colors.white12,
            width: package.isBestValue ? 1.5 : 0.5,
          ),
          boxShadow: package.isBestValue
              ? [BoxShadow(color: const Color(0xFFFFD700).withOpacity(0.12), blurRadius: 12)]
              : null,
        ),
        padding: const EdgeInsets.all(14),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('🪙', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 6),
              Text(WalletService.fmt(package.baseCoins),
                  style: const TextStyle(color: Color(0xFFFFD700), fontSize: 18, fontWeight: FontWeight.bold)),
            ]),
            if (bonus != null) ...[
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF11998E).withOpacity(0.25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(bonus, style: const TextStyle(
                    color: Color(0xFF11998E), fontSize: 9, fontWeight: FontWeight.w600)),
              ),
            ],
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: isLoading
                  ? const Center(child: SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))
                  : Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF6C3FBB), Color(0xFFAB47BC)]),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(child: Text(package.priceDisplay,
                          style: const TextStyle(color: Colors.white, fontSize: 13,
                              fontWeight: FontWeight.w600))),
                    ),
            ),
          ]),
          if (package.isBestValue)
            Positioned(top: 0, right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFFFD700),
                      borderRadius: BorderRadius.circular(6)),
                  child: const Text('BEST', style: TextStyle(
                      color: Colors.black, fontSize: 8, fontWeight: FontWeight.bold)),
                )),
        ]),
      ),
    );
  }
}