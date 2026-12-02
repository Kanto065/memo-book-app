import 'package:flutter/material.dart';
import 'admin.dart';
import 'auth.dart';
import 'core.dart';
import 'owner.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  watchConnectivity();
  runApp(const MemoBookApp());
}

class MemoBookApp extends StatelessWidget {
  const MemoBookApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Memo Book',
        debugShowCheckedModeBanner: false,
        navigatorKey: navKey,
        theme: buildTheme(),
        routes: {
          '/': (_) => const Splash(),
          '/login': (_) => const LoginPage(),
          '/register': (_) => const RegisterPage(),
          '/forgot': (_) => const ForgotPage(),
          '/shop-setup': (_) => const ShopSetupPage(),
          '/owner': (_) => const OwnerShell(),
          '/admin': (_) => const AdminShell(),
        },
      );
}

class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  @override
  void initState() {
    super.initState();
    () async {
      final t = await Session.token;
      final role = await Session.role;
      if (!mounted) return;
      Navigator.pushReplacementNamed(context, t == null ? '/login' : (role == 'admin' ? '/admin' : '/owner'));
    }();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator(color: kPrimary)));
}
