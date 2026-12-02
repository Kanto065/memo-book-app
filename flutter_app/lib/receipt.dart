// Receipt text (ported from receiptPrinter.ts), Bluetooth ESC/POS printing and PDF share/print.
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Printer {
  final String name, address;
  Printer(this.name, this.address);
}

class PrinterPrefs {
  static Future<Printer?> printer() async {
    final p = await SharedPreferences.getInstance();
    final a = p.getString('printer_addr');
    return a == null ? null : Printer(p.getString('printer_name') ?? 'Bluetooth POS Printer', a);
  }

  static Future<void> setPrinter(Printer d) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('printer_addr', d.address);
    await p.setString('printer_name', d.name);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('printer_addr');
    await p.remove('printer_name');
  }

  static Future<String> paper() async => (await SharedPreferences.getInstance()).getString('paper') ?? '58mm';
  static Future<void> setPaper(String s) async => (await SharedPreferences.getInstance()).setString('paper', s);
}

/// Build receipt data from an invoice map + shop map.
Map<String, dynamic> receiptData(Map inv, Map? shop, String date) => {
      'shopName': shop?['name'] ?? 'Memo Book',
      'shopAddress': shop?['address']?['address_line1'] ?? '',
      'shopPhone': shop?['contactNumber'] ?? '',
      'fb': shop?['socialLinks']?['facebook'] ?? '',
      'ig': shop?['socialLinks']?['instagram'] ?? '',
      'footer': shop?['receiptConfig']?['footerText'] ?? 'Thank you for your purchase!',
      'invoiceNumber': inv['invoiceNumber'] ?? '',
      'date': date,
      'customerName': (inv['customerName'] ?? '').toString().isEmpty ? 'Walk-in Customer' : inv['customerName'],
      'customerPhone': inv['customerPhone'],
      'customerAddress': inv['customerAddress'],
      'items': inv['items'] ?? [],
      'subtotal': (inv['subtotal'] ?? 0).toDouble(),
      'discount': (inv['discountAmount'] ?? inv['discount'] ?? 0).toDouble(),
      'advance': (inv['advanceAmount'] ?? 0).toDouble(),
      'delivery': (inv['deliveryCharge'] ?? 0).toDouble(),
      'deliveryPaid': inv['isDeliveryPaid'] == true,
      'grandTotal': (inv['grandTotal'] ?? 0).toDouble(),
      'notes': inv['notes'],
    };

String receiptText(Map<String, dynamic> d, String paper) {
  final w = paper == '58mm' ? 32 : 48;
  final div = '-' * w, ddiv = '=' * w;
  String center(String s) => s.length >= w ? s.substring(0, w) : ' ' * ((w - s.length) ~/ 2) + s;
  String two(String l, String r) {
    final sp = w - l.length - r.length;
    return sp <= 0 ? '$l\n${' ' * (w - r.length).clamp(0, w)}$r' : l + ' ' * sp + r;
  }

  String s(String k) => (d[k] ?? '').toString();
  final out = <String>[
    ddiv,
    center(s('shopName').toUpperCase()),
    if (s('shopAddress').isNotEmpty) center(s('shopAddress')),
    if (s('shopPhone').isNotEmpty) center('Phone: ${s('shopPhone')}'),
    div,
    center('POS INVOICE'),
    div,
    two('Invoice: ${s('invoiceNumber')}', 'Date: ${s('date')}'),
    if (s('customerName').isNotEmpty) 'Customer: ${s('customerName')}',
    if (s('customerPhone').isNotEmpty) 'Phone: ${s('customerPhone')}',
    if (s('customerAddress').isNotEmpty) 'Address: ${s('customerAddress')}',
    div,
  ];
  final n58 = paper == '58mm';
  final nameW = n58 ? 15 : 25;
  out.add(n58 ? 'Item            Qty  Rate  Total' : 'Item                        Qty    Rate    Total');
  out.add(div);
  for (final it in d['items'] as List) {
    final name = it['name'].toString();
    final q = (it['quantity'] as num), u = (it['unitPrice'] as num);
    final nm = name.length > nameW ? name.substring(0, nameW) : name.padRight(nameW);
    final qty = q.toString().padLeft(n58 ? 3 : 4);
    final rate = u.toStringAsFixed(n58 ? 0 : 2).padLeft(n58 ? 5 : 8);
    final tot = (q * u).toStringAsFixed(n58 ? 0 : 2).padLeft(n58 ? 6 : 8);
    out.add('$nm $qty $rate $tot');
    if (name.length > nameW) out.add('  ${name.substring(nameW)}');
  }
  out.add(div);
  out.add(two('Subtotal:', 'Tk ${(d['subtotal'] as double).toStringAsFixed(2)}'));
  if ((d['discount'] as double) > 0) out.add(two('Discount:', '-Tk ${(d['discount'] as double).toStringAsFixed(2)}'));
  if ((d['delivery'] as double) > 0 || d['deliveryPaid'] == true) {
    out.add(two('Delivery Charge:', d['deliveryPaid'] == true ? 'PAID' : '+Tk ${(d['delivery'] as double).toStringAsFixed(2)}'));
  }
  if ((d['advance'] as double) > 0) out.add(two('Advance Paid:', '-Tk ${(d['advance'] as double).toStringAsFixed(2)}'));
  out.add(ddiv);
  out.add(two('GRAND TOTAL:', 'Tk ${(d['grandTotal'] as double).toStringAsFixed(2)}'));
  out.add(ddiv);
  if (s('notes').isNotEmpty) {
    out.add(center('Note: ${s('notes')}'));
    out.add(div);
  }
  out.add(center(s('footer').isEmpty ? 'Thank you for your business!' : s('footer')));
  if (s('fb').isNotEmpty) out.add(center('FB: ${s('fb')}'));
  if (s('ig').isNotEmpty) out.add(center('IG: ${s('ig')}'));
  return out.join('\n');
}

// ── Bluetooth ───────────────────────────────────────────────────────────────
// ponytail: lists paired printers only (pair in Android settings); no live discovery scan.
Future<List<Printer>> listPairedPrinters() async {
  final st = await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
  if (st.values.any((s) => !s.isGranted)) throw 'Bluetooth permission is required';
  final l = await PrintBluetoothThermal.pairedBluetooths;
  return [for (final b in l) Printer(b.name, b.macAdress)];
}

/// Prints several receipts in one connection. Throws a String message on failure.
Future<void> printBluetooth(List<String> texts) async {
  final p = await PrinterPrefs.printer();
  if (p == null) throw 'No POS printer selected. Connect one in Profile.';
  final st = await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
  if (st.values.any((s) => !s.isGranted)) throw 'Bluetooth permission is required';
  if (!await PrintBluetoothThermal.connectionStatus) {
    if (!await PrintBluetoothThermal.connect(macPrinterAddress: p.address)) {
      throw 'Could not connect to ${p.name}. Is it on and in range?';
    }
  }
  for (final t in texts) {
    // ASCII-only: most thermal printers have no Unicode codepage ('Tk' used for taka).
    final ascii = t.codeUnits.map((c) => c < 128 ? c : 0x3F).toList();
    final bytes = <int>[0x1B, 0x40, ...ascii, 0x0A, 0x0A, 0x0A, 0x0A];
    if (!await PrintBluetoothThermal.writeBytes(bytes)) throw 'Printer write failed';
  }
}

// ── PDF ─────────────────────────────────────────────────────────────────────
Future<Uint8List> receiptPdf(List<String> texts, String paper) async {
  final doc = pw.Document();
  final width = (paper == '58mm' ? 58.0 : 80.0) * PdfPageFormat.mm;
  final fmt = PdfPageFormat(width, double.infinity, marginAll: 4 * PdfPageFormat.mm);
  for (final t in texts) {
    doc.addPage(pw.Page(
      pageFormat: fmt,
      build: (_) => pw.Text(t, style: pw.TextStyle(font: pw.Font.courier(), fontSize: paper == '58mm' ? 6.2 : 7.4)),
    ));
  }
  return doc.save();
}

Future<void> sharePdf(List<String> texts, String paper, String name) async =>
    Printing.sharePdf(bytes: await receiptPdf(texts, paper), filename: name);

Future<void> systemPrint(List<String> texts, String paper, String name) async =>
    Printing.layoutPdf(name: name, onLayout: (_) => receiptPdf(texts, paper));
