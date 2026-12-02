import 'package:flutter/material.dart';
import 'core.dart';

final _emailRe = RegExp(r'\S+@\S+\.\S+');

Widget _authScaffold(BuildContext c, {required List<Widget> children, bool back = false}) => Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (back) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => Navigator.pop(c), child: const Text('← Back'))),
              ...children,
            ]),
          ),
        ),
      ),
    );

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), pass = TextEditingController();
  String? eErr, pErr;
  bool loading = false;

  Future<void> submit() async {
    setState(() {
      eErr = email.text.trim().isEmpty ? 'Email is required' : (!_emailRe.hasMatch(email.text) ? 'Enter a valid email' : null);
      pErr = pass.text.isEmpty ? 'Password is required' : (pass.text.length < 8 ? 'Password must be at least 8 characters' : null);
    });
    if (eErr != null || pErr != null) return;
    setState(() => loading = true);
    try {
      final d = await Api.request('POST', '/user/login', auth: false, body: {'email': email.text.trim(), 'password': pass.text});
      await Session.save(d['access_token'], d['refresh_token'] ?? '', email: d['user']['email'], name: d['user']['name'], role: d['user']['role']);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, d['user']['role'] == 'admin' ? '/admin' : '/owner', (_) => false);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _authScaffold(context, children: [
        Center(
          child: Container(
            width: 72, height: 72, alignment: Alignment.center,
            decoration: const BoxDecoration(color: kPrimary, shape: BoxShape.circle),
            child: Text('MB', style: headline(20, Colors.white)),
          ),
        ),
        const SizedBox(height: 12),
        Center(child: Text('Memo Book', style: headline(24))),
        const Center(child: Text('Invoice Management', style: TextStyle(color: kOutline))),
        const SizedBox(height: 28),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Welcome back', style: headline()),
            const Text('Sign in to your account', style: TextStyle(color: kOutline)),
            const SizedBox(height: 16),
            Field('Email', email, keyboard: TextInputType.emailAddress, hint: 'you@example.com', error: eErr),
            Field('Password', pass, password: true, error: pErr),
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pushNamed(context, '/forgot'), child: const Text('Forgot password?'))),
            Busy('Sign In', loading: loading, onPressed: submit),
          ]),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text("Don't have an account?"),
          TextButton(onPressed: () => Navigator.pushNamed(context, '/register'), child: const Text('Register')),
        ]),
      ]);
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final name = TextEditingController(), email = TextEditingController(), pass = TextEditingController(), phone = TextEditingController();
  Map<String, String?> err = {};
  bool loading = false;

  Future<void> submit() async {
    final n = name.text.trim(), ph = phone.text.trim();
    setState(() => err = {
          'name': n.isEmpty ? 'Name is required' : (n.length > 30 ? 'Name must be ≤ 30 characters' : null),
          'email': email.text.trim().isEmpty ? 'Email is required' : (!_emailRe.hasMatch(email.text) ? 'Enter a valid email' : null),
          'pass': pass.text.isEmpty ? 'Password is required' : (pass.text.length < 8 ? 'Password must be at least 8 characters' : null),
          'phone': ph.isEmpty ? 'Phone is required' : (!RegExp(r'^01\d{9}$').hasMatch(ph) ? 'Phone must be 11 digits starting with 01' : null),
        });
    if (err.values.any((e) => e != null)) return;
    setState(() => loading = true);
    try {
      final d = await Api.request('POST', '/user/register',
          auth: false, body: {'name': n, 'email': email.text.trim(), 'password': pass.text, 'phone': ph});
      await Session.save(d['access_token'], d['refresh_token'] ?? '', email: d['user']['email'], name: d['user']['name'], role: d['user']['role']);
      if (mounted) Navigator.pushNamedAndRemoveUntil(context, '/shop-setup', (_) => false);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _authScaffold(context, back: true, children: [
        Text('Create Account', style: headline(24)),
        const Text('Start managing your invoices today', style: TextStyle(color: kOutline)),
        const SizedBox(height: 20),
        AppCard(
          child: Column(children: [
            Field('Full Name', name, hint: 'Your name (max 30 chars)', error: err['name']),
            Field('Email', email, keyboard: TextInputType.emailAddress, error: err['email']),
            Field('Password', pass, password: true, hint: 'Min 8 characters', error: err['pass']),
            Field('Phone', phone, keyboard: TextInputType.phone, hint: '01XXXXXXXXX (11 digits)', error: err['phone']),
            Busy('Create Account', loading: loading, onPressed: submit),
          ]),
        ),
      ]);
}

class ForgotPage extends StatefulWidget {
  const ForgotPage({super.key});
  @override
  State<ForgotPage> createState() => _ForgotPageState();
}

class _ForgotPageState extends State<ForgotPage> {
  int step = 0; // 0 email, 1 otp, 2 reset
  final email = TextEditingController(), otp = TextEditingController(), pw = TextEditingController(), pw2 = TextEditingController();
  String? err;
  bool loading = false;

  Future<void> run(Future<void> Function() f) async {
    setState(() => loading = true);
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> next() async {
    setState(() => err = null);
    if (step == 0) {
      if (!_emailRe.hasMatch(email.text.trim())) return setState(() => err = 'Enter a valid email');
      await run(() async {
        await Api.request('POST', '/user/forget-password', auth: false, body: {'email': email.text.trim()});
        if (mounted) toast(context, 'OTP sent to your email');
        setState(() => step = 1);
      });
    } else if (step == 1) {
      if (otp.text.trim().isEmpty) return setState(() => err = 'Enter OTP');
      await run(() async {
        await Api.request('POST', '/user/verify-otp', auth: false, body: {'otp': otp.text.trim()});
        setState(() => step = 2);
      });
    } else {
      if (pw.text.length < 8) return setState(() => err = 'Password must be at least 8 characters');
      if (pw.text != pw2.text) return setState(() => err = 'Passwords do not match');
      await run(() async {
        await Api.request('POST', '/user/reset-password', auth: false, body: {'otp': otp.text.trim(), 'newPassword': pw.text, 'confirmPassword': pw2.text});
        if (!mounted) return;
        toast(context, 'Password reset successfully!');
        Navigator.pop(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _authScaffold(context, back: true, children: [
        Text(['Forgot Password', 'Enter OTP', 'Reset Password'][step], style: headline(24)),
        Text(['Enter your email to receive a reset OTP', 'We sent an OTP to ${email.text}', 'Set your new password'][step], style: const TextStyle(color: kOutline)),
        const SizedBox(height: 20),
        AppCard(
          child: Column(children: [
            if (step == 0) Field('Email', email, keyboard: TextInputType.emailAddress, error: err),
            if (step == 1) Field('OTP Code', otp, keyboard: TextInputType.number, hint: '6-digit code', error: err),
            if (step == 2) ...[
              Field('New Password', pw, password: true),
              Field('Confirm Password', pw2, password: true, error: err),
            ],
            Busy(['Send OTP', 'Verify OTP', 'Reset Password'][step], loading: loading, onPressed: next),
          ]),
        ),
      ]);
}
