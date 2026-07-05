import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({Key? key}) : super(key: key);

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen>
    with SingleTickerProviderStateMixin {
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _oldPasswordFocusNode = FocusNode();
  final _newPasswordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  bool _isOldPasswordFocused = false;
  bool _isNewPasswordFocused = false;
  bool _isConfirmPasswordFocused = false;

  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  bool _showOldPasswordError = false;
  bool _showNewPasswordError = false;
  bool _showConfirmPasswordError = false;

  String _oldPasswordErrorText = '';
  String _newPasswordErrorText = '';
  String _confirmPasswordErrorText = '';

  bool _isLoading = false;
  bool _success = false;

  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  @override
  void initState() {
    super.initState();

    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 10).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.elasticIn),
    );

    _oldPasswordFocusNode.addListener(() {
      setState(() {
        _isOldPasswordFocused = _oldPasswordFocusNode.hasFocus;
        if (_oldPasswordFocusNode.hasFocus) _showOldPasswordError = false;
      });
    });

    _newPasswordFocusNode.addListener(() {
      setState(() {
        _isNewPasswordFocused = _newPasswordFocusNode.hasFocus;
        if (_newPasswordFocusNode.hasFocus) _showNewPasswordError = false;
      });
    });

    _confirmPasswordFocusNode.addListener(() {
      setState(() {
        _isConfirmPasswordFocused = _confirmPasswordFocusNode.hasFocus;
        if (_confirmPasswordFocusNode.hasFocus) _showConfirmPasswordError = false;
      });
    });

    _oldPasswordController.addListener(() {
      if (_showOldPasswordError && _oldPasswordController.text.isNotEmpty) {
        setState(() => _showOldPasswordError = false);
      }
    });

    _newPasswordController.addListener(() {
      if (_showNewPasswordError && _newPasswordController.text.isNotEmpty) {
        setState(() => _showNewPasswordError = false);
      }
    });

    _confirmPasswordController.addListener(() {
      if (_showConfirmPasswordError && _confirmPasswordController.text.isNotEmpty) {
        setState(() => _showConfirmPasswordError = false);
      }
    });
  }

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _oldPasswordFocusNode.dispose();
    _newPasswordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _showError(String field, String message) {
    setState(() {
      switch (field) {
        case 'old':
          _oldPasswordErrorText = message;
          _showOldPasswordError = true;
          break;
        case 'new':
          _newPasswordErrorText = message;
          _showNewPasswordError = true;
          break;
        case 'confirm':
          _confirmPasswordErrorText = message;
          _showConfirmPasswordError = true;
          break;
      }
    });
    _shakeController.forward(from: 0);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _showOldPasswordError = false;
          _showNewPasswordError = false;
          _showConfirmPasswordError = false;
        });
      }
    });
  }

  Future<void> _handleChangePassword() async {
    if (_oldPasswordController.text.isEmpty) {
      _showError('old', 'Please enter your current password');
      _oldPasswordFocusNode.requestFocus();
      return;
    }

    if (_newPasswordController.text.isEmpty) {
      _showError('new', 'Please enter a new password');
      _newPasswordFocusNode.requestFocus();
      return;
    }

    if (_newPasswordController.text.length < 6) {
      _showError('new', 'Password must be at least 6 characters');
      _newPasswordFocusNode.requestFocus();
      return;
    }

    if (_newPasswordController.text == _oldPasswordController.text) {
      _showError('new', 'New password must be different from current');
      _newPasswordFocusNode.requestFocus();
      return;
    }

    if (_confirmPasswordController.text.isEmpty) {
      _showError('confirm', 'Please confirm your new password');
      _confirmPasswordFocusNode.requestFocus();
      return;
    }

    if (_confirmPasswordController.text != _newPasswordController.text) {
      _showError('confirm', 'Passwords do not match');
      _confirmPasswordFocusNode.requestFocus();
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.email == null) return;

      // Re-authenticate with old password first
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: _oldPasswordController.text,
      );
      await user.reauthenticateWithCredential(credential);

      // Old password verified — update to new password
      await user.updatePassword(_newPasswordController.text);

      if (mounted) setState(() => _success = true);
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
          _showError('old', 'Current password is incorrect');
          break;
        case 'too-many-requests':
          _showError('old', 'Too many attempts. Try again later');
          break;
        case 'weak-password':
          _showError('new', 'Password is too weak');
          break;
        case 'requires-recent-login':
          _showError('old', 'Session expired. Please log in again');
          break;
        default:
          _showError('old', 'Something went wrong. Please try again');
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

  Widget _buildPasswordField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required String hint,
    required bool isFocused,
    required bool showError,
    required String errorText,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: _shakeAnimation,
          builder: (context, child) {
            return Transform.translate(
              offset: showError ? Offset(_shakeAnimation.value, 0) : Offset.zero,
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
                    color: showError
                        ? Colors.red
                        : isFocused
                            ? Colors.grey.shade500
                            : Colors.grey.shade300,
                    width: isFocused ? 1.5 : 1,
                  ),
                  boxShadow: isFocused
                      ? [BoxShadow(color: Colors.grey.shade300, blurRadius: 3, offset: const Offset(0, 1))]
                      : null,
                ),
                child: TextFormField(
                  controller: controller,
                  focusNode: focusNode,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(color: Colors.grey[400]),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 20,
                        color: Colors.grey[400],
                      ),
                      onPressed: onToggleObscure,
                    ),
                  ),
                ),
              ),
              if (showError)
                Positioned(
                  top: -45,
                  left: 0,
                  right: 0,
                  child: _buildErrorTooltip(errorText),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Change Password'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
      ),
      backgroundColor: const Color(0xFFFAF8F3),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: _success ? _buildSuccessContent() : _buildFormContent(),
      ),
    );
  }

  Widget _buildFormContent() {
    return GestureDetector(
      key: const ValueKey('form'),
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Current password
                  _buildPasswordField(
                    controller: _oldPasswordController,
                    focusNode: _oldPasswordFocusNode,
                    label: 'Current Password',
                    hint: 'Enter your current password',
                    isFocused: _isOldPasswordFocused,
                    showError: _showOldPasswordError,
                    errorText: _oldPasswordErrorText,
                    obscure: _obscureOld,
                    onToggleObscure: () => setState(() => _obscureOld = !_obscureOld),
                  ),
                  const SizedBox(height: 24),

                  const Divider(),
                  const SizedBox(height: 24),

                  // New password
                  _buildPasswordField(
                    controller: _newPasswordController,
                    focusNode: _newPasswordFocusNode,
                    label: 'New Password',
                    hint: 'Enter your new password',
                    isFocused: _isNewPasswordFocused,
                    showError: _showNewPasswordError,
                    errorText: _newPasswordErrorText,
                    obscure: _obscureNew,
                    onToggleObscure: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                  const SizedBox(height: 16),

                  // Confirm new password
                  _buildPasswordField(
                    controller: _confirmPasswordController,
                    focusNode: _confirmPasswordFocusNode,
                    label: 'Confirm New Password',
                    hint: 'Re-enter your new password',
                    isFocused: _isConfirmPasswordFocused,
                    showError: _showConfirmPasswordError,
                    errorText: _confirmPasswordErrorText,
                    obscure: _obscureConfirm,
                    onToggleObscure: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),

                  const SizedBox(height: 32),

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
                          onTap: _isLoading ? null : _handleChangePassword,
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
                                    'Update Password',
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessContent() {
    return Center(
      key: const ValueKey('success'),
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle_outline, size: 48, color: Colors.green),
            ),
            const SizedBox(height: 24),
            const Text(
              'Password Updated!',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              'Your password has been changed successfully.',
              style: TextStyle(color: Colors.grey[600], fontSize: 14),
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
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(8),
                    child: const Center(
                      child: Text(
                        'Back to Profile',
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
          ],
        ),
      ),
    );
  }
}
