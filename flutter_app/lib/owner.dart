// Owner shell (bottom tabs) + Products, Plans, Profile, Shop setup.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'core.dart';
import 'invoices.dart';
import 'receipt.dart';

List _list(dynamic r) => (r is Map ? (r['products'] ?? r['data']) : r) as List? ?? [];

/// Shop + products helpers shared with invoices.dart
Future<Map?> loadShop() async {
  try {
    final r = await Api.get('/shop');
    final shops = r?['ownedShops'] as List? ?? [];
    if (shops.isNotEmpty) return shops.first as Map;
    return r?['shop'] as Map?;
  } catch (_) {
    return null;
  }
}

Future<List<Map>> loadProducts(String? shopId) async {
  final out = <Map>[];
  if (shopId != null) {
    try {
      out.addAll(_list(await Api.get('/product/all?shopId=$shopId')).cast<Map>());
    } catch (_) {}
  }
  try {
    final ids = out.map((p) => p['_id']).toSet();
    out.addAll(_list(await Api.get('/product/all?demoOnly=true')).cast<Map>().where((p) => !ids.contains(p['_id'])));
  } catch (_) {}
  return out;
}

class OwnerShell extends StatefulWidget {
  const OwnerShell({super.key});
  @override
  State<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends State<OwnerShell> {
  int i = 0;
  static const _titles = ['Products', 'Invoices', 'Buy Plan', 'My Profile'];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_titles[i]), actions: i == 0 ? null : null),
        body: Column(children: [
          const OfflineBanner(),
          Expanded(child: IndexedStack(index: i, children: const [ProductsTab(), InvoicesTab(), PlansTab(), ProfileTab()])),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => setState(() => i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Products'),
            NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Invoices'),
            NavigationDestination(icon: Icon(Icons.star_outline), label: 'Buy Plan'),
            NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profile'),
          ],
        ),
      );
}

// ── Products ────────────────────────────────────────────────────────────────
class ProductsTab extends StatefulWidget {
  const ProductsTab({super.key});
  @override
  State<ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends State<ProductsTab> {
  List<Map> products = [];
  bool loading = true;
  String? shopId;
  int max = 10;
  String planName = 'Free';

  @override
  void initState() {
    super.initState();
    load();
  }

  int get own => products.where((p) => p['isDemo'] != true).length;

  Future<void> load() async {
    try {
      final shop = await loadShop();
      shopId = shop?['_id'];
      products = await loadProducts(shopId);
      try {
        final plan = (await Api.get('/subscription/my'))?['subscription']?['planId'];
        max = (plan?['maxProductsPerShop'] ?? 15) as int;
        planName = plan?['name'] ?? 'Free Plan';
      } catch (_) {}
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => loading = false);
  }

  void openForm([Map? p]) {
    if (!online.value) return toast(context, 'Internet required', error: true);
    if (p == null && own >= max) {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Product Limit Reached'),
          content: Text('You have reached the maximum of $max products on your $planName. Please upgrade your plan in Buy Plan tab.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return;
    }
    if (p != null && p['isDemo'] == true) return toast(context, 'Demo products cannot be edited');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kBg,
      builder: (_) => _ProductForm(product: p, shopId: shopId, onSaved: () {
        toast(context, p == null ? 'Product added successfully' : 'Product updated successfully');
        load();
      }),
    );
  }

  Future<void> remove(Map p) async {
    if (!online.value) return toast(context, 'Internet required', error: true);
    if (!await confirm(context, 'Delete Product', 'Are you sure you want to delete "${p['name']}"?', ok: 'Delete', danger: true)) return;
    try {
      await Api.delete('/product/${p['_id']}');
      if (mounted) toast(context, 'Product deleted');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kBg,
        floatingActionButton: FloatingActionButton(backgroundColor: kPrimary, foregroundColor: Colors.white, onPressed: () => openForm(), child: const Icon(Icons.add)),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: kPrimary))
            : refreshList(onRefresh: load, children: [
                AppCard(
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(planName, style: headline(16)),
                      Text('$own of $max products used', style: const TextStyle(color: kOutline, fontSize: 12)),
                    ])),
                    Pill(own >= max ? 'Limit Reached' : '${max - own} Left', variant: own >= max ? 'error' : 'primary'),
                  ]),
                ),
                if (products.isEmpty)
                  const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No products yet\nAdd your first product to generate invoices', textAlign: TextAlign.center, style: TextStyle(color: kOutline)))),
                for (final p in products)
                  AppCard(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 56, height: 56,
                          child: (p['images'] as List?)?.isNotEmpty == true
                              ? Image.network(p['images'][0]['image'], fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, color: kOutline))
                              : Container(color: kSurfaceLow, child: const Icon(Icons.image_outlined, color: kOutline)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(p['name'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                          if (p['isDemo'] == true) ...[const SizedBox(width: 6), const Pill('DEMO', variant: 'demo')],
                        ]),
                        Text(taka(p['price'] ?? 0), style: const TextStyle(color: kPrimary, fontWeight: FontWeight.w700)),
                        Text('Stock: ${p['stock'] ?? 0}', style: const TextStyle(color: kOutline, fontSize: 12)),
                      ])),
                      if (p['isDemo'] != true) ...[
                        IconButton(icon: const Icon(Icons.edit_outlined, color: kPrimary), onPressed: () => openForm(p)),
                        IconButton(icon: const Icon(Icons.delete_outline, color: kError), onPressed: () => remove(p)),
                      ],
                    ]),
                  ),
                const SizedBox(height: 70),
              ]),
      );
}

class _ProductForm extends StatefulWidget {
  final Map? product;
  final String? shopId;
  final VoidCallback onSaved;
  const _ProductForm({this.product, this.shopId, required this.onSaved});
  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  late final name = TextEditingController(text: widget.product?['name']);
  late final price = TextEditingController(text: widget.product?['price']?.toString());
  late final buying = TextEditingController(text: widget.product?['buyingPrice']?.toString());
  late final stock = TextEditingController(text: widget.product?['stock']?.toString());
  late final desc = TextEditingController(text: widget.product?['description']);
  XFile? image;
  Map<String, String?> err = {};
  bool saving = false;

  Future<void> pick() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 70);
    if (f != null) setState(() => image = f);
  }

  Future<void> save() async {
    setState(() => err = {
          'name': name.text.trim().isEmpty ? 'Product name is required' : null,
          'price': double.tryParse(price.text.trim()) == null ? 'Enter a valid price' : null,
          'stock': stock.text.trim().isNotEmpty && double.tryParse(stock.text.trim()) == null ? 'Stock must be a number' : null,
        });
    if (err.values.any((e) => e != null)) return;
    if (widget.product == null && widget.shopId == null) return toast(context, 'Please set up a shop first', error: true);
    setState(() => saving = true);
    try {
      final body = <String, dynamic>{
        'name': name.text.trim(),
        'price': double.parse(price.text.trim()),
        if (buying.text.trim().isNotEmpty) 'buyingPrice': double.tryParse(buying.text.trim()),
        'stock': double.tryParse(stock.text.trim()) ?? 0,
        if (desc.text.trim().isNotEmpty) 'description': desc.text.trim(),
      };
      if (widget.product != null) {
        await Api.put('/product/${widget.product!['_id']}', body);
      } else if (image != null) {
        await Api.request('POST', '/product/create', multipart: (uri) {
          final r = http.MultipartRequest('POST', uri);
          body.forEach((k, v) => r.fields[k] = v.toString());
          r.fields['shopId'] = widget.shopId!;
          r.files.add(http.MultipartFile.fromBytes('image', File(image!.path).readAsBytesSync(), filename: image!.name));
          return r;
        });
      } else {
        await Api.post('/product/create', {...body, 'shopId': widget.shopId});
      }
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSaved();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.product == null ? 'Add New Product' : 'Edit Product', style: headline()),
            const SizedBox(height: 12),
            if (widget.product == null)
              InkWell(
                onTap: pick,
                child: Container(
                  height: 110, margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kOutlineVar)),
                  child: image == null
                      ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.camera_alt_outlined, color: kPrimary, size: 28), Text('Upload Image (auto compressed)')])
                      : ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(image!.path), fit: BoxFit.cover, width: double.infinity)),
                ),
              ),
            Field('Product Name *', name, error: err['name']),
            Row(children: [
              Expanded(child: Field('Price *', price, keyboard: TextInputType.number, error: err['price'])),
              const SizedBox(width: 10),
              Expanded(child: Field('Buying Price', buying, keyboard: TextInputType.number)),
            ]),
            Field('Stock', stock, keyboard: TextInputType.number, error: err['stock']),
            Field('Description', desc, maxLines: 3),
            Busy(widget.product == null ? 'Add Product' : 'Save Changes', loading: saving, onPressed: save),
          ]),
        ),
      );
}

// ── Plans ───────────────────────────────────────────────────────────────────
class PlansTab extends StatefulWidget {
  const PlansTab({super.key});
  @override
  State<PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends State<PlansTab> {
  List plans = [];
  Map? sub;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/subscription/plans');
      plans = (r is Map ? r['plans'] : r) as List? ?? [];
      sub = (await Api.get('/subscription/my'))?['subscription'] as Map?;
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => loading = false);
  }

  void purchase(Map plan) {
    if (!online.value) return toast(context, 'Internet required to purchase a plan', error: true);
    String method = 'bKash';
    final ref = TextEditingController();
    String? err;
    bool busy = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kBg,
      builder: (_) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Purchase ${plan['name']}', style: headline()),
            const SizedBox(height: 6),
            Text('Send ${taka(plan['price'] ?? 0)} via your payment method, then enter the transaction ID.', style: const TextStyle(color: kOutline)),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [for (final m in ['bKash', 'Nagad', 'Rocket']) ButtonSegment(value: m, label: Text(m))],
              selected: {method},
              onSelectionChanged: (s) => set(() => method = s.first),
            ),
            const SizedBox(height: 14),
            Field('Transaction ID / Reference', ref, error: err),
            Busy('Submit Payment', loading: busy, onPressed: () async {
              if (ref.text.trim().isEmpty) return set(() => err = 'Transaction ID / Reference is required');
              set(() { err = null; busy = true; });
              try {
                await Api.post('/subscription/purchase', {'planId': plan['_id'], 'paymentMethod': method, 'paymentReference': ref.text.trim()});
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                toast(context, 'Subscription request submitted for approval!');
                load();
              } catch (e) {
                if (ctx.mounted) toast(ctx, e.toString(), error: true);
                set(() => busy = false);
              }
            }),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator(color: kPrimary))
      : refreshList(onRefresh: load, children: [
          if (sub != null)
            AppCard(
              child: Row(children: [
                const Icon(Icons.verified_user, color: Color(0xFF16A34A)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Current Subscription', style: TextStyle(color: kOutline, fontSize: 12)),
                  Text(sub!['planId']?['name'] ?? 'Active Plan', style: headline(16)),
                ])),
                Pill((sub!['status'] ?? '').toString().toUpperCase(), variant: sub!['status'] == 'active' ? 'success' : 'warning'),
              ]),
            ),
          Text('Available Upgrade Plans', style: headline(16)),
          const SizedBox(height: 10),
          for (final p in plans)
            Builder(builder: (_) {
              final current = sub?['planId']?['_id'] == p['_id'];
              final pdf = p['features']?['exportPdf'] == true;
              return AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text(p['name'] ?? '', style: headline(18))), if (current) const Pill('Current Plan', variant: 'success')]),
                  if ((p['description'] ?? '').toString().isNotEmpty) Text(p['description'], style: const TextStyle(color: kOutline)),
                  const SizedBox(height: 8),
                  Text('${taka(p['price'] ?? 0)} / month', style: headline(24, kPrimary)),
                  const SizedBox(height: 8),
                  _feat('Up to ${p['maxProductsPerShop']} Products', true),
                  _feat('Up to ${p['maxInvoicesPerMonth']} Invoices / month', true),
                  _feat('PDF & Thermal Print Receipt', pdf),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: current
                        ? OutlinedButton(onPressed: null, child: const Text('Current Active'))
                        : FilledButton(onPressed: () => purchase(p), child: Text('Upgrade to ${p['name']}')),
                  ),
                ]),
              );
            }),
        ]);

  Widget _feat(String t, bool on) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Icon(on ? Icons.check_circle : Icons.cancel_outlined, size: 18, color: on ? kPrimary : kOutline), const SizedBox(width: 8), Text(t, style: TextStyle(color: on ? kText : kOutline))]),
      );
}

// ── Profile ─────────────────────────────────────────────────────────────────
class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});
  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  String name = '', email = '';
  Map? shop;
  Printer? printer;
  String paper = '58mm';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    name = await Session.name;
    email = await Session.email;
    printer = await PrinterPrefs.printer();
    paper = await PrinterPrefs.paper();
    if (mounted) setState(() {});
    shop = await loadShop();
    if (mounted) setState(() {});
  }

  Future<void> pickPrinter() async {
    try {
      final list = await listPairedPrinters();
      if (!mounted) return;
      if (list.isEmpty) return toast(context, 'No paired Bluetooth printers. Pair it in Android Bluetooth settings first.', error: true);
      final p = await showModalBottomSheet<Printer>(
        context: context,
        builder: (_) => ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Select POS Printer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          for (final d in list) ListTile(leading: const Icon(Icons.print_outlined), title: Text(d.name), subtitle: Text(d.address), onTap: () => Navigator.pop(context, d)),
        ]),
      );
      if (p != null) {
        await PrinterPrefs.setPrinter(p);
        setState(() => printer = p);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> logout() async {
    if (!await confirm(context, 'Sign Out', 'Are you sure you want to sign out?', ok: 'Sign Out', danger: true)) return;
    try {
      await Api.post('/user/logout');
    } catch (_) {}
    await Cache.clearUser();
    await Session.clear();
    if (mounted) Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final a = shop?['address'] as Map?;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(
        child: Column(children: [
          CircleAvatar(radius: 32, backgroundColor: kPrimary, child: Text(name.isEmpty ? 'U' : name[0].toUpperCase(), style: headline(24, Colors.white))),
          const SizedBox(height: 8),
          Text(name.isEmpty ? 'User Name' : name, style: headline(18)),
          Text(email, style: const TextStyle(color: kOutline)),
        ]),
      ),
      Text('Connected POS Machine', style: headline(16)),
      const SizedBox(height: 8),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (printer == null) ...[
            const Text('No POS Printer Connected', style: TextStyle(fontWeight: FontWeight.w600)),
            const Text('Pair your Bluetooth thermal printer in Android settings, then connect it here.', style: TextStyle(color: kOutline, fontSize: 12)),
            const SizedBox(height: 10),
            FilledButton(onPressed: pickPrinter, child: const Text('Connect')),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.print, color: kPrimary),
              title: Text(printer!.name),
              subtitle: Text(printer!.address),
              trailing: IconButton(
                icon: const Icon(Icons.link_off, color: kError),
                onPressed: () async {
                  await PrinterPrefs.clear();
                  setState(() => printer = null);
                },
              ),
            ),
            TextButton(onPressed: pickPrinter, child: const Text('Change printer')),
          ],
          const Divider(),
          const Text('Paper Roll Size', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: '58mm', label: Text('58mm')), ButtonSegment(value: '80mm', label: Text('80mm'))],
            selected: {paper},
            onSelectionChanged: (s) async {
              await PrinterPrefs.setPaper(s.first);
              setState(() => paper = s.first);
            },
          ),
        ]),
      ),
      Text('Shop Information', style: headline(16)),
      const SizedBox(height: 8),
      AppCard(
        child: Column(children: [
          _info('Shop Name', shop?['name'] ?? 'Not set'),
          _info('Phone Number', shop?['contactNumber'] ?? 'Not set'),
          _info('Location', a == null ? 'Not set' : [a['address_line1'], a['city']].where((e) => e != null && '$e'.isNotEmpty).join(', ')),
        ]),
      ),
      OutlinedButton.icon(onPressed: logout, icon: const Icon(Icons.logout), label: const Text('Sign Out')),
    ]);
  }

  Widget _info(String l, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [Expanded(child: Text(l, style: const TextStyle(color: kOutline))), Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)))]),
      );
}

// ── Shop setup wizard ───────────────────────────────────────────────────────
class ShopSetupPage extends StatefulWidget {
  const ShopSetupPage({super.key});
  @override
  State<ShopSetupPage> createState() => _ShopSetupPageState();
}

class _ShopSetupPageState extends State<ShopSetupPage> {
  int step = 0;
  bool loading = false;
  final c = {for (final k in ['name', 'phone', 'a1', 'a2', 'city', 'state', 'zip', 'fb', 'ig']) k: TextEditingController()};
  final country = TextEditingController(text: 'Bangladesh');
  Map<String, String?> err = {};

  @override
  void initState() {
    super.initState();
    loadShop().then((s) {
      if (s != null && mounted) Navigator.pushReplacementNamed(context, '/owner');
    });
  }

  bool validate() {
    final e = <String, String?>{};
    if (step == 0) {
      if (c['name']!.text.trim().isEmpty) e['name'] = 'Shop name is required';
      final p = c['phone']!.text.trim();
      if (p.isEmpty) {
        e['phone'] = 'Contact number is required';
      } else if (!RegExp(r'^01\d{9}$').hasMatch(p)) {
        e['phone'] = 'Enter 11 digits (e.g. 01XXXXXXXXX)';
      }
    } else if (step == 1) {
      if (c['a1']!.text.trim().isEmpty) e['a1'] = 'Address line 1 is required';
      if (c['city']!.text.trim().isEmpty) e['city'] = 'City is required';
    }
    setState(() => err = e);
    return e.isEmpty;
  }

  Future<void> next() async {
    if (!validate()) return;
    if (step < 2) return setState(() => step++);
    if (!online.value) return toast(context, 'Internet required to save shop profile', error: true);
    String t(String k) => c[k]!.text.trim();
    setState(() => loading = true);
    try {
      await Api.post('/shop', {
        'name': t('name'),
        'contactNumber': t('phone'),
        'address': {'address_line1': t('a1'), 'address_line2': t('a2'), 'city': t('city'), 'state': t('state'), 'postal_code': t('zip'), 'country': country.text.trim()},
        'socialLinks': {'facebook': t('fb'), 'instagram': t('ig')},
      });
      if (!mounted) return;
      toast(context, 'Shop setup completed successfully!');
      Navigator.pushReplacementNamed(context, '/owner');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text('Setup Your Shop', style: headline(24)),
            const Text('Complete these quick 3 steps to start invoicing', style: TextStyle(color: kOutline)),
            const SizedBox(height: 16),
            Row(children: [
              for (var i = 0; i < 3; i++)
                Expanded(child: Column(children: [
                  CircleAvatar(radius: 16, backgroundColor: i <= step ? kPrimary : kOutlineVar, child: Icon(i < step ? Icons.check : [Icons.business, Icons.location_on_outlined, Icons.share][i], size: 16, color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(['Identity', 'Address', 'Social'][i], style: TextStyle(fontSize: 12, color: i <= step ? kPrimary : kOutline)),
                ])),
            ]),
            const SizedBox(height: 16),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (step == 0) ...[
                  Text('Shop Identity', style: headline(16)), const SizedBox(height: 12),
                  Field('Shop / Business Name', c['name']!, error: err['name'], hint: 'e.g. Dream Fashion Store'),
                  Field('Shop Contact Phone', c['phone']!, keyboard: TextInputType.phone, error: err['phone'], hint: '01XXXXXXXXX'),
                ],
                if (step == 1) ...[
                  Text('Shop Address', style: headline(16)), const SizedBox(height: 12),
                  Field('Address Line 1', c['a1']!, error: err['a1']),
                  Field('Address Line 2 (Optional)', c['a2']!),
                  Row(children: [Expanded(child: Field('City', c['city']!, error: err['city'])), const SizedBox(width: 10), Expanded(child: Field('State / Region', c['state']!))]),
                  Row(children: [Expanded(child: Field('Postal Code', c['zip']!, keyboard: TextInputType.number)), const SizedBox(width: 10), Expanded(child: Field('Country', country))]),
                ],
                if (step == 2) ...[
                  Text('Social Media (Optional)', style: headline(16)), const SizedBox(height: 12),
                  Field('Facebook Page / Link', c['fb']!, keyboard: TextInputType.url),
                  Field('Instagram Profile / Handle', c['ig']!, keyboard: TextInputType.url),
                ],
              ]),
            ),
            Row(children: [
              if (step > 0) Expanded(child: OutlinedButton(onPressed: () => setState(() => step--), child: const Text('Back'))),
              if (step > 0) const SizedBox(width: 10),
              Expanded(flex: 2, child: Busy(step == 2 ? 'Finish & Start' : 'Next Step', loading: loading, onPressed: next)),
            ]),
          ]),
        ),
      );
}
