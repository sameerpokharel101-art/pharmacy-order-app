import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';

/// Copy List / Share / Print-friendly output generator per supplier.
/// Strict scope: NO prices, rates, margins, discounts, or billing lines.
class ExportService {
  static String formatSupplierCallListText({
    required String supplierName,
    required String supplierPhone,
    required String orderDate,
    required List<OrderItem> items,
  }) {
    final buf = StringBuffer();
    buf.writeln('PHARMACY ORDER LIST');
    buf.writeln('Supplier : $supplierName');
    if (supplierPhone.trim().isNotEmpty) {
      buf.writeln('Phone    : ${supplierPhone.trim()}');
    }
    buf.writeln('Date     : $orderDate');
    buf.writeln('Items    : ${items.length}');
    buf.writeln('----------------------------------------');

    final byMfr = <String, List<OrderItem>>{};
    for (final item in items) {
      final m = item.manufacturerName ?? 'Unassigned';
      byMfr.putIfAbsent(m, () => []).add(item);
    }

    var idx = 1;
    final sortedKeys = byMfr.keys.toList()..sort();
    for (final mfr in sortedKeys) {
      buf.writeln('');
      buf.writeln('[ $mfr ]');
      for (final item in byMfr[mfr]!) {
        final str = item.strength.trim().isEmpty ? '' : ' ${item.strength.trim()}';
        final qty = item.qty.trim().isEmpty ? '' : '  —  Qty: ${item.qty.trim()}';
        final statusMark = item.status == 'ordered'
            ? ' [ORDERED]'
            : (item.status == 'not_available' ? ' [N/A]' : '');
        buf.writeln('${idx++}. ${item.medicineName}$str$qty$statusMark');
      }
    }

    buf.writeln('');
    buf.writeln('----------------------------------------');
    buf.writeln('Generated ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}');
    return buf.toString();
  }

  static Future<void> copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  static Future<void> shareCallList({
    required String supplierName,
    required String text,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Order List - $supplierName',
      ),
    );
  }

  static Future<void> printCallList({
    required String supplierName,
    required String supplierPhone,
    required String orderDate,
    required List<OrderItem> items,
  }) async {
    final doc = pw.Document();
    final byMfr = <String, List<OrderItem>>{};
    for (final item in items) {
      final m = item.manufacturerName ?? 'Unassigned';
      byMfr.putIfAbsent(m, () => []).add(item);
    }
    final sortedKeys = byMfr.keys.toList()..sort();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text(
            'PHARMACY ORDER LIST',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Supplier: $supplierName${supplierPhone.trim().isNotEmpty ? '   |   Phone: ${supplierPhone.trim()}' : ''}',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            'Date: $orderDate   |   Total Items: ${items.length}',
            style: const pw.TextStyle(fontSize: 11),
          ),
          pw.Divider(thickness: 1.5),
          pw.SizedBox(height: 8),
          for (final mfr in sortedKeys) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              color: PdfColors.grey200,
              child: pw.Text(
                mfr,
                style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
              columnWidths: {
                0: const pw.FlexColumnWidth(4),
                1: const pw.FlexColumnWidth(1.6),
                2: const pw.FlexColumnWidth(1.5),
                3: const pw.FlexColumnWidth(1.3),
              },
              children: [
                for (final item in byMfr[mfr]!)
                  pw.TableRow(
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(item.medicineName, style: const pw.TextStyle(fontSize: 11)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(item.strength, style: const pw.TextStyle(fontSize: 11)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(item.qty, style: const pw.TextStyle(fontSize: 11)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(
                          item.status == 'ordered'
                              ? 'ORDERED'
                              : (item.status == 'not_available' ? 'N/A' : '[  ]'),
                          style: pw.TextStyle(
                            fontSize: 10.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            pw.SizedBox(height: 10),
          ],
        ],
      ),
    );

    await Printing.layoutPdf(
      name: 'order_${supplierName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}_$orderDate.pdf',
      onLayout: (format) async => doc.save(),
    );
  }
}
