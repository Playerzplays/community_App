import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'register_screen.dart';
import '../main_screen.dart';
import 'auth_service.dart';
import 'forgot_password_screen.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../config.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  
  bool _isEmailFocused = false;
  bool _isPasswordFocused = false;
  bool _isHoveringButton = false;
  bool _isLoading = false;
  bool _rememberMe = false;

  final AuthService _authService = AuthService();
  
  bool _showEmailError = false;
  bool _showPasswordError = false;
  String _emailErrorText = '';
  String _passwordErrorText = '';

  String? _emailInlineError;
  
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  List<String> _savedEmails = [];
  List<String> _filteredEmails = [];
  bool _showSuggestions = false;

  @override
  void initState() {
    super.initState();
    _loadSavedEmails();
    _loadRememberMe();
    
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
    
    _passwordFocusNode.addListener(() {
      setState(() {
        _isPasswordFocused = _passwordFocusNode.hasFocus;
        if (_passwordFocusNode.hasFocus) {
          _showPasswordError = false;
        }
      });
    });
    
    _emailController.addListener(() {
      _filterEmails(_emailController.text);
      if (_showEmailError && _emailController.text.isNotEmpty) {
        setState(() { _showEmailError = false; });
      }
    });
    
    _passwordController.addListener(() {
      if (_showPasswordError && _passwordController.text.isNotEmpty) {
        setState(() { _showPasswordError = false; });
      }
    });
  }

  /// Load remember me preference and pre-fill email if enabled
  Future<void> _loadRememberMe() async {
    final prefs = await SharedPreferences.getInstance();
    final rememberMe = prefs.getBool('remember_me') ?? false;
    final savedEmail = prefs.getString('remembered_email') ?? '';
    setState(() {
      _rememberMe = rememberMe;
      if (rememberMe && savedEmail.isNotEmpty) {
        _emailController.text = savedEmail;
        _onEmailChanged(savedEmail);
      }
    });

    // If remember me was on and user is still logged in, skip to main screen
    if (rememberMe) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => MainScreen(email: user.email ?? ''),
          ),
        );
      }
    }
  }

  bool _isValidEmail(String email) {
    final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    return emailRegex.hasMatch(email);
  }

  void _onEmailChanged(String value) {
    setState(() {
      if (value.isEmpty) {
        _emailInlineError = null;
      } else if (!_isValidEmail(value)) {
        _emailInlineError = 'Please enter a valid email address';
      } else {
        _emailInlineError = null;
      }
    });
  }

  Future<void> _loadSavedEmails() async {
    final prefs = await SharedPreferences.getInstance();
    final emails = prefs.getStringList('saved_emails') ?? [];
    setState(() { _savedEmails = emails; });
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

  void _showErrorTooltip(String field, String message) {
    setState(() {
      if (field == 'email') {
        _emailErrorText = message;
        _showEmailError = true;
      } else if (field == 'password') {
        _passwordErrorText = message;
        _showPasswordError = true;
      }
    });
    _shakeController.forward(from: 0);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          if (field == 'email') _showEmailError = false;
          if (field == 'password') _showPasswordError = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_emailController.text.trim().isEmpty) {
      _showErrorTooltip('email', 'Please fill out this field');
      _emailFocusNode.requestFocus();
      return;
    }
    if (!_isValidEmail(_emailController.text.trim())) {
      _showErrorTooltip('email', 'Please enter a valid email address');
      _emailFocusNode.requestFocus();
      return;
    }
    if (_passwordController.text.isEmpty) {
      _showErrorTooltip('password', 'Please fill out this field');
      _passwordFocusNode.requestFocus();
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = await _authService.signInWithEmailAndPassword(
        _emailController.text.trim(),
        _passwordController.text,
      );
      if (user != null && mounted) {
        await _saveEmail(_emailController.text.trim());

        // ── Save Laravel Sanctum token ──────────────────────────
        try {
          final res = await http.post(
            Uri.parse('$smBaseUrl/api/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email':    _emailController.text.trim(),
              'password': _passwordController.text,
            }),
          );
          if (res.statusCode == 200) {
            final body  = jsonDecode(res.body) as Map<String, dynamic>;
            final token = body['token'] as String?;
            if (token != null) {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('auth_token', token);
              await prefs.setString('laravel_user_id', body['user_id']?.toString() ?? '');
            }
          }
        } catch (_) {}
        // ─────────────────────────────────────────────────────────

        // Save remember me preference
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('remember_me', _rememberMe);
        if (_rememberMe) {
          await prefs.setString('remembered_email', _emailController.text.trim());
        } else {
          await prefs.remove('remembered_email');
        }

        if (!kIsWeb) {
          await FirebaseMessaging.instance.subscribeToTopic('all_users');
        }
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => MainScreen(email: _emailController.text.trim()),
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
          _showErrorTooltip('email', 'No account found with this email');
          break;
        case 'wrong-password':
          _showErrorTooltip('password', 'Incorrect password');
          break;
        case 'invalid-credential':
          _showErrorTooltip('email', 'Invalid email or password');
          break;
        case 'user-disabled':
          _showErrorTooltip('email', 'This account has been disabled');
          break;
        case 'too-many-requests':
          _showErrorTooltip('password', 'Too many attempts. Try again later');
          break;
        default:
          _showErrorTooltip('password', 'Login failed. Please try again');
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
            BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 16),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GestureDetector(
        onTap: () {
          setState(() { _showSuggestions = false; });
          FocusScope.of(context).unfocus();
        },
        child: Container(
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
                                decoration: const BoxDecoration(color: Color(0xFF0A1F6B), shape: BoxShape.circle),
                                child: const Center(
                                  child: Text('e-KITA', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 24),
                          const Text('Welcome Back', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text('Sign in to your community account', style: TextStyle(color: Colors.grey[600], fontSize: 15)),
                          const SizedBox(height: 40),

                          // ── Email Field ──────────────────────────────────
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Email Address', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 8),
                              AnimatedBuilder(
                                animation: _shakeAnimation,
                                builder: (context, child) {
                                  return Transform.translate(
                                    offset: _showEmailError ? Offset(_shakeAnimation.value, 0) : Offset.zero,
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
                                          color: _showEmailError ? Colors.red : _isEmailFocused ? Colors.grey.shade500 : Colors.grey.shade300,
                                          width: _isEmailFocused ? 1.5 : 1,
                                        ),
                                        boxShadow: _isEmailFocused
                                            ? [BoxShadow(color: Colors.grey.shade300, blurRadius: 3, offset: const Offset(0, 1))]
                                            : null,
                                      ),
                                      child: TextFormField(
                                        controller: _emailController,
                                        focusNode: _emailFocusNode,
                                        onChanged: _onEmailChanged,
                                        decoration: InputDecoration(
                                          hintText: 'your.email@example.com',
                                          hintStyle: TextStyle(color: Colors.grey[400]),
                                          border: InputBorder.none,
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                          suffixIcon: _emailController.text.isNotEmpty
                                              ? Padding(
                                                  padding: const EdgeInsets.only(right: 8),
                                                  child: Icon(
                                                    _emailInlineError == null ? Icons.check_circle_outline : Icons.error_outline,
                                                    color: _emailInlineError == null ? Colors.green : Colors.red,
                                                    size: 20,
                                                  ),
                                                )
                                              : null,
                                        ),
                                        keyboardType: TextInputType.emailAddress,
                                        onTap: () {
                                          setState(() { _filterEmails(_emailController.text); });
                                        },
                                      ),
                                    ),
                                    if (_showEmailError)
                                      Positioned(
                                        top: -45, left: 0, right: 0,
                                        child: _buildErrorTooltip(_emailErrorText),
                                      ),
                                  ],
                                ),
                              ),
                              if (_emailInlineError != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6, left: 4),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.error_outline, color: Colors.red, size: 13),
                                      const SizedBox(width: 4),
                                      Text(_emailInlineError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                                    ],
                                  ),
                                ),
                              if (_showSuggestions && _filteredEmails.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1a1a1a),
                                    borderRadius: BorderRadius.circular(8),
                                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 10, offset: const Offset(0, 4))],
                                  ),
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    itemCount: _filteredEmails.length > 6 ? 6 : _filteredEmails.length,
                                    itemBuilder: (context, index) {
                                      return InkWell(
                                        onTap: () {
                                          _emailController.text = _filteredEmails[index];
                                          _onEmailChanged(_filteredEmails[index]);
                                          setState(() { _showSuggestions = false; });
                                          _passwordFocusNode.requestFocus();
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          child: Text(_filteredEmails[index], style: const TextStyle(color: Colors.white, fontSize: 14)),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),

                          const SizedBox(height: 24),

                          // ── Password Field ───────────────────────────────
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Password', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 8),
                              AnimatedBuilder(
                                animation: _shakeAnimation,
                                builder: (context, child) {
                                  return Transform.translate(
                                    offset: _showPasswordError ? Offset(_shakeAnimation.value, 0) : Offset.zero,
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
                                          color: _showPasswordError ? Colors.red : _isPasswordFocused ? Colors.grey.shade500 : Colors.grey.shade300,
                                          width: _isPasswordFocused ? 1.5 : 1,
                                        ),
                                        boxShadow: _isPasswordFocused
                                            ? [BoxShadow(color: Colors.grey.shade300, blurRadius: 3, offset: const Offset(0, 1))]
                                            : null,
                                      ),
                                      child: TextFormField(
                                        controller: _passwordController,
                                        focusNode: _passwordFocusNode,
                                        decoration: InputDecoration(
                                          hintText: 'Enter your password',
                                          hintStyle: TextStyle(color: Colors.grey[400]),
                                          border: InputBorder.none,
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                        ),
                                        obscureText: true,
                                      ),
                                    ),
                                    if (_showPasswordError)
                                      Positioned(
                                        top: -45, left: 0, right: 0,
                                        child: _buildErrorTooltip(_passwordErrorText),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // ── Remember Me ──────────────────────────────────
                          Row(
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: Checkbox(
                                  value: _rememberMe,
                                  onChanged: (value) {
                                    setState(() => _rememberMe = value ?? false);
                                  },
                                  activeColor: const Color(0xFF0A1F6B),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: () => setState(() => _rememberMe = !_rememberMe),
                                child: Text(
                                  'Remember me',
                                  style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 24),

                          // ── Sign In Button ───────────────────────────────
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
                                  onTap: _isLoading ? null : _handleLogin,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Center(
                                    child: _isLoading
                                        ? const SizedBox(
                                            width: 22, height: 22,
                                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                          )
                                        : const Text('Sign In', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 20),
                          TextButton(
                            onPressed: () {
                              Navigator.push(context, MaterialPageRoute(builder: (context) => const RegisterScreen()));
                            },
                            child: const Text(
                              "Don't have an account? Register here",
                              style: TextStyle(fontSize: 14, color: Color(0xFF0A1F6B)),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.push(context, MaterialPageRoute(builder: (context) => const ForgotPasswordScreen()));
                            },
                            child: Text('Forgot Password?', style: TextStyle(fontSize: 14, color: Colors.grey[500])),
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
      ),
    );
  }
}