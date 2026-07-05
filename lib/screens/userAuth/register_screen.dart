import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'email_verification_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({Key? key}) : super(key: key);

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _usernameFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  bool _isUsernameFocused = false;
  bool _isEmailFocused = false;
  bool _isPasswordFocused = false;
  bool _isConfirmPasswordFocused = false;
  bool _isHoveringButton = false;
  bool _isLoading = false;

  List<String> _savedEmails = [];
  List<String> _filteredEmails = [];
  bool _showSuggestions = false;

  final AuthService _authService = AuthService();

  bool _showUsernameError = false;
  bool _showEmailError = false;
  bool _showPasswordError = false;
  bool _showConfirmPasswordError = false;

  String _usernameErrorText = '';
  String _emailErrorText = '';
  String _passwordErrorText = '';
  String _confirmPasswordErrorText = '';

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

    _usernameFocusNode.addListener(() {
      setState(() {
        _isUsernameFocused = _usernameFocusNode.hasFocus;
        if (_usernameFocusNode.hasFocus) _showUsernameError = false;
      });
    });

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

    _passwordFocusNode.addListener(() {
      setState(() {
        _isPasswordFocused = _passwordFocusNode.hasFocus;
        if (_passwordFocusNode.hasFocus) _showPasswordError = false;
      });
    });

    _confirmPasswordFocusNode.addListener(() {
      setState(() {
        _isConfirmPasswordFocused = _confirmPasswordFocusNode.hasFocus;
        if (_confirmPasswordFocusNode.hasFocus) _showConfirmPasswordError = false;
      });
    });

    _usernameController.addListener(() {
      if (_showUsernameError && _usernameController.text.isNotEmpty) {
        setState(() => _showUsernameError = false);
      }
    });

    _emailController.addListener(() {
      _filterEmails(_emailController.text);
      if (_showEmailError && _emailController.text.isNotEmpty) {
        setState(() => _showEmailError = false);
      }
    });

    _passwordController.addListener(() {
      if (_showPasswordError && _passwordController.text.isNotEmpty) {
        setState(() => _showPasswordError = false);
      }
    });

    _confirmPasswordController.addListener(() {
      if (_showConfirmPasswordError && _confirmPasswordController.text.isNotEmpty) {
        setState(() => _showConfirmPasswordError = false);
      }
    });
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
            .where((email) => email.toLowerCase().contains(query.toLowerCase()))
            .toList();
        _showSuggestions = _filteredEmails.isNotEmpty && _isEmailFocused;
      }
    });
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$').hasMatch(email);
  }

  void _showErrorTooltip(String field, String message, FocusNode focusNode) {
    setState(() {
      switch (field) {
        case 'username':
          _usernameErrorText = message;
          _showUsernameError = true;
          break;
        case 'email':
          _emailErrorText = message;
          _showEmailError = true;
          break;
        case 'password':
          _passwordErrorText = message;
          _showPasswordError = true;
          break;
        case 'confirmPassword':
          _confirmPasswordErrorText = message;
          _showConfirmPasswordError = true;
          break;
      }
    });

    _shakeController.forward(from: 0);
    focusNode.requestFocus();

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          switch (field) {
            case 'username':   _showUsernameError = false; break;
            case 'email':      _showEmailError = false; break;
            case 'password':   _showPasswordError = false; break;
            case 'confirmPassword': _showConfirmPasswordError = false; break;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _usernameFocusNode.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();

    _shakeController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (_usernameController.text.trim().isEmpty) {
      _showErrorTooltip('username', 'Please fill out this field', _usernameFocusNode);
      return;
    }

    if (_emailController.text.trim().isEmpty) {
      _showErrorTooltip('email', 'Please fill out this field', _emailFocusNode);
      return;
    }

    if (!_isValidEmail(_emailController.text.trim())) {
      _showErrorTooltip('email', 'Please enter a valid email address', _emailFocusNode);
      return;
    }

    if (_passwordController.text.isEmpty) {
      _showErrorTooltip('password', 'Please fill out this field', _passwordFocusNode);
      return;
    }

    if (_passwordController.text.length < 6) {
      _showErrorTooltip('password', 'Password must be at least 6 characters', _passwordFocusNode);
      return;
    }

    if (_confirmPasswordController.text.isEmpty) {
      _showErrorTooltip('confirmPassword', 'Please fill out this field', _confirmPasswordFocusNode);
      return;
    }

    if (_confirmPasswordController.text != _passwordController.text) {
      _showErrorTooltip('confirmPassword', 'Passwords do not match', _confirmPasswordFocusNode);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = await _authService.createUserWithEmailAndPassword(
        _emailController.text.trim(),
        _passwordController.text,
      );

      if (user != null && mounted) {
        // Save username to Firebase profile
        await user.updateDisplayName(_usernameController.text.trim());
        // Save email to suggestions
        await _saveEmail(_emailController.text.trim());
        // Send verification email
        await user.sendEmailVerification();
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => EmailVerificationScreen(
              email: _emailController.text.trim(),
            ),
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'email-already-in-use':
          _showErrorTooltip('email', 'An account already exists with this email', _emailFocusNode);
          break;
        case 'invalid-email':
          _showErrorTooltip('email', 'Please enter a valid email address', _emailFocusNode);
          break;
        case 'weak-password':
          _showErrorTooltip('password', 'Password is too weak', _passwordFocusNode);
          break;
        default:
          _showErrorTooltip('email', 'Registration failed. Please try again', _emailFocusNode);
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
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hintText,
    required bool isFocused,
    required bool showError,
    required String errorText,
    bool obscureText = false,
    TextInputType? keyboardType,
  }) {
    return AnimatedBuilder(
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
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: TextStyle(color: Colors.grey[400]),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
              obscureText: obscureText,
              keyboardType: keyboardType,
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
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                elevation: 8,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 500),
                  padding: const EdgeInsets.all(40.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.network(
                          'https://i.imgur.com/RsEnRQw.jpeg',
                          height: 80,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              width: 80,
                              height: 80,
                              decoration: const BoxDecoration(
                                color: Color(0xFF0A1F6B),
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: Text(
                                  'e-KITA',
                                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Create Account',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Register as a constituent',
                          style: TextStyle(color: Colors.grey[600], fontSize: 15),
                        ),
                        const SizedBox(height: 40),

                        // Username
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Username', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            _buildTextField(
                              controller: _usernameController,
                              focusNode: _usernameFocusNode,
                              hintText: 'Choose a username',
                              isFocused: _isUsernameFocused,
                              showError: _showUsernameError,
                              errorText: _usernameErrorText,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Email
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Email Address', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: () => setState(() {
                                _showSuggestions = false;
                              }),
                              child: Column(
                                children: [
                                  _buildTextField(
                                    controller: _emailController,
                                    focusNode: _emailFocusNode,
                                    hintText: 'your.email@example.com',
                                    isFocused: _isEmailFocused,
                                    showError: _showEmailError,
                                    errorText: _emailErrorText,
                                    keyboardType: TextInputType.emailAddress,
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
                                              _passwordFocusNode.requestFocus();
                                            },
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Password
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Password', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            _buildTextField(
                              controller: _passwordController,
                              focusNode: _passwordFocusNode,
                              hintText: 'Create a password',
                              isFocused: _isPasswordFocused,
                              showError: _showPasswordError,
                              errorText: _passwordErrorText,
                              obscureText: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Confirm Password
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Confirm Password', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            _buildTextField(
                              controller: _confirmPasswordController,
                              focusNode: _confirmPasswordFocusNode,
                              hintText: 'Confirm your password',
                              isFocused: _isConfirmPasswordFocused,
                              showError: _showConfirmPasswordError,
                              errorText: _confirmPasswordErrorText,
                              obscureText: true,
                            ),
                          ],
                        ),

                        const SizedBox(height: 32),

                        // Register Button
                        MouseRegion(
                          onEnter: (_) => setState(() => _isHoveringButton = true),
                          onExit: (_) => setState(() => _isHoveringButton = false),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: double.infinity,
                            height: 50,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: _isHoveringButton
                                    ? [const Color(0xFF051C4D), const Color(0xFF0A1F6B)]
                                    : [const Color(0xFF0A1F6B), const Color(0xFF051C4D)],
                              ),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0A1F6B).withValues(alpha: 0.3),
                                  blurRadius: _isHoveringButton ? 12 : 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: _isLoading ? null : _handleRegister,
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
                                          'Register',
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

                        const SizedBox(height: 20),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text(
                            'Already have an account? Sign in',
                            style: TextStyle(fontSize: 14, color: Color(0xFF0A1F6B)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}