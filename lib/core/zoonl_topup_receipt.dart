import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

Future<void> showZoonlTopupConfirmation(
  BuildContext context, {
  required String title,
  required String transactionNo,
  required String recipientName,
  required String recipientId,
  required String coins,
  required String source,
  required String balance,
  String? agencyName,
  String? rate,
  String? baseCoins,
  String? bonusPercent,
  String? bonusCoins,
  DateTime? issuedAt,
}) async {
  final issued = (issuedAt ?? DateTime.now()).toLocal();
  final issuedDate = '${issued.day.toString().padLeft(2, '0')}/${issued.month.toString().padLeft(2, '0')}/${issued.year}';
  final issuedTime = '${issued.hour.toString().padLeft(2, '0')}:${issued.minute.toString().padLeft(2, '0')}';
  final details = <String, String>{
    'Transaction': transactionNo,
    'Date': issuedDate,
    'Time': issuedTime,
    'Recipient': recipientName,
    'ZOONL ID': recipientId,
    if (agencyName != null && agencyName.isNotEmpty) 'Agency': agencyName,
    if (baseCoins != null) 'Base coins': baseCoins,
    if (bonusPercent != null) 'Bonus percentage': '$bonusPercent%',
    if (bonusCoins != null) 'Bonus coins received': '+$bonusCoins',
    'Total coins credited': coins,
    if (rate != null && rate.isNotEmpty) 'Official rate': rate,
    'Issued by': source,
    'New balance / stock': balance,
    'Status': 'COMPLETED',
  };
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Row(children: const [
        Icon(Icons.check_circle, color: Colors.green),
        SizedBox(width: 8),
        Expanded(child: Text('TOP-UP CONFIRMED')),
      ]),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final entry in details.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 116, child: Text(entry.key, style: const TextStyle(color: Colors.black54))),
                  Expanded(child: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('CLOSE'),
        ),
        FilledButton.icon(
          onPressed: () async {
            final doc = pw.Document();
            doc.addPage(pw.Page(
              pageFormat: PdfPageFormat.a4,
              build: (_) => pw.Padding(
                padding: const pw.EdgeInsets.all(28),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.symmetric(vertical: 20, horizontal: 18),
                    decoration: pw.BoxDecoration(
                      gradient: const pw.LinearGradient(colors: [PdfColor(0.16, 0.07, 0.34), PdfColor(0.36, 0.18, 0.58), PdfColor(0.05, 0.48, 0.55)]),
                      borderRadius: pw.BorderRadius.circular(18),
                    ),
                    child: pw.Column(children: [
                      pw.Container(
                        width: 54, height: 54,
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(color: PdfColor(1, .82, .42), width: 2),
                          borderRadius: pw.BorderRadius.circular(16),
                        ),
                        alignment: pw.Alignment.center,
                        child: pw.Text('ZL', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColor(.22, .10, .43))),
                      ),
                      pw.SizedBox(height: 9),
                      pw.Text('ZOONL LIVE', style: pw.TextStyle(fontSize: 27, letterSpacing: 2.2, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                      pw.SizedBox(height: 4),
                      pw.Text('OFFICIAL DIGITAL TOP-UP', style: pw.TextStyle(fontSize: 9, letterSpacing: 1.8, fontWeight: pw.FontWeight.bold, color: PdfColor(1, .85, .55))),
                    ]),
                  ),
                  pw.SizedBox(height: 18),
                  pw.Center(child: pw.Text('OFFICIAL TOP-UP CONFIRMATION', style: pw.TextStyle(fontSize: 14, letterSpacing: 1.1, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple))),
                  pw.SizedBox(height: 22),
                  pw.Container(
                    padding: const pw.EdgeInsets.all(14),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.deepPurple, width: 1.2),
                      borderRadius: pw.BorderRadius.circular(12),
                      color: PdfColors.grey100,
                    ),
                    child: pw.Column(children: [
                      for (final entry in details.entries)
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 7),
                          child: pw.Row(children: [
                            pw.SizedBox(width: 125, child: pw.Text(entry.key, style: pw.TextStyle(color: PdfColors.grey700))),
                            pw.Expanded(child: pw.Text(entry.value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                          ]),
                        ),
                    ]),
                  ),
                  pw.Spacer(),
                  pw.Text('Generated by ZOONL LIVE • Keep this receipt for your records.',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                ]),
              ),
            ));
            await Printing.sharePdf(
              bytes: await doc.save(),
              filename: 'ZOONL_TOPUP_$transactionNo.pdf',
            );
          },
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('SHARE / SAVE PDF'),
        ),
      ],
    ),
  );
}
