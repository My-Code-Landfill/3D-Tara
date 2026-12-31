import 'package:csv/csv.dart';
import 'package:intl/intl.dart';

import '../../core/models/scan_record.dart';

/// Proje bazlı Excel uyumlu (UTF-8 BOM) CSV özet tablosu dışa aktarıcısı.
class CsvProjectExporter {
  static String exportProjectCsv({
    required ProjectJob project,
    required List<ScanRecord> scans,
  }) {
    final rows = <List<dynamic>>[
      [
        'Proje',
        'Müşteri',
        'Tarama Adı',
        'Tarih',
        'Tarama Modu',
        'Sensör',
        'Malzeme',
        'Yoğunluk (t/m³)',
        'Dolgu Hacmi (m³)',
        'Kazı Hacmi (m³)',
        'Birincil Hacim (m³)',
        'Belirsizlik (±m³)',
        'Tahmini Tonaj (t)',
        'Taban Alanı (m²)',
        'Uzunluk (m)',
        'Genişlik (m)',
        'Maks. Yükseklik (m)',
        '1 cm Zemin Etkisi (m³)',
        'Zemin RMSE (cm)',
        'Ölçülen (%)',
        'Taranmayan (%)',
        'Karar',
      ],
    ];

    for (final s in scans) {
      final r = s.result;
      if (r == null) continue;
      rows.add([
        project.name,
        project.clientName,
        s.title,
        DateFormat('yyyy-MM-dd HH:mm').format(s.capturedAt),
        s.mode.displayNameTr,
        s.sensorType.displayNameTr,
        s.material.nameTr,
        s.material.densityTonPerM3.toStringAsFixed(2),
        r.fillVolumeM3.toStringAsFixed(3),
        r.cutVolumeM3.toStringAsFixed(3),
        r.primaryVolumeM3.toStringAsFixed(3),
        r.confidence.volumeUncertaintyM3.toStringAsFixed(3),
        s.estimatedMetricTons.toStringAsFixed(2),
        r.footprintAreaM2.toStringAsFixed(2),
        r.lengthMeters.toStringAsFixed(2),
        r.widthMeters.toStringAsFixed(2),
        r.maxHeightMeters.toStringAsFixed(2),
        r.oneCmGroundErrorM3.toStringAsFixed(3),
        r.groundPlane.rmseCm.toStringAsFixed(2),
        r.confidence.measuredPercent.toStringAsFixed(1),
        r.confidence.unmeasuredPercent.toStringAsFixed(1),
        r.confidence.verdict.badgeTr,
      ]);
    }

    // Excel'de Türkçe karakterlerin doğru açılması için UTF-8 BOM eklenir.
    const utf8Bom = '\uFEFF';
    return utf8Bom + const ListToCsvConverter().convert(rows);
  }
}
