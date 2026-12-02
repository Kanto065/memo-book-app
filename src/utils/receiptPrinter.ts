import * as Print from 'expo-print';
import * as Sharing from 'expo-sharing';
import { Linking, Alert, Platform } from 'react-native';

export interface ReceiptData {
  shopName: string;
  shopAddress?: string;
  shopPhone?: string;
  fbLink?: string;
  igLink?: string;
  footerText?: string;
  invoiceNumber: string;
  date: string;
  customerName?: string;
  customerPhone?: string;
  customerEmail?: string;
  customerAddress?: string;
  items: {
    name: string;
    quantity: number;
    unitPrice: number;
  }[];
  subtotal: number;
  discount?: number;
  advanceAmount?: number;
  deliveryCharge?: number;
  isDeliveryPaid?: boolean;
  grandTotal: number;
  notes?: string;
}

export type PaperSize = '58mm' | '80mm';

/**
 * Pure TypeScript UTF-8 to Base64 encoder (reliable on React Native Hermes without btoa/Buffer dependencies)
 */
export function encodeBase64(str: string): string {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const bytes: number[] = [];

  for (let i = 0; i < str.length; i++) {
    let code = str.charCodeAt(i);
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code < 0xd800 || code >= 0xe000) {
      bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    } else {
      i++;
      code = 0x10000 + (((code & 0x3ff) << 10) | (str.charCodeAt(i) & 0x3ff));
      bytes.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    }
  }

  let result = '';
  let i = 0;
  while (i < bytes.length) {
    const b1 = bytes[i++];
    const b2 = i < bytes.length ? bytes[i++] : NaN;
    const b3 = i < bytes.length ? bytes[i++] : NaN;

    const c1 = b1 >> 2;
    const c2 = ((b1 & 3) << 4) | (isNaN(b2) ? 0 : b2 >> 4);
    const c3 = isNaN(b2) ? 64 : ((b2 & 15) << 2) | (isNaN(b3) ? 0 : b3 >> 6);
    const c4 = isNaN(b3) ? 64 : b3 & 63;

    result +=
      chars.charAt(c1) +
      chars.charAt(c2) +
      (c3 === 64 ? '=' : chars.charAt(c3)) +
      (c4 === 64 ? '=' : chars.charAt(c4));
  }
  return result;
}

/**
 * Generate plain text receipt formatted specifically for 58mm (32 chars) or 80mm (48 chars) thermal printers
 * Uses standard ASCII characters ('Tk') so hardware ESC/POS printers without Unicode won't print gibberish.
 */
export function generateReceiptText(data: ReceiptData, paperSize: PaperSize = '58mm'): string {
  const width = paperSize === '58mm' ? 32 : 48;
  const divider = '-'.repeat(width);
  const doubleDivider = '='.repeat(width);

  const center = (str: string) => {
    if (str.length >= width) return str.slice(0, width);
    const left = Math.floor((width - str.length) / 2);
    return ' '.repeat(left) + str;
  };

  const line2Cols = (left: string, right: string) => {
    const space = width - left.length - right.length;
    if (space <= 0) return `${left}\n${' '.repeat(Math.max(0, width - right.length))}${right}`;
    return left + ' '.repeat(space) + right;
  };

  const lines: string[] = [];
  lines.push(doubleDivider);
  lines.push(center(data.shopName.toUpperCase()));
  if (data.shopAddress) lines.push(center(data.shopAddress));
  if (data.shopPhone) lines.push(center(`Phone: ${data.shopPhone}`));
  lines.push(divider);
  lines.push(center('POS INVOICE'));
  lines.push(divider);
  lines.push(line2Cols(`Invoice: ${data.invoiceNumber}`, `Date: ${data.date}`));
  if (data.customerName) lines.push(`Customer: ${data.customerName}`);
  if (data.customerPhone) lines.push(`Phone: ${data.customerPhone}`);
  if (data.customerAddress) lines.push(`Address: ${data.customerAddress}`);
  lines.push(divider);

  if (paperSize === '58mm') {
    // 32 chars: Item (15) + " " + Qty (3) + " " + Rate (5) + " " + Total (6) = 32
    lines.push('Item            Qty  Rate  Total');
    lines.push(divider);
    for (const item of data.items) {
      const name = item.name.length > 15 ? item.name.slice(0, 15) : item.name.padEnd(15);
      const qty = String(item.quantity).padStart(3);
      const rate = item.unitPrice.toFixed(0).padStart(5);
      const total = (item.quantity * item.unitPrice).toFixed(0).padStart(6);
      lines.push(`${name} ${qty} ${rate} ${total}`);
      if (item.name.length > 15) {
        lines.push(`  ${item.name.slice(15)}`);
      }
    }
  } else {
    // 48 chars: Item (25) + " " + Qty (4) + " " + Rate (8) + " " + Total (8)
    lines.push('Item                        Qty    Rate    Total');
    lines.push(divider);
    for (const item of data.items) {
      const name = item.name.length > 25 ? item.name.slice(0, 25) : item.name.padEnd(25);
      const qty = String(item.quantity).padStart(4);
      const rate = item.unitPrice.toFixed(2).padStart(8);
      const total = (item.quantity * item.unitPrice).toFixed(2).padStart(8);
      lines.push(`${name} ${qty} ${rate} ${total}`);
      if (item.name.length > 25) {
        lines.push(`  ${item.name.slice(25)}`);
      }
    }
  }

  lines.push(divider);
  lines.push(line2Cols('Subtotal:', `Tk ${data.subtotal.toFixed(2)}`));
  if (data.discount && data.discount > 0) {
    lines.push(line2Cols('Discount:', `-Tk ${data.discount.toFixed(2)}`));
  }
  if ((data.deliveryCharge !== undefined && data.deliveryCharge > 0) || data.isDeliveryPaid) {
    lines.push(
      line2Cols('Delivery Charge:', data.isDeliveryPaid ? 'PAID' : `+Tk ${(data.deliveryCharge ?? 0).toFixed(2)}`)
    );
  }
  if (data.advanceAmount && data.advanceAmount > 0) {
    lines.push(line2Cols('Advance Paid:', `-Tk ${data.advanceAmount.toFixed(2)}`));
  }
  lines.push(doubleDivider);
  lines.push(line2Cols('GRAND TOTAL:', `Tk ${data.grandTotal.toFixed(2)}`));
  lines.push(doubleDivider);

  if (data.notes) {
    lines.push(center(`Note: ${data.notes}`));
    lines.push(divider);
  }

  lines.push(center(data.footerText || 'Thank you for your business!'));
  if (data.fbLink) lines.push(center(`FB: ${data.fbLink}`));
  if (data.igLink) lines.push(center(`IG: ${data.igLink}`));
  lines.push('\n\n\n'); // Line feeds for paper tear-off

  return lines.join('\n');
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function formatMoney(value: number): string {
  return value.toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

function renderReceiptBlockHtml(data: ReceiptData, paperSize: PaperSize): string {
  const is58 = paperSize === '58mm';
  const fontSize = is58 ? '10px' : '11px';

  const itemsRows =
    data.items.length > 0
      ? data.items
          .map(
            (item) => `
      <tr>
        <td class="col-item">${escapeHtml(item.name)}</td>
        <td class="col-qty">${item.quantity}</td>
        <td class="col-rate">${formatMoney(item.unitPrice)}</td>
        <td class="col-total">${formatMoney(item.quantity * item.unitPrice)}</td>
      </tr>
    `
          )
          .join('')
      : `<tr><td colspan="4" style="text-align:center;padding:8px 0;">No items</td></tr>`;

  const customerName = data.customerName || 'Walk-in Customer';
  const showDelivery =
    (data.deliveryCharge !== undefined && data.deliveryCharge > 0) ||
    data.isDeliveryPaid ||
    data.deliveryCharge === 0;

  return `
  <div class="receipt">
    <div class="header">
      <h2>${escapeHtml(data.shopName)}</h2>
      ${data.shopAddress ? `<p class="addr">${escapeHtml(data.shopAddress)}</p>` : ''}
      ${data.shopPhone ? `<p class="phone">Phone: ${escapeHtml(data.shopPhone)}</p>` : ''}
    </div>

    <div class="tag">POS INVOICE</div>

    <div class="meta-row">
      <div>
        <div class="meta-label">INVOICE NO.</div>
        <div class="meta-val">${escapeHtml(data.invoiceNumber)}</div>
      </div>
      <div style="text-align: right;">
        <div class="meta-label">DATE</div>
        <div class="meta-val">${escapeHtml(data.date)}</div>
      </div>
    </div>

    ${
      customerName || data.customerPhone || data.customerAddress
        ? `
      <div class="customer-box">
        <div class="meta-label" style="margin-bottom: 4px;">BILLED TO</div>
        <div class="cust-top">
          <span style="flex: 1; word-break: break-word;">Name: ${escapeHtml(customerName)}</span>
          ${data.customerPhone ? `<span style="white-space: nowrap; text-align: right;">Phone: ${escapeHtml(data.customerPhone)}</span>` : ''}
        </div>
        ${data.customerAddress ? `<div style="margin-top: 3px; word-break: break-word;">Address: ${escapeHtml(data.customerAddress)}</div>` : ''}
      </div>
    `
        : ''
    }

    <table class="items-table">
      <thead>
        <tr>
          <th class="col-item">Item</th>
          <th class="col-qty">Qty</th>
          <th class="col-rate">Rate</th>
          <th class="col-total">Total</th>
        </tr>
      </thead>
      <tbody>
        ${itemsRows}
      </tbody>
    </table>

    <div class="totals-box">
      <div class="totals-row">
        <span>Subtotal</span>
        <span>${formatMoney(data.subtotal)}</span>
      </div>
      ${
        data.discount && data.discount > 0
          ? `
      <div class="totals-row">
        <span>Discount</span>
        <span>−${formatMoney(data.discount)}</span>
      </div>
      `
          : ''
      }
      ${
        showDelivery
          ? `
      <div class="totals-row">
        <span>Delivery Charge</span>
        <span style="${data.isDeliveryPaid ? 'font-weight:800;text-transform:uppercase;' : ''}">
          ${data.isDeliveryPaid ? 'PAID' : `+${formatMoney(data.deliveryCharge ?? 0)}`}
        </span>
      </div>
      `
          : ''
      }
      ${
        data.advanceAmount && data.advanceAmount > 0
          ? `
      <div class="totals-row">
        <span>Advance Payment</span>
        <span>−${formatMoney(data.advanceAmount)}</span>
      </div>
      `
          : ''
      }

      <div class="grand-total">
        <span>Grand Total</span>
        <span style="font-size: ${is58 ? '13px' : '15px'};">৳${formatMoney(data.grandTotal)}</span>
      </div>
    </div>

    ${data.notes ? `<div class="notes-box">Note: ${escapeHtml(data.notes)}</div>` : ''}

    <div class="footer">
      <p class="footer-msg">${escapeHtml(data.footerText || 'Thank you for your purchase!')}</p>
      ${
        data.fbLink || data.igLink
          ? `
        <div class="social-wrap">
          ${data.fbLink ? `<p class="social-line">FB: ${escapeHtml(data.fbLink)}</p>` : ''}
          ${data.igLink ? `<p class="social-line">IG: ${escapeHtml(data.igLink)}</p>` : ''}
        </div>
      `
          : ''
      }
    </div>
  </div>
  `;
}

function buildHtmlDocument(bodyHtml: string, title: string, paperSize: PaperSize = '58mm'): string {
  const is58 = paperSize === '58mm';
  const maxWidth = is58 ? '220px' : '320px';
  const fontSize = is58 ? '10px' : '11px';

  return `
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${escapeHtml(title)}</title>
  <style>
    @page {
      margin: 0;
      size: ${is58 ? '58mm auto' : '80mm auto'};
    }
    * {
      box-sizing: border-box;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    html, body {
      height: auto !important;
      min-height: 0 !important;
      margin: 0 !important;
      padding: 0 !important;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif;
      color: #000000;
      background: #ffffff;
      font-size: ${fontSize};
    }
    .receipt-page {
      page-break-after: always;
      break-after: page;
    }
    .receipt-page:last-child {
      page-break-after: auto;
      break-after: auto;
    }
    .receipt {
      width: 100%;
      max-width: ${maxWidth};
      margin: 0 auto;
      padding: 4px;
      background: #ffffff;
      zoom: 0.88;
    }
    .header {
      background: transparent;
      color: #000000;
      padding: 8px 4px;
      border-bottom: 1px dashed #000000;
      text-align: center;
    }
    .header h2 {
      margin: 0;
      font-size: ${is58 ? '15px' : '17px'};
      font-weight: 800;
      line-height: 1.2;
      color: #000000;
    }
    .header .addr {
      margin: 4px 0 0 0;
      font-size: ${fontSize};
      font-weight: 600;
      line-height: 1.3;
      color: #000000;
    }
    .header .phone {
      margin: 2px 0 0 0;
      font-size: ${fontSize};
      font-weight: 800;
      color: #000000;
    }
    .tag {
      text-align: center;
      padding: 6px 0;
      font-size: 10px;
      font-weight: 800;
      text-transform: uppercase;
      letter-spacing: 1.5px;
      color: #000000;
      border-bottom: 1px dashed #000000;
    }
    .meta-row {
      display: flex;
      justify-content: space-between;
      padding: 8px 4px;
      border-bottom: 1px dashed #000000;
    }
    .meta-label {
      font-size: ${fontSize};
      font-weight: 800;
      text-transform: uppercase;
      color: #000000;
    }
    .meta-val {
      font-size: ${fontSize};
      font-weight: 500;
      color: #000000;
      margin-top: 1px;
    }
    .customer-box {
      border-bottom: 1px dashed #000000;
      padding: 8px 4px;
      font-size: ${fontSize};
      font-weight: 500;
      color: #000000;
    }
    .cust-top {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      gap: 8px;
    }
    .items-table {
      width: 100%;
      border-collapse: collapse;
      margin-top: 4px;
      padding: 0 4px;
    }
    .items-table th {
      border-bottom: 1px dashed #000000;
      padding: 6px 2px 4px 2px;
      font-size: ${fontSize};
      text-transform: uppercase;
      color: #000000;
      font-weight: 800;
    }
    .items-table td {
      padding: 4px 2px;
      font-size: ${fontSize};
      font-weight: 500;
      color: #000000;
      vertical-align: top;
      line-height: 1.2;
    }
    .col-item { text-align: left; }
    .col-qty { text-align: center; width: ${is58 ? '22px' : '26px'}; }
    .col-rate { text-align: right; width: ${is58 ? '44px' : '50px'}; }
    .col-total { text-align: right; width: ${is58 ? '48px' : '56px'}; }
    .totals-box {
      margin-top: 4px;
      border-top: 1px dashed #000000;
      padding: 6px 4px 0 4px;
      font-size: ${fontSize};
      font-weight: 700;
      color: #000000;
    }
    .totals-row {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 4px;
    }
    .grand-total {
      margin: 4px 0 10px 0;
      border: 1px dashed #000000;
      padding: 8px 10px;
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: ${is58 ? '12px' : '13px'};
      font-weight: 800;
      color: #000000;
      background: #ffffff;
    }
    .notes-box {
      padding: 0 4px 6px 4px;
      text-align: center;
      font-size: 10px;
      font-weight: 800;
      color: #000000;
    }
    .footer {
      border-top: 1px dashed #000000;
      margin: 0 4px;
      padding: 10px 4px 14px 4px;
      text-align: center;
      color: #000000;
    }
    .footer-msg {
      margin: 0;
      font-size: 10px;
      font-weight: 700;
      color: #000000;
    }
    .social-wrap {
      border-top: 1px dashed #000000;
      margin: 6px 8px 0 8px;
      padding-top: 6px;
    }
    .social-line {
      margin: 2px 0;
      font-size: 10px;
      font-weight: 700;
      color: #000000;
      word-break: break-all;
    }
  </style>
</head>
<body>
  ${bodyHtml}
</body>
</html>
`;
}

/**
 * Generate thermal-optimized HTML receipt matching the web InvoiceTemplate & 80mm/58mm config
 */
export function generateReceiptHtml(data: ReceiptData, paperSize: PaperSize = '58mm'): string {
  return buildHtmlDocument(
    renderReceiptBlockHtml(data, paperSize),
    `Invoice #${data.invoiceNumber}`,
    paperSize
  );
}

/**
 * Generate combined HTML for batch printing multiple receipts with page breaks
 */
export function generateMultipleReceiptsHtml(
  dataList: ReceiptData[],
  paperSize: PaperSize = '58mm'
): string {
  const body = dataList
    .map((data) => `<div class="receipt-page">${renderReceiptBlockHtml(data, paperSize)}</div>`)
    .join('');
  return buildHtmlDocument(body, `Invoices (${dataList.length})`, paperSize);
}

/**
 * Direct Print to Bluetooth POS Printer
 * Prints directly using internal Bluetooth Classic / BLE without any external apps (no RawBT needed).
 */
export async function printViaBluetoothPos(
  data: ReceiptData,
  paperSize: PaperSize = '58mm',
  onStatusUpdate?: (status: string) => void,
  targetAddress?: string
): Promise<boolean> {
  try {
    const { printReceiptBluetooth } = require('./bluetoothPrinter');
    await printReceiptBluetooth(data, paperSize, targetAddress, onStatusUpdate);
    return true;
  } catch (err: any) {
    if (err?.message === 'NO_PRINTER_PAIRED') {
      Alert.alert(
        'No Bluetooth Printer Found',
        'Please pair your Bluetooth POS printer in Android Bluetooth Settings first, then tap Print.',
        [{ text: 'OK' }]
      );
      return false;
    }

    Alert.alert(
      'Print Error',
      `Failed to print to Bluetooth printer: ${err?.message || err}. Would you like to use Android System Print instead?`,
      [
        {
          text: 'Android Print Dialog',
          onPress: () => printReceipt(data, paperSize),
        },
        { text: 'Cancel', style: 'cancel' },
      ]
    );
    return false;
  }
}

/**
 * Print via Android Print Spooler (PrintManager) with thermal roll dimensions
 */
export async function printReceipt(data: ReceiptData, paperSize: PaperSize = '58mm'): Promise<void> {
  const html = generateReceiptHtml(data, paperSize);
  // Width in points: 58mm = ~164pt, 80mm = ~226pt
  const width = paperSize === '58mm' ? 164 : 226;
  await Print.printAsync({
    html,
    width,
  });
}

/**
 * Batch print multiple receipts in a single print dialog with page breaks
 */
export async function printMultipleReceipts(
  dataList: ReceiptData[],
  paperSize: PaperSize = '58mm'
): Promise<void> {
  if (dataList.length === 0) return;
  const html = generateMultipleReceiptsHtml(dataList, paperSize);
  const width = paperSize === '58mm' ? 164 : 226;
  await Print.printAsync({
    html,
    width,
  });
}

/**
 * Export and share receipt as PDF
 */
export async function shareReceiptPdf(data: ReceiptData, paperSize: PaperSize = '58mm'): Promise<void> {
  const html = generateReceiptHtml(data, paperSize);
  const width = paperSize === '58mm' ? 164 : 226;
  const { uri } = await Print.printToFileAsync({
    html,
    width,
  });
  if (await Sharing.isAvailableAsync()) {
    await Sharing.shareAsync(uri, {
      UTI: '.pdf',
      mimeType: 'application/pdf',
      dialogTitle: `Share Invoice #${data.invoiceNumber}`,
    });
  }
}

/**
 * Export and share multiple receipts as a combined multi-page PDF
 */
export async function shareMultipleReceiptsPdf(
  dataList: ReceiptData[],
  paperSize: PaperSize = '58mm'
): Promise<void> {
  if (dataList.length === 0) return;
  const html = generateMultipleReceiptsHtml(dataList, paperSize);
  const width = paperSize === '58mm' ? 164 : 226;
  const { uri } = await Print.printToFileAsync({
    html,
    width,
  });
  if (await Sharing.isAvailableAsync()) {
    await Sharing.shareAsync(uri, {
      UTI: '.pdf',
      mimeType: 'application/pdf',
      dialogTitle: `Share ${dataList.length} Invoices`,
    });
  }
}

/**
 * Share plain text receipt directly (compatible with Bluetooth Share, WhatsApp, SMS)
 */
export async function shareReceiptText(data: ReceiptData, paperSize: PaperSize = '58mm'): Promise<void> {
  const text = generateReceiptText(data, paperSize);
  if (await Sharing.isAvailableAsync()) {
    const html = `<pre style="font-family: monospace; font-size: 12px; padding: 12px;">${text}</pre>`;
    const { uri } = await Print.printToFileAsync({ html });
    await Sharing.shareAsync(uri, {
      UTI: '.pdf',
      mimeType: 'application/pdf',
      dialogTitle: `Invoice #${data.invoiceNumber}`,
    });
  }
}
