// Theme tokens, session, API client (with refresh + offline GET cache) and shared widgets.
import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// ── Design tokens (Deep Sea) ────────────────────────────────────────────────
const kPrimary = Color(0xFF005C72);
const kBg = Color(0xFFF8FAFB);
const kText = Color(0xFF191C1D);
const kOutline = Color(0xFF70787D);
const kOutlineVar = Color(0xFFC0C8CC);
const kError = Color(0xFFBA1A1A);
const kSecContainer = Color(0xFFCDE7F2);
const kSurfaceLow = Color(0xFFF2F4F5);

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: kPrimary, primary: kPrimary, surface: kBg),
    scaffoldBackgroundColor: kBg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: GoogleFonts.inter().fontFamily),
    appBarTheme: AppBarTheme(
      backgroundColor: kPrimary,
      foregroundColor: Colors.white,
      titleTextStyle: GoogleFonts.manrope(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kOutlineVar)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kOutlineVar)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kPrimary,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: kPrimary,
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: kPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

TextStyle headline([double size = 20, Color color = kText]) =>
    GoogleFonts.manrope(fontSize: size, fontWeight: FontWeight.w700, color: color);

// ── Session ─────────────────────────────────────────────────────────────────
class Session {
  static const _s = FlutterSecureStorage();
  static Future<void> save(String access, String refresh, {required String email, required String name, String? role}) async {
    await _s.write(key: 'access', value: access);
    await _s.write(key: 'refresh', value: refresh);
    await _s.write(key: 'role', value: _jwtRole(access) ?? role ?? 'customer');
    await _s.write(key: 'email', value: email);
    await _s.write(key: 'name', value: name);
  }

  static Future<void> clear() => _s.deleteAll();
  static Future<String?> get token => _s.read(key: 'access');
  static Future<String?> get refresh => _s.read(key: 'refresh');
  static Future<String> get role async => await _s.read(key: 'role') ?? 'customer';
  static Future<String> get email async => await _s.read(key: 'email') ?? '';
  static Future<String> get name async => await _s.read(key: 'name') ?? '';

  static String? _jwtRole(String t) {
    try {
      final p = t.split('.')[1];
      return jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(p))))['role'] as String?;
    } catch (_) {
      return null;
    }
  }
}

// ── API ─────────────────────────────────────────────────────────────────────
const apiBase = String.fromEnvironment('API_URL', defaultValue: 'https://api.memobook.shop/api');
final navKey = GlobalKey<NavigatorState>();

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Api {
  static Future<String?>? _refreshing;

  static Future<Map<String, String>> _headers({bool auth = true, bool json = true}) async {
    final h = {'x-client': 'mobile', if (json) 'Content-Type': 'application/json'};
    if (auth) {
      final t = await Session.token;
      if (t != null) h['Authorization'] = 'Bearer $t';
    }
    return h;
  }

  static Future<String?> _doRefresh() async {
    try {
      final rt = await Session.refresh;
      if (rt == null || rt.isEmpty) return null;
      final r = await http.post(Uri.parse('$apiBase/user/refresh-access-token'),
          headers: await _headers(auth: false), body: jsonEncode({'refresh_token': rt}));
      if (r.statusCode >= 400) return null;
      final d = jsonDecode(r.body);
      await Session.save(d['access_token'], d['refresh_token'] ?? rt,
          email: d['user']?['email'] ?? await Session.email, name: d['user']?['name'] ?? await Session.name, role: d['user']?['role']);
      return d['access_token'] as String;
    } catch (_) {
      return null;
    }
  }

  static String _err(dynamic d) {
    if (d is Map) {
      if (d['errors'] is List) return (d['errors'] as List).map((e) => e['message']).join(', ');
      if (d['message'] != null) return d['message'].toString();
    }
    return 'Something went wrong';
  }

  /// Core request. [path] is relative to the API base (e.g. `/shop`).
  static Future<dynamic> request(String method, String path,
      {Object? body, bool auth = true, http.MultipartRequest Function(Uri)? multipart}) async {
    final uri = Uri.parse('$apiBase$path');
    Future<http.Response> send() async {
      if (multipart != null) {
        final req = multipart(uri)..headers.addAll(await _headers(auth: auth, json: false));
        return http.Response.fromStream(await req.send());
      }
      final h = await _headers(auth: auth);
      final b = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'POST': return http.post(uri, headers: h, body: b);
        case 'PUT': return http.put(uri, headers: h, body: b);
        case 'PATCH': return http.patch(uri, headers: h, body: b);
        case 'DELETE': return http.delete(uri, headers: h);
        default: return http.get(uri, headers: h);
      }
    }

    http.Response res;
    try {
      res = await send();
    } catch (_) {
      if (method == 'GET') {
        final c = await Cache.get(path);
        if (c != null) return c;
      }
      throw ApiException('Network error. Please check your internet connection.');
    }
    if (res.statusCode == 401 && auth) {
      final t = await (_refreshing ??= _doRefresh().whenComplete(() => _refreshing = null));
      if (t != null) {
        res = await send();
      } else {
        await Session.clear();
        navKey.currentState?.pushNamedAndRemoveUntil('/login', (_) => false);
        throw ApiException('Session expired. Please sign in again.');
      }
    }
    dynamic data;
    try {
      data = jsonDecode(res.body);
    } catch (_) {
      data = null;
    }
    if (res.statusCode >= 400) {
      if (method == 'GET') {
        final c = await Cache.get(path);
        if (c != null) return c;
      }
      throw ApiException(_err(data));
    }
    if (method == 'GET') Cache.put(path, data);
    return data;
  }

  static Future<dynamic> get(String p) => request('GET', p);
  static Future<dynamic> post(String p, [Object? b]) => request('POST', p, body: b ?? {});
  static Future<dynamic> put(String p, Object b) => request('PUT', p, body: b);
  static Future<dynamic> patch(String p, Object b) => request('PATCH', p, body: b);
  static Future<dynamic> delete(String p) => request('DELETE', p);
}

// ── Offline cache (per user) ────────────────────────────────────────────────
class Cache {
  static Future<String> _k(String path) async => 'cache:${await Session.email}:$path';
  static Future<void> put(String path, dynamic data) async {
    try {
      (await SharedPreferences.getInstance()).setString(await _k(path), jsonEncode(data));
    } catch (_) {}
  }

  static Future<dynamic> get(String path) async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(await _k(path));
      return s == null ? null : jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearUser() async {
    final p = await SharedPreferences.getInstance();
    final prefix = 'cache:${await Session.email}:';
    for (final k in p.getKeys().where((k) => k.startsWith(prefix)).toList()) {
      await p.remove(k);
    }
  }
}

// ── Connectivity ────────────────────────────────────────────────────────────
final online = ValueNotifier<bool>(true);
void watchConnectivity() {
  bool up(List<ConnectivityResult> r) => !r.contains(ConnectivityResult.none) || r.length > 1;
  Connectivity().checkConnectivity().then((r) => online.value = up(r));
  Connectivity().onConnectivityChanged.listen((r) => online.value = up(r));
}

// ── UI helpers ──────────────────────────────────────────────────────────────
void toast(BuildContext c, String msg, {bool error = false}) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? kError : kPrimary, behavior: SnackBarBehavior.floating));
}

Future<bool> confirm(BuildContext c, String title, String msg, {String ok = 'Confirm', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(ok, style: TextStyle(color: danger ? kError : kPrimary))),
      ],
    ),
  );
  return r ?? false;
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: online,
        builder: (_, on, _) => on
            ? const SizedBox.shrink()
            : Container(
                width: double.infinity,
                color: const Color(0xFFB45309),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: const Text('You are offline — showing saved data', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 12)),
              ),
      );
}

const _badgeColors = {
  'primary': [kSecContainer, kPrimary],
  'success': [Color(0xFFDCFCE7), Color(0xFF15803D)],
  'warning': [Color(0xFFFEF9C3), Color(0xFFB45309)],
  'error': [Color(0xFFFFDAD6), Color(0xFF93000A)],
  'info': [Color(0xFFDBEAFE), Color(0xFF1D4ED8)],
  'neutral': [Color(0xFFECEEEF), Color(0xFF3F484C)],
  'demo': [Color(0xFFF3E8FF), Color(0xFF7C3AED)],
};

class Pill extends StatelessWidget {
  final String label;
  final String variant;
  const Pill(this.label, {super.key, this.variant = 'neutral'});
  @override
  Widget build(BuildContext context) {
    final c = _badgeColors[variant] ?? _badgeColors['neutral']!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c[0], borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(color: c[1], fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: kOutlineVar)),
        child: child,
      );
}

class Field extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final String? hint, error;
  final TextInputType? keyboard;
  final bool password;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  const Field(this.label, this.controller,
      {super.key, this.hint, this.error, this.keyboard, this.password = false, this.maxLines = 1, this.onChanged});
  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  bool _hide = true;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: widget.controller,
          keyboardType: widget.keyboard,
          obscureText: widget.password && _hide,
          maxLines: widget.password ? 1 : widget.maxLines,
          onChanged: widget.onChanged,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            errorText: widget.error,
            suffixIcon: widget.password
                ? IconButton(icon: Icon(_hide ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _hide = !_hide))
                : null,
          ),
        ),
      );
}

class Busy extends StatelessWidget {
  final bool loading;
  final VoidCallback? onPressed;
  final String label;
  final bool outlined;
  const Busy(this.label, {super.key, required this.loading, required this.onPressed, this.outlined = false});
  @override
  Widget build(BuildContext context) {
    final child = loading
        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
        : Text(label);
    final cb = loading ? null : onPressed;
    return SizedBox(
      width: double.infinity,
      child: outlined ? OutlinedButton(onPressed: cb, child: Text(label)) : FilledButton(onPressed: cb, child: child),
    );
  }
}

String taka(num v) => '৳${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(2)}';

/// Standard list-screen scaffold with pull-to-refresh.
Widget refreshList({required Future<void> Function() onRefresh, required List<Widget> children}) => RefreshIndicator(
      color: kPrimary,
      onRefresh: onRefresh,
      child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: children),
    );
