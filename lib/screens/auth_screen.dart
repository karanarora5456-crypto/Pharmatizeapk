import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_service.dart';
import '../theme/t.dart';

// ── Color palette for auth screens (light, alive) ────────────
const _green   = Color(0xFF5B9E6E);
const _greenL  = Color(0xFFEDF7F0);
const _greenD  = Color(0xFF3d7a52);
const _bg1     = Color(0xFFf0faf4);
const _bg2     = Color(0xFFe8f5ee);
const _bg3     = Color(0xFFf5f0fc);
const _surface = Color(0xFFFFFFFF);
const _text1   = Color(0xFF1a2e24);
const _text2   = Color(0xFF64748b);
const _border  = Color(0xFFe2e8f0);
const _fieldBg = Color(0xFFf8fafb);

// ════════════════════════════════════════════════════════════════
// AUTH GATE
// ════════════════════════════════════════════════════════════════
class AuthGate extends StatelessWidget {
  final Widget app;
  const AuthGate({super.key, required this.app});

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: AuthService.authStateChanges,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !AuthService.isLoggedIn) {
        return const _SplashScreen();
      }
      return AuthService.isLoggedIn ? app : const LoginScreen();
    },
  );
}

// ════════════════════════════════════════════════════════════════
// SPLASH
// ════════════════════════════════════════════════════════════════
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg1,
    body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.asset('assets/icon/app_icon.png', width: 72, height: 72),
      ),
      const SizedBox(height: 20),
      RichText(text: TextSpan(children: [
        TextSpan(text: 'StockPharm', style: GoogleFonts.nunito(fontSize: 22, fontWeight: FontWeight.w900, color: _text1)),
        TextSpan(text: '360', style: GoogleFonts.nunito(fontSize: 22, fontWeight: FontWeight.w900, color: _green)),
      ])),
      const SizedBox(height: 40),
      const CircularProgressIndicator(color: _green, strokeWidth: 2),
    ])),
  );
}

// ════════════════════════════════════════════════════════════════
// LOGIN
// ════════════════════════════════════════════════════════════════
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl  = TextEditingController();
  bool _loading    = false;
  bool _obscure    = true;
  bool _useOtp     = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
    _loadEmail();
  }

  Future<void> _loadEmail() async {
    final e = await AuthService.getLastEmail();
    if (e != null && mounted) setState(() => _emailCtrl.text = e);
  }

  Future<void> _login() async {
    if (_emailCtrl.text.trim().isEmpty) { setState(() => _error = 'Enter your email'); return; }
    if (_passCtrl.text.isEmpty) { setState(() => _error = 'Enter your password'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      await AuthService.signInWithPassword(_emailCtrl.text.trim(), _passCtrl.text);
      await AuthService.saveLastEmail(_emailCtrl.text.trim());
    } on AuthException catch (e) {
      setState(() => _error = AuthService.friendlyError(e.message));
    } on Exception catch (e) {
      setState(() => _error = AuthService.friendlyError(e.toString()));
    } finally { if (mounted) setState(() => _loading = false); }
  }


  Future<void> _sendOtp() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) { setState(() => _error = 'Enter a valid email'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      await AuthService.sendOtpViaEmailJs(email);
      await AuthService.saveLastEmail(email);
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => OtpScreen(email: email)));
    } catch (e) {
      setState(() => _error = AuthService.friendlyError(e.toString()));
    } finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) { setState(() => _error = 'Enter your email first'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      await AuthService.resetPassword(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Reset link sent to $email', style: GoogleFonts.nunito()),
        backgroundColor: _green));
    } catch (_) { setState(() => _error = 'Could not send reset email'); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  @override
  void dispose() { _emailCtrl.dispose(); _passCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [_bg1, _bg2, Color(0xFFf5f0fc)])),
      child: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 32),

          // Logo — uses actual app icon
          Center(child: Column(children: [
            ClipRRect(borderRadius: BorderRadius.circular(20),
              child: Image.asset('assets/icon/app_icon.png', width: 80, height: 80)),
            const SizedBox(height: 14),
            RichText(text: TextSpan(children: [
              TextSpan(text: 'StockPharm', style: GoogleFonts.nunito(
                  fontSize: 24, fontWeight: FontWeight.w900, color: _text1)),
              TextSpan(text: '360', style: GoogleFonts.nunito(
                  fontSize: 24, fontWeight: FontWeight.w900, color: _green)),
            ])),
            Text('Pharmacy Management Suite', style: GoogleFonts.nunito(
                fontSize: 12, color: _text2)),
          ])),

          const SizedBox(height: 32),

          // Card
          _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Welcome back', style: GoogleFonts.nunito(
                fontSize: 18, fontWeight: FontWeight.w800, color: _text1)),
            Text('Sign in to your account', style: GoogleFonts.nunito(
                fontSize: 12, color: _text2)),
            const SizedBox(height: 18),

            _Label('Email'),
            _Field(ctrl: _emailCtrl, hint: 'your@email.com', icon: Icons.email_outlined),
            const SizedBox(height: 12),

            // Tab toggle
            _TabToggle(
              active: _useOtp ? 1 : 0,
              labels: const ['Password', 'OTP Login'],
              onTap: (i) => setState(() => _useOtp = i == 1),
            ),
            const SizedBox(height: 14),

            if (!_useOtp) ...[
              _Label('Password'),
              _Field(ctrl: _passCtrl, hint: 'Enter password', icon: Icons.lock_outline_rounded,
                  obscure: _obscure,
                  suffix: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        size: 18, color: _text2),
                    onPressed: () => setState(() => _obscure = !_obscure))),
              Align(alignment: Alignment.centerRight,
                child: TextButton(onPressed: _forgotPassword,
                  child: Text('Forgot password?', style: GoogleFonts.nunito(
                      fontSize: 12, color: _green, fontWeight: FontWeight.w700)))),
            ] else ...[
              Container(padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _green.withOpacity(.2))),
                child: Row(children: [
                  const Icon(Icons.info_outline_rounded, size: 15, color: _green),
                  const SizedBox(width: 8),
                  Expanded(child: Text('A 6-digit code will be emailed via EmailJS',
                      style: GoogleFonts.nunito(fontSize: 12, color: _greenD))),
                ])),
              const SizedBox(height: 14),
            ],

            if (_error != null) _ErrorBox(_error!),
            const SizedBox(height: 16),

            _PrimaryBtn(
              label: _useOtp ? 'Send OTP to Email' : 'Sign In',
              loading: _loading,
              onTap: _useOtp ? _sendOtp : _login,
            ),
          ])),

          const SizedBox(height: 20),
          Center(child: GestureDetector(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
            child: RichText(text: TextSpan(children: [
              TextSpan(text: "Don't have an account? ", style: GoogleFonts.nunito(fontSize: 13, color: _text2)),
              TextSpan(text: 'Create one', style: GoogleFonts.nunito(
                  fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
            ])),
          )),
          const SizedBox(height: 32),
        ]),
      )),
    ),
  );
}

// ════════════════════════════════════════════════════════════════
// OTP SCREEN
// ════════════════════════════════════════════════════════════════
class OtpScreen extends StatefulWidget {
  final String email;
  const OtpScreen({super.key, required this.email});

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final List<TextEditingController> _ctrls = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _nodes = List.generate(6, (_) => FocusNode());
  bool _loading  = false;
  String? _error;
  int _seconds   = 60;

  String get _otp => _ctrls.map((c) => c.text).join();

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration.zero, () => _nodes[0].requestFocus());
    _tick();
  }

  void _tick() => Future.delayed(const Duration(seconds: 1), () {
    if (!mounted || _seconds <= 0) return;
    setState(() => _seconds--);
    _tick();
  });

  Future<void> _verify() async {
    if (_otp.length < 6) { setState(() => _error = 'Enter all 6 digits'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      final result = await AuthService.verifyOtp(widget.email, _otp);
      if (!mounted) return;
      if (result.isSuccess) {
        // FIX B: Navigate to password confirmation to complete login
        Navigator.pushReplacement(context, MaterialPageRoute(
            builder: (_) => OtpPasswordScreen(email: widget.email)));
      } else {
        setState(() { _error = result.message; _loading = false; });
      }
    } catch (e) {
      setState(() { _error = e.toString().replaceAll('Exception: ', ''); _loading = false; });
    }
  }

  Future<void> _resend() async {
    setState(() { _seconds = 60; _error = null; });
    _tick();
    await AuthService.sendOtpViaEmailJs(widget.email);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('New OTP sent!', style: GoogleFonts.nunito()), backgroundColor: _green));
  }

  @override
  void dispose() {
    for (final c in _ctrls) c.dispose();
    for (final n in _nodes) n.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFFf0f8ff), Color(0xFFe8f0ff), _bg1])),
      child: SafeArea(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const BackButton(color: _green),
          const SizedBox(height: 20),

          // Icon
          Container(width: 56, height: 56, decoration: BoxDecoration(
              color: _greenL, borderRadius: BorderRadius.circular(16)),
            child: const Icon(Icons.mark_email_read_outlined, color: _green, size: 28)),
          const SizedBox(height: 16),

          Text('Check your email', style: GoogleFonts.nunito(
              fontSize: 22, fontWeight: FontWeight.w800, color: _text1)),
          const SizedBox(height: 6),
          RichText(text: TextSpan(children: [
            TextSpan(text: 'Code sent to ', style: GoogleFonts.nunito(fontSize: 13, color: _text2)),
            TextSpan(text: widget.email, style: GoogleFonts.nunito(
                fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
          ])),

          const SizedBox(height: 32),

          _Card(child: Column(children: [
            Text('Enter 6-digit code', style: GoogleFonts.nunito(fontSize: 13, color: _text2)),
            const SizedBox(height: 16),

            // OTP boxes
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: List.generate(6, (i) =>
              SizedBox(width: 44, height: 52, child: TextField(
                controller: _ctrls[i], focusNode: _nodes[i],
                keyboardType: TextInputType.number, textAlign: TextAlign.center, maxLength: 1,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: GoogleFonts.nunito(fontSize: 22, fontWeight: FontWeight.w800, color: _text1),
                decoration: InputDecoration(
                  counterText: '',
                  filled: true, fillColor: _fieldBg,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _border, width: 1.5)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _border, width: 1.5)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _green, width: 2)),
                ),
                onChanged: (v) {
                  if (v.isNotEmpty && i < 5) { _nodes[i].unfocus(); _nodes[i+1].requestFocus(); }
                  if (v.isEmpty && i > 0)    { _nodes[i].unfocus(); _nodes[i-1].requestFocus(); }
                  if (_otp.length == 6) _verify();
                },
              )),
            )),
            const SizedBox(height: 20),

            _PrimaryBtn(label: 'Verify Code', loading: _loading, onTap: _verify),
            if (_error != null) ...[const SizedBox(height: 10), _ErrorBox(_error!)],
            const SizedBox(height: 16),
            _seconds > 0
                ? Text('Resend in ${_seconds}s', style: GoogleFonts.nunito(fontSize: 13, color: _text2))
                : GestureDetector(onTap: _resend,
                    child: Text('Resend code', style: GoogleFonts.nunito(
                        fontSize: 13, fontWeight: FontWeight.w700, color: _green))),
          ])),
        ]),
      )),
    ),
  );
}

// ════════════════════════════════════════════════════════════════
// OTP PASSWORD SCREEN — Complete login after OTP verified
// ════════════════════════════════════════════════════════════════
class OtpPasswordScreen extends StatefulWidget {
  final String email;
  const OtpPasswordScreen({super.key, required this.email});
  @override
  State<OtpPasswordScreen> createState() => _OtpPasswordScreenState();
}

class _OtpPasswordScreenState extends State<OtpPasswordScreen> {
  final _passCtrl = TextEditingController();
  bool _loading = false, _obscure = true;
  String? _error;

  Future<void> _complete() async {
    if (_passCtrl.text.isEmpty) { setState(() => _error = 'Enter your password'); return; }
    setState(() { _loading = true; _error = null; });
    final ok = await AuthService.completeOtpLogin(widget.email, _passCtrl.text);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _error = 'Incorrect password. If you forgot it, go back and use "Forgot password?"';
        _loading = false;
      });
    }
    // On success, AuthGate stream fires automatically — no manual navigation needed
  }

  @override
  void dispose() { _passCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [_bg1, _bg2, Color(0xFFf5f0fc)])),
      child: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const BackButton(color: _green),
          const SizedBox(height: 32),
          Center(child: Container(width: 64, height: 64,
            decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(20)),
            child: const Icon(Icons.verified_user_outlined, color: _green, size: 32))),
          const SizedBox(height: 20),
          Center(child: Column(children: [
            Text('Email Verified ✓', style: GoogleFonts.nunito(
                fontSize: 22, fontWeight: FontWeight.w800, color: _text1)),
            const SizedBox(height: 6),
            Text('Enter your password to sign in', style: GoogleFonts.nunito(
                fontSize: 13, color: _text2)),
            const SizedBox(height: 4),
            Text(widget.email, style: GoogleFonts.nunito(
                fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
          ])),
          const SizedBox(height: 32),
          _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Label('Password'),
            _Field(ctrl: _passCtrl, hint: 'Enter your password',
                icon: Icons.lock_outline_rounded, obscure: _obscure,
                suffix: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      size: 18, color: _text2),
                  onPressed: () => setState(() => _obscure = !_obscure))),
            if (_error != null) ...[const SizedBox(height: 10), _ErrorBox(_error!)],
            const SizedBox(height: 16),
            _PrimaryBtn(label: 'Sign In', loading: _loading, onTap: _complete),
          ])),
        ]),
      )),
    ),
  );
}

// ════════════════════════════════════════════════════════════════
// REGISTER
// ════════════════════════════════════════════════════════════════
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  int _step = 0;
  // Step 1
  final _nameCtrl  = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl  = TextEditingController();
  final _confCtrl  = TextEditingController();
  bool _ob1 = true, _ob2 = true;
  int _strength = 0;
  // Step 2 — pharmacy details
  final _pharmacyCtrl = TextEditingController();
  final _licenseCtrl  = TextEditingController();
  final _addressCtrl  = TextEditingController();
  final _gstCtrl      = TextEditingController();
  Uint8List? _licenseBytes;
  String _licenseFileName = '';
  bool _loading = false;
  String? _error, _success;

  void _checkStrength(String v) {
    int s = 0;
    if (v.length >= 8) s++;
    if (v.contains(RegExp(r'[A-Z]'))) s++;
    if (v.contains(RegExp(r'[0-9]'))) s++;
    if (v.contains(RegExp(r'[^A-Za-z0-9]'))) s++;
    setState(() => _strength = s);
  }

  bool _validateStep1() {
    if (_nameCtrl.text.trim().isEmpty)    { setState(() => _error = 'Enter your full name'); return false; }
    if (!_emailCtrl.text.contains('@'))   { setState(() => _error = 'Enter a valid email'); return false; }
    if (_passCtrl.text.length < 8)        { setState(() => _error = 'Password must be at least 8 characters'); return false; }
    if (_passCtrl.text != _confCtrl.text) { setState(() => _error = 'Passwords do not match'); return false; }
    return true;
  }

  void _goToStep2() { setState(() => _error = null); if (_validateStep1()) setState(() => _step = 1); }

  Future<void> _pickLicense(ImageSource src) async {
    try {
      final f = await ImagePicker().pickImage(source: src, imageQuality: 85, maxWidth: 1200);
      if (f == null) return;
      final b = await f.readAsBytes();
      setState(() { _licenseBytes = b; _licenseFileName = f.name; });
    } catch (_) {}
  }

  Future<void> _register() async {
    if (_pharmacyCtrl.text.trim().isEmpty) { setState(() => _error = 'Enter your pharmacy name'); return; }
    if (_licenseCtrl.text.trim().isEmpty)  { setState(() => _error = 'Enter your drug license number'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      final res = await AuthService.signUp(
          _emailCtrl.text.trim(), _passCtrl.text, _nameCtrl.text.trim());
      await AuthService.saveLastEmail(_emailCtrl.text.trim());
      final uid = res.user?.id;
      String? imgUrl;
      if (_licenseBytes != null && uid != null) {
        try {
          final sb   = Supabase.instance.client;
          final path = 'licenses/$uid/${_licenseFileName.isEmpty ? 'license.jpg' : _licenseFileName}';
          await sb.storage.from('drug_licenses').uploadBinary(path, _licenseBytes!, fileOptions: const FileOptions(upsert: true));
          imgUrl = sb.storage.from('drug_licenses').getPublicUrl(path);
        } catch (_) {}
      }
      if (uid != null) {
        try {
          final isExempt = _emailCtrl.text.trim().toLowerCase() == 'karanarora5456@gmail.com';
          await Supabase.instance.client.from('user_profiles').upsert({
            'id': uid, 'email': _emailCtrl.text.trim(),
            'owner_name': _nameCtrl.text.trim(),
            'pharmacy_name': _pharmacyCtrl.text.trim(),
            'drug_license_number': _licenseCtrl.text.trim(),
            'address': _addressCtrl.text.trim(),
            'gst_number': _gstCtrl.text.trim(),
            'drug_license_image': imgUrl,
            'drug_license_status': isExempt ? 'exempt' : 'pending',
            'plan': isExempt ? 'unlimited' : 'free',
            'subscription_status': isExempt ? 'active' : 'inactive',
          });
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _success = 'Account created!\n\n'
            '${_licenseBytes != null ? 'Drug license submitted for review (within 24h).\n\n' : ''}'
            'Check your email to confirm, then sign in.';
        _loading = false;
      });
    } catch (e) {
      setState(() { _error = e.toString().replaceAll('Exception: ', '').replaceAll('AuthException: ', ''); _loading = false; });
    }
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _emailCtrl, _passCtrl, _confCtrl, _pharmacyCtrl, _licenseCtrl, _addressCtrl, _gstCtrl]) c.dispose();
    super.dispose();
  }

  static const _barColors = [Colors.transparent, Color(0xFFef4444), Color(0xFFf97316), Color(0xFFA8C96B), _green];
  static const _barLabels = ['', 'Weak', 'Fair', 'Good', 'Strong'];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Colors.white, Color(0xFFf0f4ff), _bg1])),
      child: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: () => _step == 0 ? Navigator.pop(context) : setState(() { _step = 0; _error = null; }),
            child: Padding(padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                const Icon(Icons.arrow_back_ios_rounded, size: 16, color: _green),
                Text('Back', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
              ]))),
          Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(13),
                child: Image.asset('assets/icon/app_icon.png', width: 48, height: 48)),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Create Account', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: _text1)),
              Text('Step ${_step + 1} of 2  —  ${_step == 0 ? 'Account Details' : 'Pharmacy Info'}',
                  style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
            ]),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Container(height: 4, decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(width: 6),
            Expanded(child: Container(height: 4, decoration: BoxDecoration(
                color: _step >= 1 ? _green : _border, borderRadius: BorderRadius.circular(2)))),
          ]),
          const SizedBox(height: 20),

          // ── STEP 1: Account
          if (_step == 0) _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Label('Full Name / Owner Name'),
            _Field(ctrl: _nameCtrl, hint: 'Dr. Madhu Sudan Arora', icon: Icons.person_outline_rounded),
            const SizedBox(height: 12),
            _Label('Email Address'),
            _Field(ctrl: _emailCtrl, hint: 'your@email.com', icon: Icons.email_outlined, type: TextInputType.emailAddress),
            const SizedBox(height: 12),
            _Label('Password'),
            _Field(ctrl: _passCtrl, hint: '8+ characters', icon: Icons.lock_outline_rounded, obscure: _ob1,
                suffix: IconButton(icon: Icon(_ob1 ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: _text2),
                    onPressed: () => setState(() => _ob1 = !_ob1)), onChanged: _checkStrength),
            ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(
                value: _strength / 4, minHeight: 3, backgroundColor: _border, color: _barColors[_strength])),
            if (_strength > 0) Align(alignment: Alignment.centerRight, child: Text(_barLabels[_strength],
                style: GoogleFonts.nunito(fontSize: 10, color: _barColors[_strength], fontWeight: FontWeight.w700))),
            const SizedBox(height: 12),
            _Label('Confirm Password'),
            _Field(ctrl: _confCtrl, hint: 'Repeat password', icon: Icons.lock_outline_rounded, obscure: _ob2,
                suffix: IconButton(icon: Icon(_ob2 ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: _text2),
                    onPressed: () => setState(() => _ob2 = !_ob2))),
            if (_error != null) ...[const SizedBox(height: 12), _ErrorBox(_error!)],
            const SizedBox(height: 18),
            _PrimaryBtn(label: 'Next: Pharmacy Details', onTap: _goToStep2),
          ])),

          // ── STEP 2: Pharmacy
          if (_step == 1) _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Label('Pharmacy Name *'),
            _Field(ctrl: _pharmacyCtrl, hint: 'New Charu Medicos', icon: Icons.store_outlined),
            const SizedBox(height: 12),
            _Label('Shop Address'),
            _Field(ctrl: _addressCtrl, hint: 'A-854, Jwalapuri, New Delhi', icon: Icons.location_on_outlined),
            const SizedBox(height: 12),
            _Label('Drug License Number *'),
            _Field(ctrl: _licenseCtrl, hint: 'e.g. DL-NGJ-131713', icon: Icons.badge_outlined),
            const SizedBox(height: 12),
            _Label('GST Number (optional)'),
            _Field(ctrl: _gstCtrl, hint: 'e.g. 07AABCU9603R1ZV', icon: Icons.receipt_outlined),
            const SizedBox(height: 16),
            Text('DRUG LICENSE PHOTO', style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w800, color: _text2, letterSpacing: .5)),
            const SizedBox(height: 8),
            if (_licenseBytes != null)
              Stack(children: [
                ClipRRect(borderRadius: BorderRadius.circular(12),
                    child: Image.memory(_licenseBytes!, width: double.infinity, height: 150, fit: BoxFit.cover)),
                Positioned(top: 6, right: 6, child: GestureDetector(
                    onTap: () => setState(() { _licenseBytes = null; }),
                    child: Container(padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: const Icon(Icons.close_rounded, color: Colors.white, size: 14)))),
              ])
            else
              GestureDetector(onTap: () => _pickLicense(ImageSource.gallery),
                child: Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 20),
                  decoration: BoxDecoration(color: _fieldBg, borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border)),
                  child: Column(children: [
                    Container(width: 44, height: 44, decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(11)),
                        child: const Icon(Icons.upload_file_rounded, color: _green, size: 22)),
                    const SizedBox(height: 8),
                    Text('Tap to upload license photo', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: _text1)),
                    Text('Camera or Gallery', style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
                  ]))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickLicense(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined, size: 15),
                  label: Text('Camera', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 12)),
                  style: OutlinedButton.styleFrom(foregroundColor: _green, side: BorderSide(color: _green.withOpacity(.4)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      padding: const EdgeInsets.symmetric(vertical: 10)))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickLicense(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: Text('Gallery', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 12)),
                  style: OutlinedButton.styleFrom(foregroundColor: _green, side: BorderSide(color: _green.withOpacity(.4)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      padding: const EdgeInsets.symmetric(vertical: 10)))),
            ]),
            const SizedBox(height: 10),
            Container(padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF59E0B).withOpacity(.3))),
                child: Row(children: [
                  const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFFF59E0B)), const SizedBox(width: 8),
                  Expanded(child: Text('OCR validates your license number against the photo. Mismatches go to admin review.',
                      style: GoogleFonts.nunito(fontSize: 11, color: const Color(0xFF92400E), height: 1.4))),
                ])),
            const SizedBox(height: 6),
            Text('Photo is optional — you can upload later from Shop Profile.',
                style: GoogleFonts.nunito(fontSize: 11, color: _text2)),
            if (_error   != null) ...[const SizedBox(height: 12), _ErrorBox(_error!)],
            if (_success != null) ...[const SizedBox(height: 12), _SuccessBox(_success!)],
            const SizedBox(height: 18),
            _PrimaryBtn(
              label: _success != null ? 'Go to Sign In' : 'Create Account',
              loading: _loading,
              onTap: _success != null ? () => Navigator.popUntil(context, (r) => r.isFirst) : _register,
            ),
          ])),

          const SizedBox(height: 20),
          if (_success == null) Center(child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: RichText(text: TextSpan(children: [
              TextSpan(text: 'Already have an account? ', style: GoogleFonts.nunito(fontSize: 13, color: _text2)),
              TextSpan(text: 'Sign In', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: _green)),
            ])),
          )),
          const SizedBox(height: 32),
        ]),
      )),
    ),
  );
}

// ════════════════════════════════════════════════════════════════
// SHARED WIDGETS
// ════════════════════════════════════════════════════════════════
class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity, padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.06), blurRadius: 20, offset: const Offset(0, 4)),
          BoxShadow(color: Colors.black.withOpacity(.03), blurRadius: 4, offset: const Offset(0, 1)),
        ]),
    child: child,
  );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: GoogleFonts.nunito(
        fontSize: 11, fontWeight: FontWeight.w800, color: _text2, letterSpacing: .5)),
  );
}

class _Field extends StatelessWidget {
  final TextEditingController ctrl;
  final String hint; final IconData icon;
  final bool obscure; final Widget? suffix;
  final TextInputType type; final ValueChanged<String>? onChanged;
  const _Field({required this.ctrl, required this.hint, required this.icon,
      this.obscure = false, this.suffix, this.type = TextInputType.text, this.onChanged});

  @override
  Widget build(BuildContext context) => TextField(
    controller: ctrl, obscureText: obscure, keyboardType: type,
    onChanged: onChanged,
    style: GoogleFonts.nunito(fontSize: 14, color: _text1),
    decoration: InputDecoration(
      hintText: hint, hintStyle: GoogleFonts.nunito(color: _text2.withOpacity(.5), fontSize: 13),
      filled: true, fillColor: _fieldBg,
      prefixIcon: Icon(icon, size: 18, color: _text2),
      suffixIcon: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: _border, width: 1.5)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: _border, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: _green, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
  );
}

class _TabToggle extends StatelessWidget {
  final int active; final List<String> labels; final ValueChanged<int> onTap;
  const _TabToggle({required this.active, required this.labels, required this.onTap});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: const Color(0xFFf1f4f6), borderRadius: BorderRadius.circular(10)),
    child: Row(children: labels.asMap().entries.map((e) => Expanded(child: GestureDetector(
      onTap: () => onTap(e.key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: active == e.key ? _surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active == e.key ? [BoxShadow(color: Colors.black.withOpacity(.08),
              blurRadius: 4, offset: const Offset(0, 1))] : null,
        ),
        alignment: Alignment.center,
        child: Text(e.value, style: GoogleFonts.nunito(
            fontSize: 12, fontWeight: FontWeight.w700,
            color: active == e.key ? _text1 : _text2)),
      ),
    ))).toList()),
  );
}

class _PrimaryBtn extends StatelessWidget {
  final String label; final bool loading; final VoidCallback? onTap;
  const _PrimaryBtn({required this.label, this.loading = false, this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton(
      onPressed: loading ? null : onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: _green, foregroundColor: Colors.white, elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        shadowColor: _green.withOpacity(.4),
      ).copyWith(elevation: WidgetStateProperty.all(4)),
      child: loading
          ? const SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : Text(label, style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800)),
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  final String msg;
  const _ErrorBox(this.msg);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFfca5a5))),
    child: Row(children: [
      const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFdc2626)),
      const SizedBox(width: 8),
      Expanded(child: Text(msg, style: GoogleFonts.nunito(fontSize: 12, color: const Color(0xFFdc2626)))),
    ]),
  );
}

class _SuccessBox extends StatelessWidget {
  final String msg;
  const _SuccessBox(this.msg);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF86efac))),
    child: Row(children: [
      const Icon(Icons.check_circle_outline_rounded, size: 16, color: Color(0xFF16a34a)),
      const SizedBox(width: 8),
      Expanded(child: Text(msg, style: GoogleFonts.nunito(fontSize: 12, color: const Color(0xFF16a34a)))),
    ]),
  );
}
