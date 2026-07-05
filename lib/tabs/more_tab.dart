import 'package:flutter/material.dart';
import '../screens/feedback_screen.dart';
import '../screens/aid_programs_screen.dart';
import '../screens/performance_report_screen.dart';
import '../screens/representative_profile_screen.dart';
import '../screens/user_profile_screen.dart';
import '../screens/userAuth/login_screen.dart';
import '../screens/userAuth/auth_service.dart';
import '../screens/saved_screen.dart';
import '../screens/wallet_screen.dart';
import '../screens/backpack_screen.dart';

class MoreTab extends StatelessWidget {
  final String email;
  final String region;

  const MoreTab({Key? key, required this.email, required this.region}) : super(key: key);

  Future<void> _signOut(BuildContext context) async {
    // Sign out from Firebase — history is kept per user UID so no need to clear
    await AuthService().signOut();
    if (!context.mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'More Options',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        _MenuButton(
          icon: Icons.bookmark_rounded,
          title: 'Saved Bookmarks',
          subtitle: 'Your saved articles and news',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SavedScreen())),
        ),
        _MenuButton(
          icon: Icons.business,
          title: 'Feedback & Complaints',
          subtitle: 'Submit to the right department',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FeedbackScreen(region: region))),
        ),
        _MenuButton(
          icon: Icons.volunteer_activism,
          title: 'Aid & Applications',
          subtitle: 'Government assistance programs',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AidProgramsScreen(region: region))),
        ),
        _MenuButton(
          icon: Icons.bar_chart,
          title: 'Performance Report',
          subtitle: 'View constituency achievements',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PerformanceReportScreen(region: region))),
        ),
        _MenuButton(
          icon: Icons.person,
          title: 'Your Representative',
          subtitle: 'ADUN profile and contact',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RepresentativeProfileScreen(region: region))),
        ),
        _MenuButton(
          icon: Icons.settings,
          title: 'My Profile',
          subtitle: 'Manage your account',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserProfileScreen(email: email, region: region))),
        ),
        _MenuButton(
          icon: Icons.account_balance_wallet_rounded,
          title: 'My Wallet',
          subtitle: 'Top up and manage your coins',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen())),
        ),
        _MenuButton(
          icon: Icons.backpack_rounded,
          title: 'My Backpack',
          subtitle: 'View your collected gifts',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackpackScreen())),
        ),
        _MenuButton(
          icon: Icons.logout,
          title: 'Sign Out',
          subtitle: '',
          isDestructive: true,
          onTap: () => _signOut(context),
        ),
      ],
    );
  }
}

class _MenuButton extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isDestructive;

  const _MenuButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isDestructive = false,
  });

  @override
  State<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<_MenuButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    // Colours based on hover state
    final borderColor = _hovered
        ? (widget.isDestructive ? const Color(0xFFFCA5A5) : const Color(0xFFD4A017))
        : Colors.grey.shade200;

    final bgColor = _hovered
        ? (widget.isDestructive ? const Color(0xFFFFF1F1) : const Color(0xFFF0F7FF))
        : Colors.white;

    final iconBgColor = _hovered
        ? (widget.isDestructive ? const Color(0xFFFFE4E4) : const Color(0xFFFCE7A1))
        : Colors.grey.shade100;

    final iconColor = _hovered
        ? (widget.isDestructive ? const Color(0xFFDC2626) : const Color(0xFF0A1F6B))
        : (widget.isDestructive ? const Color(0xFFDC2626) : Colors.black87);

    final textColor = widget.isDestructive ? const Color(0xFFDC2626) : Colors.black87;

    final chevronColor = _hovered
        ? (widget.isDestructive ? const Color(0xFFDC2626) : const Color(0xFF0A1F6B))
        : Colors.grey.shade400;

    // Press / tap darkening colour
    final pressColor = widget.isDestructive
        ? const Color(0xFFFFCDD2)
        : const Color(0xFFCFD8DC);

    // Glow shadow shown on hover
    final hoverShadow = _hovered
        ? [
            BoxShadow(
              color: widget.isDestructive
                  ? const Color(0xFFDC2626).withValues(alpha: 0.15)
                  : const Color(0xFF0A1F6B).withValues(alpha: 0.15),
              blurRadius: 12,
              spreadRadius: 1,
              offset: const Offset(0, 3),
            ),
          ]
        : <BoxShadow>[];

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit:  (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: 1.5),
          boxShadow: hoverShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              highlightColor: pressColor,
              splashColor: pressColor,
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: iconBgColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(widget.icon, size: 22, color: iconColor),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                          ),
                          if (widget.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              widget.subtitle,
                              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                            ),
                          ],
                        ],
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      child: Icon(Icons.chevron_right, size: 20, color: chevronColor),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}