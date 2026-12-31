import 'scan_mode.dart';

/// Tarama güvenilirlik istatistikleri ve "Tahmin Yapmama" koruması çıktısı.
class ConfidenceStats {
  /// Etek içi hücrelerden yüksek kesinlikle ölçülenlerin yüzdesi (0..100).
  final double measuredPercent;

  /// Orta kesinlik yüzdesi (0..100).
  final double lessCertainPercent;

  /// Zayıf görülen yüzey yüzdesi (0..100).
  final double poorlySeenPercent;

  /// Hiç ışın düşmeyen / enterpole edilen taranmamış alan yüzdesi (0..100).
  final double unmeasuredPercent;

  /// Zemin halkası kapsama oranı (0..100).
  final double groundRingCoveragePercent;

  /// Düzlem uyum hatası RMSE (cm).
  final double groundFitRmseCm;

  /// Tahmini hacim belirsizlik aralığı (±ΔV, m³).
  final double volumeUncertaintyM3;

  /// Tarama kararı: İyi / Kullanılabilir / Yetersiz Veri.
  final ScanVerdict verdict;

  /// Kullanıcıya gösterilecek red veya dikkat nedenleri.
  final List<String> warningsTr;

  const ConfidenceStats({
    required this.measuredPercent,
    required this.lessCertainPercent,
    required this.poorlySeenPercent,
    required this.unmeasuredPercent,
    required this.groundRingCoveragePercent,
    required this.groundFitRmseCm,
    required this.volumeUncertaintyM3,
    required this.verdict,
    this.warningsTr = const [],
  });

  /// Güvenle ölçülen + orta kesinlik toplam yüzey oranı.
  double get reliablyCoveredPercent => measuredPercent + lessCertainPercent;

  Map<String, dynamic> toJson() => {
        'measuredPercent': measuredPercent,
        'lessCertainPercent': lessCertainPercent,
        'poorlySeenPercent': poorlySeenPercent,
        'unmeasuredPercent': unmeasuredPercent,
        'groundRingCoveragePercent': groundRingCoveragePercent,
        'groundFitRmseCm': groundFitRmseCm,
        'volumeUncertaintyM3': volumeUncertaintyM3,
        'verdict': verdict.name,
        'warningsTr': warningsTr,
      };

  factory ConfidenceStats.fromJson(Map<String, dynamic> json) =>
      ConfidenceStats(
        measuredPercent: (json['measuredPercent'] as num).toDouble(),
        lessCertainPercent: (json['lessCertainPercent'] as num).toDouble(),
        poorlySeenPercent: (json['poorlySeenPercent'] as num).toDouble(),
        unmeasuredPercent: (json['unmeasuredPercent'] as num).toDouble(),
        groundRingCoveragePercent:
            (json['groundRingCoveragePercent'] as num).toDouble(),
        groundFitRmseCm: (json['groundFitRmseCm'] as num).toDouble(),
        volumeUncertaintyM3: (json['volumeUncertaintyM3'] as num).toDouble(),
        verdict: ScanVerdict.values.byName(json['verdict'] as String),
        warningsTr: (json['warningsTr'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
      );
}
