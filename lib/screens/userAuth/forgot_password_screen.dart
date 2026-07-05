import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({Key? key}) : super(key: key);

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen>
    with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _emailFocusNode = FocusNode();

  bool _isEmailFocused = false;
  bool _isLoading = false;
  bool _emailSent = false;
  String _sentToEmail = '';

  bool _showEmailError = false;
  String _emailErrorText = '';

  List<String> _savedEmails = [];
  List<String> _filteredEmails = [];
  bool _showSuggestions = false;

  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  @override
  void initState() {
    super.initState();
    _loadSavedEmails();

    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 10).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.elasticIn),
    );

    _emailFocusNode.addListener(() {
      setState(() {
        _isEmailFocused = _emailFocusNode.hasFocus;
        if (_emailFocusNode.hasFocus) {
          _showEmailError = false;
          _filterEmails(_emailController.text);
        } else {
          _showSuggestions = false;
        }
      });
    });

    _emailController.addListener(() {
      _filterEmails(_emailController.text);
      if (_showEmailError && _emailController.text.isNotEmpty) {
        setState(() => _showEmailError = false);
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocusNode.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedEmails() async {
    final prefs = await SharedPreferences.getInstance();
    final emails = prefs.getStringList('saved_emails') ?? [];
    setState(() => _savedEmails = emails);
  }

  Future<void> _saveEmail(String email) async {
    if (email.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    _savedEmails.remove(email);
    _savedEmails.insert(0, email);
    if (_savedEmails.length > 10) _savedEmails = _savedEmails.sublist(0, 10);
    await prefs.setStringList('saved_emails', _savedEmails);
  }

  void _filterEmails(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredEmails = _savedEmails;
        _showSuggestions = _isEmailFocused && _savedEmails.isNotEmpty;
      } else {
        _filteredEmails = _savedEmails
            .where((e) => e.toLowerCase().contains(query.toLowerCase()))
            .toList();
        _showSuggestions = _filteredEmails.isNotEmpty && _isEmailFocused;
      }
    });
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
        .hasMatch(email);
  }

  void _showError(String message) {
    setState(() {
      _emailErrorText = message;
      _showEmailError = true;
    });
    _shakeController.forward(from: 0);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showEmailError = false);
    });
  }

  Future<void> _handleSendReset() async {
    final email = _emailController.text.trim();

    if (email.isEmpty) {
      _showError('Please fill out this field');
      _emailFocusNode.requestFocus();
      return;
    }

    if (!_isValidEmail(email)) {
      _showError('Please enter a valid email address');
      _emailFocusNode.requestFocus();
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Try creating a dummy account with this email.
      // If it throws email-already-in-use, the email is registered — safe to send reset.
      // If it succeeds, the email wasn't registered — delete the dummy account and show error.
      try {
        final dummy = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: 'dummy_check_${DateTime.now().millisecondsSinceEpoch}',
        );
        // If we get here, email was NOT registered — clean up and block reset
        await dummy.user?.delete();
        _showError('No account found with this email');
        return;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') {
          // Some other error (invalid email format etc.)
          _showError('No account found with this email');
          return;
        }
        // email-already-in-use means the email IS registered — proceed
      }

      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      await _saveEmail(email);

      if (mounted) {
        setState(() {
          _emailSent = true;
          _sentToEmail = email;
        });
      }
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'too-many-requests':
          _showError('Too many attempts. Try again later');
          break;
        default:
          _showError('Something went wrong. Please try again');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildErrorTooltip(String text) {
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 200),
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (context, value, child) {
        return Transform.scale(
          scale: value,
          alignment: Alignment.bottomLeft,
          child: Opacity(opacity: value, child: child),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.red,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                elevation: 8,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 500),
                  padding: const EdgeInsets.all(40.0),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: _emailSent
                        ? _buildSentContent()
                        : _buildFormContent(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormContent() {
    return Column(
      key: const ValueKey('form'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: const Color(0xFF0A1F6B).withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.lock_reset_outlined,
            size: 36,
            color: Color(0xFF0A1F6B),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Forgot Password?',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Text(
          'Enter the email address associated with your account and we\'ll send you a password reset link.',
          style: TextStyle(color: Colors.grey[600], fontSize: 13, height: 1.5),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),

        // Email field
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Email Address',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: _shakeAnimation,
              builder: (context, child) {
                return Transform.translate(
                  offset: _showEmailError
                      ? Offset(_shakeAnimation.value, 0)
                      : Offset.zero,
                  child: child,
                );
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _showEmailError
                            ? Colors.red
                            : _isEmailFocused
                                ? Colors.grey.shade500
                                : Colors.grey.shade300,
                        width: _isEmailFocused ? 1.5 : 1,
                      ),
                      boxShadow: _isEmailFocused
                          ? [
                              BoxShadow(
                                color: Colors.grey.shade300,
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: TextFormField(
                      controller: _emailController,
                      focusNode: _emailFocusNode,
                      decoration: InputDecoration(
                        hintText: 'your.email@example.com',
                        hintStyle: TextStyle(color: Colors.grey[400]),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                      keyboardType: TextInputType.emailAddress,
                    ),
                  ),
                  if (_showEmailError)
                    Positioned(
                      top: -45,
                      left: 0,
                      right: 0,
                      child: _buildErrorTooltip(_emailErrorText),
                    ),
                ],
              ),
            ),
            if (_showSuggestions && _filteredEmails.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1a1a1a),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _filteredEmails.length > 6 ? 6 : _filteredEmails.length,
                  itemBuilder: (context, index) {
                    return InkWell(
                      onTap: () {
                        _emailController.text = _filteredEmails[index];
                        setState(() => _showSuggestions = false);
                        FocusScope.of(context).unfocus();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Text(
                          _filteredEmails[index],
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),

        const SizedBox(height: 32),

        // Send button
        SizedBox(
          width: double.infinity,
          height: 50,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _isLoading ? null : _handleSendReset,
                borderRadius: BorderRadius.circular(8),
                child: Center(
                  child: _isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : const Text(
                          'Send Reset Link',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 16),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Back to Sign In',
            style: TextStyle(fontSize: 13, color: Colors.grey[500]),
          ),
        ),
      ],
    );
  }

  Widget _buildSentContent() {
    return Column(
      key: const ValueKey('sent'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: const Color(0xFF0A1F6B).withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.mark_email_read_outlined,
            size: 42,
            color: Color(0xFF0A1F6B),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Check Your Email',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'A password reset link has been sent to',
          style: TextStyle(color: Colors.grey[600], fontSize: 14),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          _sentToEmail,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0A1F6B),
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          'Click the link in the email to reset your password. The link will expire in 24 hours.',
          style: TextStyle(color: Colors.grey[500], fontSize: 13, height: 1.5),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 36),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0A1F6B), Color(0xFF051C4D)],
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(8),
                child: const Center(
                  child: Text(
                    'Back to Sign In',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => setState(() {
            _emailSent = false;
            _emailController.clear();
          }),
          child: Text(
            'Try a different email',
            style: TextStyle(fontSize: 13, color: Colors.grey[500]),
          ),
        ),
      ],
    );
  }
}