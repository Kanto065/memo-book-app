// Invoices tab: create invoice + history (search, filter, paging, preview, print/PDF, batch).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'core.dart';
import 'owner.dart' show loadShop, loadProducts;
import 'receipt.dart';

class InvoicesTab extends StatefulWidget {
  const InvoicesTab({super.key});
  @override
  State<InvoicesTab> createState() => _InvoicesTabState();
}

class _InvoicesTabState extends State<InvoicesTab> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 2, vsync: this);
  Map? shop;
  List<Map> products = [];
  String paper = '58mm';

  // create
  final cName = TextEditingController(), cPhone = TextEditingController(), cEmail = TextEditingController(), cAddr = TextEditingController();
  final search = TextEditingController(), discount = TextEditingController(), delivery = TextEditingController(), advance = TextEditingController(), notes = TextEditingController();
  DateTime date = DateTime.now();
  List<Map> cart = [];
  String discountType = 'flat';
  bool deliveryPaid = false, saving = false;

  // history
  static const pageSize = 20;
  List<Map> invoices = [];
  bool loadingHistory = false, loadingMore = false, hasMore = false;
  int page = 1;
  String statusFilter = 'all', query = '';
  Map stats = {};
  final selected = <String>{};
  bool get selecting => selected.isNotEmpty;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    PrinterPrefs.paper().then((p) => paper = p);
    tabs.addListener(() {
      if (tabs.index == 1 && !tabs.indexIsChanging) loadHistory();
      setState(() {});
    });
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 200 && hasMore && !loadingMore && !loadingHistory) loadHistory(more: true);
    });
    () async {
      shop = await loadShop();
      products = await loadProducts(shop?['_id']);
      if (mounted) setState(() {});
    }();
  }

  // ── totals ────────────────────────────────────────────────────────────────
  double get subtotal => cart.fold(0.0, (a, c) => a + (c['price'] as num) * (c['qty'] as int));
  double get dv => double.tryParse(discount.text) ?? 0;
  double get discountAmount => discountType == 'percentage' ? subtotal * dv / 100 : dv;
  double get deliveryNum => double.tryParse(delivery.text) ?? 0;
  double get advanceNum => double.tryParse(advance.text) ?? 0;
  double get grandTotal {
    final g = subtotal - discountAmount + (deliveryPaid ? 0 : deliveryNum) - advanceNum;
    return g < 0 ? 0 : g;
  }

  void addToCart(Map p) => setState(() {
        cart.add({'id': UniqueKey().toString(), 'productId': p['_id'], 'name': p['name'], 'price': p['price'], 'qty': 1, 'variety': ''});
        search.clear();
      });

  Future<void> save({bool print = false}) async {
    if (!online.value) return toast(context, 'Internet required to create invoice', error: true);
    if (shop == null) return toast(context, 'No active shop found. Please complete shop setup.', error: true);
    if (cart.isEmpty) return toast(context, 'Please add at least one item to the invoice', error: true);
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final now = DateTime.now();
    final d = DateTime(date.year, date.month, date.day, now.hour, now.minute, now.second);
    setState(() => saving = true);
    try {
      final r = await Api.post('/invoice/shop/${shop!['_id']}', {
        'customerName': opt(cName), 'customerPhone': opt(cPhone), 'customerEmail': opt(cEmail), 'customerAddress': opt(cAddr),
        'items': [
          for (final c in cart)
            {'name': (c['variety'] as String).trim().isEmpty ? c['name'] : '${c['name']} (${(c['variety'] as String).trim()})', 'quantity': c['qty'], 'unitPrice': c['price']}
        ],
        'discountType': discountType, 'discount': dv, 'deliveryCharge': deliveryNum, 'isDeliveryPaid': deliveryPaid, 'advanceAmount': advanceNum,
        'notes': opt(notes), 'status': print ? 'printed' : 'issued', 'date': d.toUtc().toIso8601String(),
      });
      final created = Map.from(r['invoice']);
      if (!mounted) return;
      toast(context, 'Invoice #${created['invoiceNumber']} created!');
      setState(() {
        for (final c in [cName, cPhone, cEmail, cAddr, discount, delivery, advance, notes]) { c.clear(); }
        cart = [];
        deliveryPaid = false;
        date = DateTime.now();
      });
      tabs.animateTo(1);
      loadHistory();
      if (print) printDialog([created]);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  // ── history ───────────────────────────────────────────────────────────────
  Future<void> loadHistory({bool more = false}) async {
    if (shop == null) return;
    final target = more ? page + 1 : 1;
    setState(() => more ? loadingMore = true : loadingHistory = true);
    try {
      final status = statusFilter == 'all' ? '' : '&status=${Uri.encodeComponent(statusFilter)}';
      final r = await Api.get('/invoice/shop/${shop!['_id']}?page=$target&limit=$pageSize$status');
      final list = ((r['invoices'] as List?) ?? []).cast<Map>();
      final total = r['total'] is num ? (r['total'] as num).toInt() : list.length;
      page = target;
      hasMore = target * pageSize < total && list.isNotEmpty;
      if (more) {
        final ids = invoices.map((i) => i['_id']).toSet();
        invoices = [...invoices, ...list.where((i) => !ids.contains(i['_id']))];
      } else {
        invoices = list;
        try {
          stats = (await Api.get('/invoice/shop/${shop!['_id']}/stats'))['stats'] ?? {};
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() { loadingHistory = false; loadingMore = false; });
  }

  String fmtDate(Map inv) => DateFormat('dd MMM yyyy').format(DateTime.tryParse('${inv['invoiceDate'] ?? inv['createdAt']}')?.toLocal() ?? DateTime.now());

  Future<void> patchStatus(Map inv, String status) async {
    if (!online.value) return toast(context, 'Internet required', error: true);
    try {
      await Api.patch('/invoice/shop/${shop!['_id']}/${inv['_id']}', {'status': status});
      setState(() => inv['status'] = status);
      if (status == 'paid' && mounted) toast(context, 'Invoice #${inv['invoiceNumber']} marked as Paid!');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> deleteInvoice(Map inv) async {
    if (!online.value) return toast(context, 'Internet required', error: true);
    if (!await confirm(context, 'Delete Invoice', 'Are you sure you want to delete invoice #${inv['invoiceNumber']}?', ok: 'Delete', danger: true)) return;
    try {
      await Api.delete('/invoice/shop/${shop!['_id']}/${inv['_id']}');
      setState(() => invoices.removeWhere((i) => i['_id'] == inv['_id']));
      if (mounted) toast(context, 'Invoice deleted');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  // ── printing ──────────────────────────────────────────────────────────────
  List<String> texts(List<Map> invs) => [for (final i in invs) receiptText(receiptData(i, shop, fmtDate(i)), paper)];

  Future<void> printDialog(List<Map> invs) async {
    paper = await PrinterPrefs.paper();
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(invs.length == 1 ? 'Print #${invs.first['invoiceNumber']}' : 'Print ${invs.length} invoices', style: headline(16))),
          ListTile(leading: const Icon(Icons.bluetooth), title: const Text('POS thermal printer (Bluetooth)'), onTap: () => Navigator.pop(context, 'bt')),
          ListTile(leading: const Icon(Icons.print_outlined), title: const Text('System print'), onTap: () => Navigator.pop(context, 'sys')),
          ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Share as PDF'), onTap: () => Navigator.pop(context, 'pdf')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    final t = texts(invs);
    try {
      if (choice == 'bt') {
        toast(context, 'Printing receipt...');
        await printBluetooth(t);
      } else if (choice == 'sys') {
        await systemPrint(t, paper, 'invoice');
      } else {
        await sharePdf(t, paper, invs.length == 1 ? 'invoice-${invs.first['invoiceNumber']}.pdf' : 'invoices.pdf');
      }
      if (choice != 'pdf') {
        for (final i in invs.where((i) => i['status'] != 'printed')) { patchStatus(i, 'printed'); }
      }
      if (mounted) setState(selected.clear);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  void preview(Map inv) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Invoice #${inv['invoiceNumber']}'),
        content: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SingleChildScrollView(child: Text(texts([inv]).first, style: const TextStyle(fontFamily: 'monospace', fontSize: 11))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          FilledButton.icon(
            onPressed: () { Navigator.pop(context); printDialog([inv]); },
            icon: const Icon(Icons.print, size: 18),
            label: const Text('Print'),
          ),
        ],
      ),
    );
  }

  // ── UI ────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) => Column(children: [
        Material(color: Colors.white, child: TabBar(controller: tabs, labelColor: kPrimary, indicatorColor: kPrimary, tabs: const [Tab(text: 'Create Invoice'), Tab(text: 'History')])),
        Expanded(child: TabBarView(controller: tabs, children: [createView(), historyView()])),
      ]);

  Widget createView() {
    final q = search.text.trim().toLowerCase();
    final matches = q.isEmpty ? <Map>[] : products.where((p) => '${p['name']}'.toLowerCase().contains(q)).take(8).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Customer', style: headline(16)), const SizedBox(height: 10),
        Field('Name', cName), Field('Phone', cPhone, keyboard: TextInputType.phone),
        Field('Email', cEmail, keyboard: TextInputType.emailAddress), Field('Address', cAddr),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today, size: 16),
          label: Text('Date: ${DateFormat('dd MMM yyyy').format(date)}'),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
            if (d != null) setState(() => date = d);
          },
        ),
      ])),
      AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Items', style: headline(16)), const SizedBox(height: 10),
        Field('Search products to add', search, onChanged: (_) => setState(() {})),
        for (final p in matches)
          ListTile(dense: true, title: Text(p['name'] ?? ''), trailing: Text(taka(p['price'] ?? 0)), leading: const Icon(Icons.add_circle_outline, color: kPrimary), onTap: () => addToCart(p)),
        if (cart.isEmpty) const Text('No items yet', style: TextStyle(color: kOutline)),
        for (final c in cart)
          Container(
            margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: kSurfaceLow, borderRadius: BorderRadius.circular(10)),
            child: Column(children: [
              Row(children: [
                Expanded(child: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(taka((c['price'] as num) * (c['qty'] as int)), style: const TextStyle(color: kPrimary, fontWeight: FontWeight.w700)),
              ]),
              Row(children: [
                IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() { c['qty'] = (c['qty'] as int) - 1; if (c['qty'] == 0) cart.remove(c); })),
                Text('${c['qty']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => setState(() => c['qty'] = (c['qty'] as int) + 1)),
                Expanded(child: TextField(decoration: const InputDecoration(hintText: 'Size / color', isDense: true), onChanged: (v) => c['variety'] = v)),
              ]),
            ]),
          ),
      ])),
      AppCard(child: Column(children: [
        Row(children: [
          Expanded(child: Field('Discount', discount, keyboard: TextInputType.number, onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'flat', label: Text('৳')), ButtonSegment(value: 'percentage', label: Text('%'))],
            selected: {discountType},
            onSelectionChanged: (s) => setState(() => discountType = s.first),
          ),
        ]),
        Field('Delivery charge', delivery, keyboard: TextInputType.number, onChanged: (_) => setState(() {})),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Delivery already paid'), value: deliveryPaid, onChanged: (v) => setState(() => deliveryPaid = v)),
        Field('Advance paid', advance, keyboard: TextInputType.number, onChanged: (_) => setState(() {})),
        Field('Notes', notes, maxLines: 2),
        const Divider(),
        _row('Subtotal', taka(subtotal)),
        if (discountAmount > 0) _row('Discount', '-${taka(discountAmount)}'),
        if (deliveryNum > 0) _row('Delivery', deliveryPaid ? 'PAID' : '+${taka(deliveryNum)}'),
        if (advanceNum > 0) _row('Advance', '-${taka(advanceNum)}'),
        _row('Grand Total', taka(grandTotal), bold: true),
      ])),
      Busy('Save Invoice', loading: saving, onPressed: save),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: saving ? null : () => save(print: true), icon: const Icon(Icons.print), label: const Text('Save & Print')),
      const SizedBox(height: 24),
    ]);
  }

  Widget _row(String l, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Expanded(child: Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))), Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 18 : 14, color: bold ? kPrimary : null))]),
      );

  Widget historyView() {
    final qs = query.toLowerCase();
    final list = invoices.where((i) => qs.isEmpty || '${i['invoiceNumber']}'.toLowerCase().contains(qs) || '${i['customerName'] ?? ''}'.toLowerCase().contains(qs) || '${i['customerPhone'] ?? ''}'.contains(qs)).toList();
    return Column(children: [
      if (selecting)
        Container(
          color: kSecContainer,
          child: Row(children: [
            IconButton(icon: const Icon(Icons.close), onPressed: () => setState(selected.clear)),
            Expanded(child: Text('${selected.length} selected')),
            TextButton.icon(onPressed: () => printDialog(invoices.where((i) => selected.contains(i['_id'])).toList()), icon: const Icon(Icons.print), label: const Text('Print')),
          ]),
        ),
      Expanded(
        child: RefreshIndicator(
          color: kPrimary,
          onRefresh: () => loadHistory(),
          child: ListView(controller: scroll, physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
            Row(children: [
              for (final s in [('Total', stats['total']), ('Paid', stats['paid']), ('Issued', stats['issued']), ('Revenue', stats['revenue'])])
                Expanded(child: AppCard(padding: const EdgeInsets.all(8), child: Column(children: [Text('${s.$2 ?? 0}', style: headline(16, kPrimary)), Text(s.$1, style: const TextStyle(fontSize: 11, color: kOutline))]))),
            ]),
            TextField(decoration: const InputDecoration(hintText: 'Search invoice #, name, phone', prefixIcon: Icon(Icons.search)), onChanged: (v) => setState(() => query = v)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final s in ['all', 'issued', 'paid', 'printed', 'draft', 'void'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6, top: 8),
                    child: ChoiceChip(label: Text(s), selected: statusFilter == s, onSelected: (_) { statusFilter = s; loadHistory(); }),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            if (loadingHistory) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: kPrimary))),
            if (!loadingHistory && list.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No invoices found', style: TextStyle(color: kOutline)))),
            for (final inv in list) historyCard(inv),
            if (loadingMore) const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: kPrimary))),
          ]),
        ),
      ),
    ]);
  }

  Widget historyCard(Map inv) {
    final st = '${inv['status']}';
    final on = selected.contains(inv['_id']);
    return InkWell(
      onTap: () => selecting ? setState(() => on ? selected.remove(inv['_id']) : selected.add(inv['_id'])) : preview(inv),
      onLongPress: () => setState(() => selected.add(inv['_id'])),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(children: [
          if (selecting) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(on ? Icons.check_circle : Icons.circle_outlined, color: kPrimary)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('#${inv['invoiceNumber']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Pill(st.toUpperCase(), variant: {'paid': 'success', 'issued': 'info', 'printed': 'primary', 'draft': 'neutral', 'void': 'error'}[st] ?? 'neutral'),
            ]),
            Text('${inv['customerName'] ?? 'Walk-in Customer'} · ${fmtDate(inv)}', style: const TextStyle(color: kOutline, fontSize: 12)),
            Text(taka(inv['grandTotal'] ?? 0), style: headline(16, kPrimary)),
          ])),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'print') printDialog([inv]);
              if (v == 'paid') patchStatus(inv, 'paid');
              if (v == 'delete') deleteInvoice(inv);
              if (v == 'view') preview(inv);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'view', child: Text('Preview')),
              const PopupMenuItem(value: 'print', child: Text('Print / PDF')),
              if (st != 'paid') const PopupMenuItem(value: 'paid', child: Text('Mark as Paid')),
              const PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: kError))),
            ],
          ),
        ]),
      ),
    );
  }
}
