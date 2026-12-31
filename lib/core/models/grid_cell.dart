/// DSM hücresinin 4 sınıflı ölçüm güvenilirliği.
enum CellConfidenceClass {
  /// Yeşil: Yüksek kesinlik (LiDAR <= 1.5 cm, fotogrametri <= 5 cm).
  measured,

  /// Sarı/Turuncu: Orta kesinlik (LiDAR 1.5–3 cm, fotogrametri 5–30 cm).
  lessCertain,

  /// Kırmızı: Düşük kesinlik (LiDAR > 3 cm, fotogrametri > 30 cm).
  poorlySeen,

  /// Kırmızı-Beyaz Çapraz Tarama: Işın düşmedi, çevreden enterpole edildi.
  unmeasured;

  String get labelTr => switch (this) {
        CellConfidenceClass.measured => 'Ölçüldü',
        CellConfidenceClass.lessCertain => 'Daha Az Kesin',
        CellConfidenceClass.poorlySeen => 'Zayıf Görüldü',
        CellConfidenceClass.unmeasured => 'Taranmadı (Tahmini)',
      };
}

/// 2.5D Dijital Yüzey Modeli (DSM) tek bir ızgara hücresi (varsayılan 10 cm x 10 cm).
class GridCell {
  final int row;
  final int col;
  final double centerX;
  final double centerY;

  /// Yüzey kotu z_surface(i, j) (metre).
  final double surfaceZ;

  /// Referans taban düzlemi kotu z_base(i, j) (metre).
  final double baseZ;

  /// Yükseklik farkı Δh = z_surface - z_base (metre).
  final double deltaH;

  /// Hücre yükseklik belirsizliği 1-sigma (metre).
  final double heightUncertaintyMeters;

  /// Güvenilirlik sınıfı.
  final CellConfidenceClass confidenceClass;

  /// Hücre etek çokgeni (toe polygon) içinde mi?
  final bool insideToePolygon;

  /// Hücreye düşen gözlem noktası sayısı.
  final int sampleCount;

  /// Enterpole mi edildi (görünmeyen tavan/taban/duvar arkası)?
  final bool isInterpolated;

  /// Ortalama RGB renk (fotoğraf görünümü için).
  final int? colorArgb;

  const GridCell({
    required this.row,
    required this.col,
    required this.centerX,
    required this.centerY,
    required this.surfaceZ,
    required this.baseZ,
    required this.deltaH,
    required this.heightUncertaintyMeters,
    required this.confidenceClass,
    required this.insideToePolygon,
    required this.sampleCount,
    this.isInterpolated = false,
    this.colorArgb,
  });

  Map<String, dynamic> toJson() => {
        'row': row,
        'col': col,
        'centerX': centerX,
        'centerY': centerY,
        'surfaceZ': surfaceZ,
        'baseZ': baseZ,
        'deltaH': deltaH,
        'heightUncertaintyMeters': heightUncertaintyMeters,
        'confidenceClass': confidenceClass.name,
        'insideToePolygon': insideToePolygon,
        'sampleCount': sampleCount,
        'isInterpolated': isInterpolated,
        'colorArgb': colorArgb,
      };

  factory GridCell.fromJson(Map<String, dynamic> json) => GridCell(
        row: json['row'] as int,
        col: json['col'] as int,
        centerX: (json['centerX'] as num).toDouble(),
        centerY: (json['centerY'] as num).toDouble(),
        surfaceZ: (json['surfaceZ'] as num).toDouble(),
        baseZ: (json['baseZ'] as num).toDouble(),
        deltaH: (json['deltaH'] as num).toDouble(),
        heightUncertaintyMeters:
            (json['heightUncertaintyMeters'] as num).toDouble(),
        confidenceClass:
            CellConfidenceClass.values.byName(json['confidenceClass'] as String),
        insideToePolygon: json['insideToePolygon'] as bool,
        sampleCount: json['sampleCount'] as int,
        isInterpolated: json['isInterpolated'] as bool? ?? false,
        colorArgb: json['colorArgb'] as int?,
      );
}
