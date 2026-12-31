import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/eg_tema.dart';

/// Uygulama içi doğrudan PDF görüntüleyici, yazdırma ve paylaşım ekranı.
///
/// Hem tekil tarama PDF'leri hem de birleşik Proje PDF'leri oluşturulduğunda
/// veya proje kartından tıklandığında uygulama dışına çıkmadan doğrudan açılır.
class PdfPreviewScreen extends StatelessWidget {
  final String title;
  final String fileName;
  final Uint8List? pdfBytes;
  final String? savedFilePath;

  const PdfPreviewScreen({
    super.key,
    required this.title,
    required this.fileName,
    this.pdfBytes,
    this.savedFilePath,
  }) : assert(
          pdfBytes != null || savedFilePath != null,
          'pdfBytes veya savedFilePath sağlanmalıdır.',
        );

  Future<Uint8List> _loadBytes(PdfPageFormat _) async {
    if (pdfBytes != null) return pdfBytes!;
    final file = File(savedFilePath!);
    return file.readAsBytes();
  }

  Future<void> _sharePdf(BuildContext context) async {
    try {
      if (savedFilePath != null && await File(savedFilePath!).exists()) {
        await Share.shareXFiles(
          [XFile(savedFilePath!, mimeType: 'application/pdf')],
          subject: title,
        );
        return;
      }
      final bytes = await _loadBytes(PdfPageFormat.a4);
      await Printing.sharePdf(bytes: bytes, filename: fileName);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF paylaşılamadı: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Paylaş',
            icon: Icon(Icons.share_outlined, color: eg.accentText),
            onPressed: () => _sharePdf(context),
          ),
        ],
      ),
      body: PdfPreview(
        build: _loadBytes,
        pdfFileName: fileName,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        allowSharing: true,
        allowPrinting: true,
        loadingWidget: Center(
          child: CircularProgressIndicator(color: eg.accent),
        ),
        pdfPreviewPageDecoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          border: Border.all(color: eg.border),
        ),
      ),
    );
  }
}
