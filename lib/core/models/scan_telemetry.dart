import 'geometry_types.dart';

/// Mini harita açısal sektör kapsam durumu.
enum SectorCoverageState {
  /// Henüz taranmadı / zayıf kapsam (Kırmızı).
  poor,

  /// Yığın görüldü ancak etek zemini eksik (Turuncu).
  missingToeGround,

  /// İyi tarandı (Yeşil).
  good,
}

/// Canlı tarama rehberlik aşaması (mini harita alt etiketi).
enum GuidanceWalkPhase {
  startWalking,
  keepWalking,
  almostDone,
  ready;

  String get labelTr => switch (this) {
        GuidanceWalkPhase.startWalking => 'YÜRÜMEYE BAŞLA',
        GuidanceWalkPhase.keepWalking => 'YÜRÜMEYE DEVAM ET',
        GuidanceWalkPhase.almostDone => 'NEREDEYSE TAMAMLANDI',
        GuidanceWalkPhase.ready => 'HAZIR',
      };
}

/// Canlı tarama telemetrisi ve 2D mini harita durumu.
class LiveScanTelemetry {
  final bool groundDetected;
  final List<WallPlaneConstraint> lockedWalls;

  /// Kullanıcının anlık 2D konumu ve bakış açısı (radyan).
  final Vec2 userPosition2D;
  final double userHeadingRadians;

  /// Başlangıç noktası (sarı bayrak simgesi).
  final Vec2? startFlagPosition2D;

  /// Yığın tahmini merkezi (mini harita ölçekleme için).
  final Vec2 pileCenter2D;
  final double estimatedPileRadiusMeters;

  /// 24 açısal sektör için kapsam durumu.
  final List<SectorCoverageState> sectorCoverage;

  /// Ekranda çizilecek canlı seyrek nokta bulutu (normalleştirilmiş ekran koordinatı [0..1]).
  final List<Vec2> sparseFeatureOverlay;

  /// Yakalanan anahtar kare (keyframe) sayısı ve hedef mesafe bilgisi.
  final int capturedKeyframes;
  final double distanceToPileMeters;
  final double overallCoveragePercent;
  final GuidanceWalkPhase walkPhase;
  final String? liveWarningBannerTr;

  const LiveScanTelemetry({
    required this.groundDetected,
    required this.lockedWalls,
    required this.userPosition2D,
    required this.userHeadingRadians,
    required this.startFlagPosition2D,
    required this.pileCenter2D,
    required this.estimatedPileRadiusMeters,
    required this.sectorCoverage,
    required this.sparseFeatureOverlay,
    required this.capturedKeyframes,
    required this.distanceToPileMeters,
    required this.overallCoveragePercent,
    required this.walkPhase,
    this.liveWarningBannerTr,
  });
}
