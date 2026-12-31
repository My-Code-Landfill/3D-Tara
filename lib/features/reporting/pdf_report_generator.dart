import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/models/grid_cell.dart';
import '../../core/models/scan_record.dart';
import '../../core/models/volume_result.dart';

/// 3DTARA 2 Sayfalık Profesyonel Vektörel PDF Rapor Üreteci.
///
/// Sayfa 1: Proje/tarama başlığı, tarih/saat, Dolgu/Kazı/Net hacim, tahmini tonaj,
///          malzeme yoğunluğu, tarama kalitesi (% güvenle ölçülen), boyutlar ve
///          taban özeti + etek çizgili 3D/plan görseli.
/// Sayfa 2: Üstten fotoğraf dokulu görünüm, renkli Yükseklik & Eşyükselti planı
///          (kırmızı taralı boşluklarla), saha referans fotoğrafı,
///          "Dikkat Edilmesi Gerekenler" (% taranmadı & 1 cm zemin hatası etkisi),
///          "Yöntem" teknik kutusu ve Onay / Sorumluluk Reddi imza bloğu.
class PdfReportGenerator {
  static const String _disclaimerTr =
      'Bu ölçüm stok yönetimi ve planlama amaçlı gösterge niteliğindedir; '
      'resmi/yasal haritacılık ölçümü değildir.';

  static pw.ThemeData? _cachedTheme;

  /// Türkçe karakterlerin (`ğ, Ğ, ş, Ş, ı, İ, ö, Ö, ü, Ü, ç, Ç`) tüm PDF
  /// görüntüleyicilerde kusursuz çizilmesi için gömülü Unicode Roboto TTF yükler.
  static Future<pw.ThemeData?> _loadTurkishTheme() async {
    if (_cachedTheme != null) return _cachedTheme;
    try {
      final regData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      _cachedTheme = pw.ThemeData.withFont(
        base: pw.Font.ttf(regData),
        bold: pw.Font.ttf(boldData),
      );
      return _cachedTheme;
    } catch (_) {
      // Saf Dart birim testi ortamında doğrudan dosya sisteminden yükle
      try {
        final regFile = File('assets/fonts/Roboto-Regular.ttf');
        final boldFile = File('assets/fonts/Roboto-Bold.ttf');
        if (await regFile.exists() && await boldFile.exists()) {
          final regBytes = await regFile.readAsBytes();
          final boldBytes = await boldFile.readAsBytes();
          _cachedTheme = pw.ThemeData.withFont(
            base: pw.Font.ttf(ByteData.sublistView(regBytes)),
            bold: pw.Font.ttf(ByteData.sublistView(boldBytes)),
          );
          return _cachedTheme;
        }
      } catch (_) {}
      return null;
    }
  }

  /// Tek bir tarama için 2 sayfalık vektörel PDF baytlarını üretir.
  static Future<Uint8List> generateSingleScanReport({
    required ScanRecord record,
    ProjectJob? project,
    Uint8List? model3dPreviewPng,
    Uint8List? topPhotoTexturePng,
    Uint8List? referenceSitePhotoPng,
  }) async {
    final theme = await _loadTurkishTheme();
    final doc = pw.Document(
      title: '3DTARA Raporu - ${record.title}',
      author: '3DTARA Mobil 3D Tarama',
      theme: theme,
    );

    final result = record.result;
    if (result == null) {
      throw StateError('İşlenmemiş tarama için PDF raporu oluşturulamaz.');
    }

    _appendTwoPageScanSection(
      doc: doc,
      record: record,
      result: result,
      project: project,
      model3dPreviewPng: model3dPreviewPng,
      topPhotoTexturePng: topPhotoTexturePng,
      referenceSitePhotoPng: referenceSitePhotoPng,
    );

    return doc.save();
  }

  /// Bir projedeki tüm taramaları içeren tek birleşik PDF raporu üretir.
  static Future<Uint8List> generateProjectSummaryReport({
    required ProjectJob project,
    required List<ScanRecord> scans,
  }) async {
    final theme = await _loadTurkishTheme();
    final doc = pw.Document(
      title: '3DTARA Proje Raporu - ${project.name}',
      author: '3DTARA Mobil 3D Tarama',
      theme: theme,
    );

    final completed = scans.where((s) => s.result != null).toList();
    final totalVol =
        completed.fold<double>(0.0, (acc, s) => acc + s.primaryVolumeM3);
    final totalTons =
        completed.fold<double>(0.0, (acc, s) => acc + s.estimatedMetricTons);

    // Kapak / Proje Özet Tablosu Sayfası (çoklu sayfa taşma korumalı)
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => [
          _buildHeader(
            title: 'PROJE TOPLU HACİM RAPORU: ${project.name}',
            subtitle:
                'Müşteri: ${project.clientName} · Saha: ${project.siteLocation} · '
                'Tarih: ${DateFormat('dd.MM.yyyy HH:mm').format(DateTime.now())}',
            badgeText: '${completed.length} TARAMA',
          ),
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              _metricBox(
                'TOPLAM HACİM',
                '${totalVol.toStringAsFixed(2)} m³',
                PdfColors.orange800,
              ),
              pw.SizedBox(width: 10),
              _metricBox(
                'TOPLAM TAHMİNİ TONAJ',
                '${totalTons.toStringAsFixed(1)} t',
                PdfColors.blueGrey900,
              ),
              pw.SizedBox(width: 10),
              _metricBox(
                'ÖLÇÜLEN TARAMA SAYISI',
                '${completed.length}',
                PdfColors.green800,
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 9,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey900,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headers: [
              'Yığın / Tarama',
              'Mod',
              'Malzeme',
              'Yoğunluk',
              'Hacim (m³)',
              'Tonaj (t)',
              'Kalite',
            ],
            data: completed
                .map((s) => [
                      s.title,
                      s.mode.displayNameTr,
                      s.material.nameTr,
                      '${s.material.densityTonPerM3.toStringAsFixed(2)} t/m³',
                      s.primaryVolumeM3.toStringAsFixed(2),
                      s.estimatedMetricTons.toStringAsFixed(1),
                      '${s.result!.confidence.verdict.badgeTr} (%${s.result!.confidence.measuredPercent.toStringAsFixed(0)})',
                    ])
                .toList(),
          ),
          pw.SizedBox(height: 16),
          _buildDisclaimerAndSignatureBlock(
            scannedBy: '',
            checkedBy: '',
            dateStr: DateFormat('dd.MM.yyyy').format(DateTime.now()),
          ),
        ],
      ),
    );

    // Her tarama için 2 sayfalık detay ekle (saha referans fotoğrafı varsa göm)
    for (final s in completed) {
      Uint8List? refPhotoBytes;
      if (s.referencePhotoPath != null) {
        final f = File(s.referencePhotoPath!);
        if (await f.exists()) {
          try {
            refPhotoBytes = await f.readAsBytes();
          } catch (_) {}
        }
      }
      _appendTwoPageScanSection(
        doc: doc,
        record: s,
        result: s.result!,
        project: project,
        referenceSitePhotoPng: refPhotoBytes,
      );
    }

    return doc.save();
  }

  static void _appendTwoPageScanSection({
    required pw.Document doc,
    required ScanRecord record,
    required VolumeResult result,
    ProjectJob? project,
    Uint8List? model3dPreviewPng,
    Uint8List? topPhotoTexturePng,
    Uint8List? referenceSitePhotoPng,
  }) {
    final dateStr = DateFormat('dd.MM.yyyy HH:mm').format(record.capturedAt);
    final tons = result.estimatedMetricTons(record.material.densityTonPerM3);
    final isSmallObj = record.mode.isObjectScale;
    final liters = result.primaryVolumeM3 * 1000.0;
    final weightKg = tons * 1000.0;
    final gridCm = result.gridResolutionMeters * 100.0;
    final gridLabel = gridCm < 1.0
        ? '${(gridCm * 10).toStringAsFixed(0)} mm × ${(gridCm * 10).toStringAsFixed(0)} mm'
        : '${gridCm.toStringAsFixed(1)} cm × ${gridCm.toStringAsFixed(1)} cm';

    // ==================== SAYFA 1 ====================
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _buildHeader(
              title: record.title,
              subtitle:
                  '${project != null ? "${project.name} · " : ""}$dateStr · Mod: ${record.mode.displayNameTr}',
              badgeText: result.confidence.verdict.badgeTr,
            ),
            pw.SizedBox(height: 14),

            // Ana Hacim, Tonaj, Kalite KPI Kutuları
            pw.Row(
              children: [
                _metricBox(
                  isSmallObj
                      ? 'NESNE HACMİ'
                      : (record.mode.isExcavation ? 'KAZI HACMİ' : 'ÖLÇÜLEN HACİM'),
                  isSmallObj
                      ? '${liters.toStringAsFixed(2)} L'
                      : '${result.primaryVolumeM3.toStringAsFixed(2)} m³',
                  PdfColors.orange800,
                  subText: isSmallObj
                      ? '${(liters * 1000).toStringAsFixed(0)} cm³ · ${result.primaryVolumeM3.toStringAsFixed(4)} m³'
                      : 'Belirsizlik: ±${result.confidence.volumeUncertaintyM3.toStringAsFixed(2)} m³',
                ),
                pw.SizedBox(width: 8),
                _metricBox(
                  isSmallObj ? 'TAHMİNİ AĞIRLIK' : 'TAHMİNİ TONAJ',
                  isSmallObj
                      ? '${weightKg.toStringAsFixed(2)} kg'
                      : '${tons.toStringAsFixed(1)} t',
                  PdfColors.blueGrey900,
                  subText:
                      '${record.material.nameTr} (${record.material.densityTonPerM3.toStringAsFixed(2)} t/m³)',
                ),
                pw.SizedBox(width: 8),
                _metricBox(
                  'TARAMA KALİTESİ',
                  '%${result.confidence.measuredPercent.toStringAsFixed(0)} Ölçüldü',
                  PdfColors.green800,
                  subText:
                      'Taranmadı: %${result.confidence.unmeasuredPercent.toStringAsFixed(1)}',
                ),
              ],
            ),
            pw.SizedBox(height: 12),

            // Dolgu / Kazı / Net + Boyutlar & Taban Özeti Tablosu
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: _kvBox('Hacim Dökümü', [
                    (
                      'Dolgu Hacmi',
                      isSmallObj
                          ? '${(result.fillVolumeM3 * 1000).toStringAsFixed(2)} L'
                          : '${result.fillVolumeM3.toStringAsFixed(2)} m³'
                    ),
                    (
                      'Kazı Hacmi',
                      isSmallObj
                          ? '${(result.cutVolumeM3 * 1000).toStringAsFixed(2)} L'
                          : '${result.cutVolumeM3.toStringAsFixed(2)} m³'
                    ),
                    (
                      'Net Hacim',
                      isSmallObj
                          ? '${(result.netVolumeM3 * 1000).toStringAsFixed(2)} L'
                          : '${result.netVolumeM3.toStringAsFixed(2)} m³'
                    ),
                    (
                      '1 cm Zemin Etkisi',
                      isSmallObj
                          ? '±${(result.oneCmGroundErrorM3 * 1000).toStringAsFixed(2)} L'
                          : '±${result.oneCmGroundErrorM3.toStringAsFixed(2)} m³'
                    ),
                  ]),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _kvBox('Boyutlar ve Taban Özeti', [
                    (
                      'Taban Alanı',
                      isSmallObj
                          ? '${(result.footprintAreaM2 * 10000).toStringAsFixed(1)} cm²'
                          : '${result.footprintAreaM2.toStringAsFixed(2)} m²'
                    ),
                    (
                      'Uzunluk × Genişlik',
                      isSmallObj
                          ? '${(result.lengthMeters * 100).toStringAsFixed(1)} cm × ${(result.widthMeters * 100).toStringAsFixed(1)} cm'
                          : '${result.lengthMeters.toStringAsFixed(2)} m × ${result.widthMeters.toStringAsFixed(2)} m'
                    ),
                    (
                      'Maks. / Ort. Yükseklik',
                      isSmallObj
                          ? '${(result.maxHeightMeters * 100).toStringAsFixed(1)} cm / ${(result.averageHeightMeters * 100).toStringAsFixed(1)} cm'
                          : '${result.maxHeightMeters.toStringAsFixed(2)} m / ${result.averageHeightMeters.toStringAsFixed(2)} m'
                    ),
                    (
                      'Zemin Düzlemi Uyumu',
                      'RMSE ${result.groundPlane.rmseCm.toStringAsFixed(2)} cm · Eğim ${result.groundPlane.slopeDegrees.toStringAsFixed(1)}°'
                    ),
                  ]),
                ),
              ],
            ),
            pw.SizedBox(height: 14),

            // Etek Çizgili ve Taranmayan Alanları İşaretli 3D Model Görseli
            pw.Text(
              '3D MODEL ÖNİZLEMESİ (TURUNCU: ETEK ÇİZGİSİ · KIRMIZI TARALI: TARANMAYAN ALAN)',
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey800,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Expanded(
              child: pw.Container(
                width: double.infinity,
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  border: pw.Border.all(color: PdfColors.grey400),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                padding: const pw.EdgeInsets.all(10),
                child: model3dPreviewPng != null
                    ? pw.Image(pw.MemoryImage(model3dPreviewPng),
                        fit: pw.BoxFit.contain)
                    : _vectorDsmPlanGraphic(result, colorByConfidence: false),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                '3DTARA · Sayfa 1 / 2 · Cihaz İçi Çevrimdışı Rapor',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
            ),
          ],
        ),
      ),
    );

    // ==================== SAYFA 2 ====================
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _buildHeader(
              title: '${record.title} — Plan, Kalite ve Yöntem',
              subtitle: 'Üstten Fotoğraf Dokusu · Yükseklik & Eşyükselti Planı · Onay Bloğu',
              badgeText: 'SAYFA 2 / 2',
            ),
            pw.SizedBox(height: 12),

            // Üst Satır: Üstten Fotoğraf Dokulu Görünüm + Yükseklik & Eşyükselti Planı
            pw.Row(
              children: [
                pw.Expanded(
                  child: _visualCard(
                    title: 'ÜSTTEN FOTOĞRAF DOKULU GÖRÜNÜM (ETEK SINIRLI)',
                    child: topPhotoTexturePng != null
                        ? pw.Image(pw.MemoryImage(topPhotoTexturePng),
                            fit: pw.BoxFit.contain)
                        : _vectorDsmPlanGraphic(result, colorByConfidence: true),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _visualCard(
                    title: 'YÜKSEKLİK & EŞYÜKSELTİ PLANI (BOŞLUKLAR TARALI)',
                    child: _vectorDsmPlanGraphic(result, colorByConfidence: false),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),

            // Orta Satır: Saha Referans Fotoğrafı + Dikkat Edilmesi Gerekenler + Yöntem Kutusu
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 2,
                  child: _visualCard(
                    title: 'SAHADAN REFERANS FOTOĞRAF KARESİ',
                    height: 150,
                    child: referenceSitePhotoPng != null
                        ? pw.Image(pw.MemoryImage(referenceSitePhotoPng),
                            fit: pw.BoxFit.cover)
                        : pw.Center(
                            child: pw.Text(
                              'Saha referans karesi yerel paketten eklenir',
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: PdfColors.grey600,
                              ),
                            ),
                          ),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  flex: 3,
                  child: pw.Column(
                    children: [
                      _kvBox('Dikkat Edilmesi Gerekenler', [
                        (
                          'Görülmeyen / Tahmini Alan',
                          '%${result.confidence.unmeasuredPercent.toStringAsFixed(1)} (kırmızı çapraz taralı)'
                        ),
                        (
                          '1 cm Zemin Hatası Etkisi',
                          '±${result.oneCmGroundErrorM3.toStringAsFixed(2)} m³ (A_taban × 0.01 m)'
                        ),
                        (
                          'Zemin Halkası Kapsamı',
                          '%${result.confidence.groundRingCoveragePercent.toStringAsFixed(0)}'
                        ),
                      ]),
                      pw.SizedBox(height: 8),
                      _kvBox('Yöntem (Teknik Özet)', [
                        ('DSM Izgara Adımı', gridLabel),
                        ('Nokta Bulutu Sayısı', '${result.totalPointCount} nokta'),
                        ('Sensör Tipi', record.sensorType.displayNameTr),
                        (
                          'Taban Düzlemi',
                          'RANSAC + OLS (z = ${result.groundPlane.a.toStringAsFixed(3)}x + ${result.groundPlane.b.toStringAsFixed(3)}y + ${result.groundPlane.c.toStringAsFixed(3)})'
                        ),
                      ]),
                    ],
                  ),
                ),
              ],
            ),

            pw.Spacer(),

            // Onay / Sorumluluk Reddi Bloğu
            _buildDisclaimerAndSignatureBlock(
              scannedBy: record.scannedBy ?? '',
              checkedBy: record.checkedBy ?? '',
              dateStr: DateFormat('dd.MM.yyyy').format(record.capturedAt),
            ),
          ],
        ),
      ),
    );
  }

  /// Vektörel 2.5D DSM Plan Çizimi (PDF içine doğrudan yüksek çözünürlüklü çizim).
  static pw.Widget _vectorDsmPlanGraphic(
    VolumeResult result, {
    required bool colorByConfidence,
  }) {
    return pw.CustomPaint(
      size: const PdfPoint(220, 150),
      painter: (PdfGraphics canvas, PdfPoint size) {
        final worldW = result.cols * result.gridResolutionMeters;
        final worldH = result.rows * result.gridResolutionMeters;
        const pad = 12.0;
        final scaleX = (size.x - pad * 2) / (worldW > 0 ? worldW : 1.0);
        final scaleY = (size.y - pad * 2) / (worldH > 0 ? worldH : 1.0);
        final scale = scaleX < scaleY ? scaleX : scaleY;
        final ox = (size.x - worldW * scale) * 0.5;
        final oy = (size.y - worldH * scale) * 0.5;
        final cellSize = result.gridResolutionMeters * scale;

        for (final cell in result.cells) {
          if (!cell.insideToePolygon) continue;
          final cx = ox + (cell.centerX - result.originX) * scale;
          final cy = oy + (cell.centerY - result.originY) * scale;

          PdfColor fill;
          if (colorByConfidence) {
            fill = switch (cell.confidenceClass) {
              CellConfidenceClass.measured => PdfColors.green600,
              CellConfidenceClass.lessCertain => PdfColors.amber600,
              CellConfidenceClass.poorlySeen => PdfColors.red600,
              CellConfidenceClass.unmeasured => PdfColors.red300,
            };
          } else {
            final t = (cell.deltaH.abs() /
                    (result.maxHeightMeters > 0.05 ? result.maxHeightMeters : 1.0))
                .clamp(0.0, 1.0);
            fill = t < 0.35
                ? PdfColors.teal500
                : (t < 0.7 ? PdfColors.amber500 : PdfColors.deepOrange700);
          }

          canvas
            ..setFillColor(fill)
            ..drawRect(cx - cellSize * 0.5, cy - cellSize * 0.5, cellSize, cellSize)
            ..fillPath();

          // Taranmayan alanlar için kırmızı-beyaz çapraz tarama
          if (cell.confidenceClass == CellConfidenceClass.unmeasured) {
            canvas
              ..setStrokeColor(PdfColors.white)
              ..setLineWidth(0.5)
              ..moveTo(cx - cellSize * 0.5, cy - cellSize * 0.5)
              ..lineTo(cx + cellSize * 0.5, cy + cellSize * 0.5)
              ..moveTo(cx - cellSize * 0.5, cy + cellSize * 0.5)
              ..lineTo(cx + cellSize * 0.5, cy - cellSize * 0.5)
              ..strokePath();
          }
        }

        // Turuncu Etek Çizgisi
        if (result.toePolygon.length >= 3) {
          canvas
            ..setStrokeColor(PdfColors.orange800)
            ..setLineWidth(1.5);
          final f = result.toePolygon.first;
          canvas.moveTo(
            ox + (f.x - result.originX) * scale,
            oy + (f.y - result.originY) * scale,
          );
          for (var i = 1; i < result.toePolygon.length; i++) {
            final p = result.toePolygon[i];
            canvas.lineTo(
              ox + (p.x - result.originX) * scale,
              oy + (p.y - result.originY) * scale,
            );
          }
          canvas
            ..closePath()
            ..strokePath();
        }
      },
    );
  }

  static pw.Widget _buildHeader({
    required String title,
    required String subtitle,
    required String badgeText,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: PdfColors.blueGrey900,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '3DTARA · $title',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(
                    color: PdfColors.grey300,
                    fontSize: 8.5,
                  ),
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: pw.BoxDecoration(
              color: PdfColors.orange700,
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Text(
              badgeText,
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _metricBox(
    String label,
    String value,
    PdfColor color, {
    String? subText,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey300),
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey700,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 15,
                fontWeight: pw.FontWeight.bold,
                color: color,
              ),
            ),
            if (subText != null) ...[
              pw.SizedBox(height: 2),
              pw.Text(
                subText,
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static pw.Widget _kvBox(String title, List<(String, String)> rows) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(9),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title.toUpperCase(),
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.Divider(height: 8, color: PdfColors.grey300),
          ...rows.map(
            (r) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      r.$1,
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Flexible(
                    child: pw.Text(
                      r.$2,
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _visualCard({
    required String title,
    required pw.Widget child,
    double height = 165,
  }) {
    return pw.Container(
      height: height,
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey800,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Expanded(child: pw.Center(child: child)),
        ],
      ),
    );
  }

  static pw.Widget _buildDisclaimerAndSignatureBlock({
    required String scannedBy,
    required String checkedBy,
    required String dateStr,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'SORUMLULUK REDDİ VE ONAY',
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            _disclaimerTr,
            style: const pw.TextStyle(fontSize: 7.8, color: PdfColors.grey800),
          ),
          pw.SizedBox(height: 12),
          pw.Row(
            children: [
              _signatureField('Tarayan', scannedBy),
              pw.SizedBox(width: 16),
              _signatureField('Kontrol Eden', checkedBy),
              pw.SizedBox(width: 16),
              _signatureField('Tarih', dateStr),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _signatureField(String label, String value) {
    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            value.isEmpty ? ' ' : value,
            style: const pw.TextStyle(fontSize: 8.5),
          ),
          pw.Container(height: 0.7, color: PdfColors.grey700),
          pw.SizedBox(height: 2),
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
        ],
      ),
    );
  }
}
