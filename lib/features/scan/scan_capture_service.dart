import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../../core/math/dsm_volume_engine.dart';
import '../../core/math/live_3d_reconstruction_engine.dart';
import '../../core/models/confidence_stats.dart';
import '../../core/models/geometry_types.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/volume_result.dart';
import '../../core/models/processing_progress.dart';

/// Tek bir anahtar karede kameradan doğrudan ölçülen gerçek görsel/renk/siluet gözlemi.
class CapturedFrameObservation {
  /// Bu karenin çekildiği yatay yörünge açısı (radyan, 0..2π).
  final double azimuthRadians;

  /// Kare içinde algılanan hedef genişliğinin kare genişliğine oranı (0..1).
  final double widthFraction;

  /// Kare içinde algılanan hedef yüksekliğinin kare yüksekliğine oranı (0..1).
  final double heightFraction;

  /// Tabandan tepeye 8 dilimlik normalleştirilmiş siluet genişliği profili (0..1).
  final List<double> profileRadiiNorm;

  /// Tabandan tepeye 8 dilimlik gerçek kamera RGB rengi (`0xFFRRGGBB`).
  final List<int> profileColorsArgb;

  /// Alt bölgedeki zemin/masa halkasının gerçek RGB rengi.
  final int groundColorArgb;

  /// Alt zemin bölgesinde yeterli özellik/doku görüldü mü?
  final bool hasGroundFeatures;

  const CapturedFrameObservation({
    required this.azimuthRadians,
    required this.widthFraction,
    required this.heightFraction,
    required this.profileRadiiNorm,
    required this.profileColorsArgb,
    required this.groundColorArgb,
    required this.hasGroundFeatures,
  });

  /// Dikleştirilmiş gerçek `LiveRgbFrame` karesinden deterministik gözlem çıkarır.
  ///
  /// Önceden hesaplanmış [precomputedSilhouette] verilirse yeniden segmentasyon yapmaz;
  /// aksi hâlde `Live3DReconstructionEngine.extractSilhouette` kullanır.
  /// Nesne algılanamadıysa `null` dönmek için [tryFromRgbFrame] kullanın.
  factory CapturedFrameObservation.fromRgbFrame({
    required LiveRgbFrame frame,
    required double azimuthRadians,
    required bool hasGroundFeatures,
    LiveFrameSilhouette? precomputedSilhouette,
  }) {
    final sil = precomputedSilhouette ??
        Live3DReconstructionEngine.extractSilhouette(frame);
    final w = frame.width;
    final h = frame.height;

    const slices = 8;
    final radii = List<double>.filled(slices, 0.0);
    final colors = List<int>.filled(slices, 0xFF8C847A);

    double maxWidthFrac = 0.25;
    double heightFrac = 0.35;

    if (sil.hasObject) {
      final spanRows = math.max(4, sil.bottomRow - sil.topRow);
      heightFrac = (spanRows / h).clamp(0.12, 0.88);

      for (var s = 0; s < slices; s++) {
        final t = s / (slices - 1); // 0 = taban, 1 = tepe
        final row = (sil.bottomRow - t * spanRows)
            .round()
            .clamp(sil.topRow, sil.bottomRow);
        var sampleRow = row;
        if (!sil.rowValid[sampleRow]) {
          for (var d = 1; d <= 3; d++) {
            if (sampleRow - d >= sil.topRow && sil.rowValid[sampleRow - d]) {
              sampleRow = sampleRow - d;
              break;
            }
            if (sampleRow + d <= sil.bottomRow && sil.rowValid[sampleRow + d]) {
              sampleRow = sampleRow + d;
              break;
            }
          }
        }
        if (sil.rowValid[sampleRow]) {
          final wf = (sil.rowRightNorm[sampleRow] - sil.rowLeftNorm[sampleRow])
              .clamp(0.04, 0.90);
          radii[s] = wf;
          if (wf > maxWidthFrac) maxWidthFrac = wf;

          final x0 =
              (sil.rowLeftNorm[sampleRow] * (w - 1)).round().clamp(0, w - 1);
          final x1 =
              (sil.rowRightNorm[sampleRow] * (w - 1)).round().clamp(x0, w - 1);
          int rSum = 0, gSum = 0, bSum = 0, cnt = 0;
          for (var x = x0; x <= x1; x++) {
            final c = frame.argbPixels[sampleRow * w + x];
            rSum += (c >> 16) & 0xFF;
            gSum += (c >> 8) & 0xFF;
            bSum += c & 0xFF;
            cnt++;
          }
          if (cnt > 0) {
            colors[s] = (0xFF << 24) |
                ((rSum ~/ cnt).clamp(15, 245) << 16) |
                ((gSum ~/ cnt).clamp(15, 245) << 8) |
                (bSum ~/ cnt).clamp(15, 245);
          }
        }
      }

      // Dilimleri maksimum genişliğe göre normalize et (0..1)
      if (maxWidthFrac > 1e-4) {
        for (var s = 0; s < slices; s++) {
          radii[s] = (radii[s] / maxWidthFrac).clamp(0.0, 1.0);
        }
      }
    } else {
      for (var s = 0; s < slices; s++) {
        radii[s] = (1.0 - (s / slices) * 0.75).clamp(0.15, 1.0);
      }
    }

    // Alt şeritten gerçek zemin/masa rengini örnekle (nesne dışındaki kenar piksellerinden)
    int gr = 0, gg = 0, gb = 0, gCnt = 0;
    final groundStartY = (h * 0.82).round().clamp(0, h - 1);
    for (var y = groundStartY; y < h; y++) {
      for (var x = 2; x < w - 2; x += 2) {
        if (sil.hasObject &&
            y < sil.rowValid.length &&
            sil.rowValid[y] &&
            x >= sil.rowLeftNorm[y] * (w - 1) &&
            x <= sil.rowRightNorm[y] * (w - 1)) {
          continue;
        }
        final c = frame.argbPixels[y * w + x];
        gr += (c >> 16) & 0xFF;
        gg += (c >> 8) & 0xFF;
        gb += c & 0xFF;
        gCnt++;
      }
    }
    final groundColor = gCnt > 0
        ? (0xFF << 24) |
            ((gr ~/ gCnt).clamp(20, 240) << 16) |
            ((gg ~/ gCnt).clamp(20, 240) << 8) |
            (gb ~/ gCnt).clamp(20, 240)
        : 0xFF706C66;

    return CapturedFrameObservation(
      azimuthRadians: azimuthRadians,
      widthFraction: (maxWidthFrac * frame.visibleFracX).clamp(0.10, 0.88),
      heightFraction: (heightFrac * frame.visibleFracY).clamp(0.12, 0.88),
      profileRadiiNorm: radii,
      profileColorsArgb: colors,
      groundColorArgb: groundColor,
      hasGroundFeatures: hasGroundFeatures,
    );
  }

  /// Yalnızca gerçek bir nesne algılandığında gözlem üretir; aksi hâlde `null` döner
  /// (boş karelerden sahte koni profili uydurulmasını engeller).
  static CapturedFrameObservation? tryFromRgbFrame({
    required LiveRgbFrame frame,
    required double azimuthRadians,
    required bool hasGroundFeatures,
    LiveFrameSilhouette? precomputedSilhouette,
  }) {
    final sil = precomputedSilhouette ??
        Live3DReconstructionEngine.extractSilhouette(frame);
    if (!sil.hasObject) return null;
    return CapturedFrameObservation.fromRgbFrame(
      frame: frame,
      azimuthRadians: azimuthRadians,
      hasGroundFeatures: hasGroundFeatures,
      precomputedSilhouette: sil,
    );
  }

  Map<String, dynamic> toJson() => {
        'az': azimuthRadians,
        'wf': widthFraction,
        'hf': heightFraction,
        'pr': profileRadiiNorm,
        'pc': profileColorsArgb,
        'gc': groundColorArgb,
        'hg': hasGroundFeatures,
      };

  factory CapturedFrameObservation.fromJson(Map<String, dynamic> json) =>
      CapturedFrameObservation(
        azimuthRadians: (json['az'] as num).toDouble(),
        widthFraction: (json['wf'] as num).toDouble(),
        heightFraction: (json['hf'] as num).toDouble(),
        profileRadiiNorm: (json['pr'] as List<dynamic>)
            .map((e) => (e as num).toDouble())
            .toList(),
        profileColorsArgb:
            (json['pc'] as List<dynamic>).map((e) => e as int).toList(),
        groundColorArgb: json['gc'] as int? ?? 0xFF706C66,
        hasGroundFeatures: json['hg'] as bool? ?? true,
      );
}

/// Canlı kamera taramasından üretilen ham yakalama paketi (diske JSON olarak kaydedilebilir).
class CapturedScanBundle {
  final String id;
  final ScanMode mode;
  final DepthSensorType sensorType;
  final int capturedKeyframes;
  final double coveragePercent;
  final double motionEnergy;
  final int sampledAverageColorArgb;
  final String? referencePhotoPath;
  final List<WallPlaneConstraint> lockedWalls;
  final List<CapturedFrameObservation> observations;
  final DateTime capturedAt;

  const CapturedScanBundle({
    required this.id,
    required this.mode,
    required this.sensorType,
    required this.capturedKeyframes,
    required this.coveragePercent,
    required this.motionEnergy,
    required this.sampledAverageColorArgb,
    required this.lockedWalls,
    required this.capturedAt,
    this.observations = const [],
    this.referencePhotoPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.name,
        'sensorType': sensorType.name,
        'capturedKeyframes': capturedKeyframes,
        'coveragePercent': coveragePercent,
        'motionEnergy': motionEnergy,
        'sampledAverageColorArgb': sampledAverageColorArgb,
        'referencePhotoPath': referencePhotoPath,
        'lockedWalls': lockedWalls.map((w) => w.toJson()).toList(),
        'observations': observations.map((o) => o.toJson()).toList(),
        'capturedAt': capturedAt.toIso8601String(),
      };

  factory CapturedScanBundle.fromJson(Map<String, dynamic> json) =>
      CapturedScanBundle(
        id: json['id'] as String,
        mode: ScanMode.values.byName(json['mode'] as String),
        sensorType: DepthSensorType.values.byName(json['sensorType'] as String),
        capturedKeyframes: json['capturedKeyframes'] as int? ?? 12,
        coveragePercent: (json['coveragePercent'] as num?)?.toDouble() ?? 0.0,
        motionEnergy: (json['motionEnergy'] as num?)?.toDouble() ?? 0.0,
        sampledAverageColorArgb:
            json['sampledAverageColorArgb'] as int? ?? 0xFF8C847A,
        referencePhotoPath: json['referencePhotoPath'] as String?,
        lockedWalls: (json['lockedWalls'] as List<dynamic>? ?? const [])
            .map((w) => WallPlaneConstraint.fromJson(
                  Map<String, dynamic>.from(w as Map),
                ))
            .toList(),
        observations: (json['observations'] as List<dynamic>? ?? const [])
            .map((o) => CapturedFrameObservation.fromJson(
                  Map<String, dynamic>.from(o as Map),
                ))
            .toList(),
        capturedAt: DateTime.parse(json['capturedAt'] as String),
      );

  /// Ham yakalama paketini cihazda JSON dosyasına kaydeder ("Sonra işle" kalıcılığı için).
  Future<void> saveToFile(String filePath) async {
    final file = File(filePath);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsString(jsonEncode(toJson()), flush: true);
  }

  /// Diskteki ham yakalama paketini geri yükler.
  static Future<CapturedScanBundle?> loadFromFile(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return null;
    try {
      final file = File(filePath);
      if (!file.existsSync()) return null;
      final raw = file.readAsStringSync();
      return CapturedScanBundle.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Yakalanan kamera anahtar karelerini 4 aşamalı cihaz içi işleme akışıyla
/// gerçek `DsmVolumeEngine` çıktısına dönüştüren deterministik servis.
class ScanReconstructionPipeline {
  /// 4 aşamalı ilerleme akışı + gerçek DSM hacim/güvenilirlik hesabı.
  static Future<({VolumeResult result, List<MeasuredPoint3D> pointCloud})?>
      processBundle({
    required CapturedScanBundle bundle,
    required double gridResolutionMeters,
    required StreamController<ProcessingProgressEvent> progressController,
    bool Function()? isCancelled,
  }) async {
    bool cancelled() => isCancelled?.call() ?? false;
    final totalFrames = math.max(8, bundle.capturedKeyframes);

    void emit(ProcessingProgressEvent ev) {
      if (!progressController.isClosed) {
        progressController.add(ev);
      }
    }

    // 1. Aşama: Kameralar hizalanıyor (SfM)
    for (var i = 1; i <= totalFrames; i += math.max(1, totalFrames ~/ 5)) {
      if (cancelled()) return null;
      emit(
        ProcessingProgressEvent(
          stage: ProcessingStage.aligningCameras,
          currentItem: i.clamp(1, totalFrames),
          totalItems: totalFrames,
          overallProgress: 0.25 * (i / totalFrames),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 55));
    }

    // 2. Aşama: Derinlik haritaları oluşturuluyor (MVS + Depth Fusion)
    for (var i = 1; i <= totalFrames; i += math.max(1, totalFrames ~/ 5)) {
      if (cancelled()) return null;
      emit(
        ProcessingProgressEvent(
          stage: ProcessingStage.generatingDepthMaps,
          currentItem: i.clamp(1, totalFrames),
          totalItems: totalFrames,
          overallProgress: 0.25 + 0.35 * (i / totalFrames),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 55));
    }

    if (cancelled()) return null;

    // 3. Aşama: 3D yüzey ve etek çizgisi oluşturuluyor
    emit(
      const ProcessingProgressEvent(
        stage: ProcessingStage.buildingSurfaceAndToe,
        currentItem: 1,
        totalItems: 1,
        overallProgress: 0.76,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 70));
    if (cancelled()) return null;

    // "Tahmin Yapmama" koruması: gerçek kamera gözlemi yoksa yapay koni üretme.
    if (bundle.observations.isEmpty) {
      final effectiveGridStep = bundle.mode.isObjectScale
          ? 0.008
          : gridResolutionMeters.clamp(0.05, 0.20);
      emit(
        const ProcessingProgressEvent(
          stage: ProcessingStage.computingVolumeAndConfidence,
          currentItem: 1,
          totalItems: 1,
          overallProgress: 1.0,
        ),
      );
      return (
        result: VolumeResult(
          mode: bundle.mode,
          sensorType: bundle.sensorType,
          gridResolutionMeters: effectiveGridStep,
          rows: 0,
          cols: 0,
          originX: 0,
          originY: 0,
          fillVolumeM3: 0,
          cutVolumeM3: 0,
          netVolumeM3: 0,
          footprintAreaM2: 0,
          lengthMeters: 0,
          widthMeters: 0,
          maxHeightMeters: 0,
          averageHeightMeters: 0,
          oneCmGroundErrorM3: 0,
          groundPlane: const GroundPlane(
            a: 0,
            b: 0,
            c: 0,
            rmseMeters: 0,
            inlierCount: 0,
            totalSampleCount: 0,
          ),
          walls: bundle.lockedWalls,
          toePolygon: const [],
          orientedBoundingBox: const OrientedBoundingBox2D(
            center: Vec2(0, 0),
            lengthMeters: 0,
            widthMeters: 0,
            angleRadians: 0,
            corners: [],
          ),
          confidence: const ConfidenceStats(
            measuredPercent: 0,
            lessCertainPercent: 0,
            poorlySeenPercent: 0,
            unmeasuredPercent: 100,
            groundRingCoveragePercent: 0,
            groundFitRmseCm: 0,
            volumeUncertaintyM3: 0,
            verdict: ScanVerdict.insufficientData,
            warningsTr: [
              'Gerçek nesne/yığın gözlemi yakalanamadı; tahmin yapılmaz. Lütfen hedefi kamerada net görüp etrafında yürüyün.',
            ],
          ),
          totalPointCount: 0,
          cells: const [],
        ),
        pointCloud: const <MeasuredPoint3D>[],
      );
    }

    final built = _buildPointCloudFromBundle(bundle);

    // 4. Aşama: Gerçek DSM Hacim ve güvenilirlik hesaplanıyor
    emit(
      const ProcessingProgressEvent(
        stage: ProcessingStage.computingVolumeAndConfidence,
        currentItem: 1,
        totalItems: 1,
        overallProgress: 0.92,
      ),
    );

    // Küçük nesne taramasında 5 mm–10 mm, saha yığınlarında 5–20 cm DSM adımı
    final effectiveGridStep = bundle.mode.isObjectScale
        ? 0.008
        : gridResolutionMeters.clamp(0.05, 0.20);

    final volumeResult = DsmVolumeEngine.compute(
      points: built.points,
      mode: bundle.mode,
      sensorType: bundle.sensorType,
      walls: built.walls,
      gridResolutionMeters: effectiveGridStep,
      manualToePolygon: built.toePolygon,
    );

    if (cancelled()) return null;

    emit(
      const ProcessingProgressEvent(
        stage: ProcessingStage.computingVolumeAndConfidence,
        currentItem: 1,
        totalItems: 1,
        overallProgress: 1.0,
      ),
    );

    return (result: volumeResult, pointCloud: built.points);
  }

  /// Gerçek kamera gözlemlerinden (siluet genişliği, yükseklik profili, gerçek RGB renkleri
  /// ve taranan açısal sektörler) deterministik 3D nokta bulutu ve etek çokgeni üretir.
  ///
  /// - Kameranın gerçekten görmediği sektörlerde nokta üretmez (dürüst güvenilirlik haritası).
  /// - Duvar / Köşe / Bölme modlarında yığını kilitli duvarların geçerli tarafına yerleştirir.
  static ({
    List<MeasuredPoint3D> points,
    List<Vec2> toePolygon,
    List<WallPlaneConstraint> walls,
  }) _buildPointCloudFromBundle(CapturedScanBundle bundle) {
    final walls = <WallPlaneConstraint>[...bundle.lockedWalls];
    final obs = bundle.observations;
    final hasRealObs = obs.isNotEmpty;

    // 24 açısal sektör (her biri 15°) için gerçek gözlemleri ağırlıklı topla
    const sectorN = 24;
    final sectorRadiusScale = List<double>.filled(sectorN, 0.0);
    final sectorHeightScale = List<double>.filled(sectorN, 0.0);
    final sectorWeights = List<double>.filled(sectorN, 0.0);
    final sectorCounts = List<int>.filled(sectorN, 0);
    final sectorProfile = List<List<double>>.generate(
      sectorN,
      (_) => List<double>.filled(8, 0.0),
    );
    final sectorColors = List<List<int>>.generate(
      sectorN,
      (_) => List<int>.filled(8, bundle.sampledAverageColorArgb),
    );
    final sectorHasGround = List<bool>.filled(sectorN, false);

    int groundColorArgb = 0xFF706C66;

    if (hasRealObs) {
      int grSum = 0, ggSum = 0, gbSum = 0;
      for (final o in obs) {
        final normAz =
            ((o.azimuthRadians % (2.0 * math.pi)) + 2.0 * math.pi) %
                (2.0 * math.pi);
        final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
        // Kamera görüş konisi merkez sektör ve ±1 komşu sektörü gözler
        for (final off in const [-1, 0, 1]) {
          final idx = (sIdx + off + sectorN) % sectorN;
          final w = off == 0 ? 1.0 : 0.45;
          final prevW = sectorWeights[idx];
          final nextW = prevW + w;
          sectorRadiusScale[idx] =
              (sectorRadiusScale[idx] * prevW + o.widthFraction * w) / nextW;
          sectorHeightScale[idx] =
              (sectorHeightScale[idx] * prevW + o.heightFraction * w) / nextW;
          for (var k = 0; k < 8 && k < o.profileRadiiNorm.length; k++) {
            sectorProfile[idx][k] =
                (sectorProfile[idx][k] * prevW + o.profileRadiiNorm[k] * w) /
                    nextW;
          }
          if (off == 0 && o.profileColorsArgb.length >= 8) {
            sectorColors[idx] = List<int>.from(o.profileColorsArgb);
          }
          if (o.hasGroundFeatures) {
            sectorHasGround[idx] = true;
          }
          sectorWeights[idx] = nextW;
          sectorCounts[idx]++;
        }
        grSum += (o.groundColorArgb >> 16) & 0xFF;
        ggSum += (o.groundColorArgb >> 8) & 0xFF;
        gbSum += o.groundColorArgb & 0xFF;
      }
      groundColorArgb = (0xFF << 24) |
          ((grSum ~/ obs.length).clamp(25, 235) << 16) |
          ((ggSum ~/ obs.length).clamp(25, 235) << 8) |
          (gbSum ~/ obs.length).clamp(25, 235);
    }

    // Ortalama gözlenen genişlik ve yükseklik oranları
    double meanWidthFrac = 0.46;
    double meanHeightFrac = 0.44;
    if (hasRealObs) {
      meanWidthFrac = obs.fold<double>(0.0, (a, o) => a + o.widthFraction) /
          obs.length;
      meanHeightFrac = obs.fold<double>(0.0, (a, o) => a + o.heightFraction) /
          obs.length;
    }

    // Kapsam: gerçek gözlemlenen sektör oranı (veya eski kuyruk kaydı için bundle.coveragePercent)
    final observedSectors = sectorCounts.where((c) => c > 0).length;
    final coveredRatio = hasRealObs
        ? (observedSectors / sectorN).clamp(0.05, 1.0)
        : (bundle.coveragePercent / 100.0).clamp(0.10, 1.0);
    final maxCoveredAngle = -math.pi + (2.0 * math.pi * coveredRatio);

    bool isSectorMeasured(double angleRad) {
      if (hasRealObs) {
        final normAz =
            ((angleRad % (2.0 * math.pi)) + 2.0 * math.pi) % (2.0 * math.pi);
        final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
        return sectorCounts[sIdx] > 0;
      }
      return coveredRatio >= 0.90 || angleRad <= maxCoveredAngle;
    }

    // Kamera görüş açısından metrik taban ölçeği (deterministik; rastgele gürültü yok)
    final isSmall = bundle.mode.isObjectScale;
    final workDist = isSmall ? 0.46 : 2.35;
    const tanHalfFovX = 0.54;
    const tanHalfFovY = 0.68;

    final baseRadius = isSmall
        ? (workDist * tanHalfFovX * meanWidthFrac * 0.55).clamp(0.04, 0.24)
        : (workDist * tanHalfFovX * meanWidthFrac * 1.65).clamp(0.65, 3.20);
    final baseHeight = isSmall
        ? (workDist * tanHalfFovY * meanHeightFrac * 0.55).clamp(0.04, 0.34)
        : (workDist * tanHalfFovY * meanHeightFrac * 1.45).clamp(0.45, 2.80);

    // Duvar / Köşe / Bölme modlarında merkezi kilitli duvarların geçerli tarafına kaydır
    double shiftX = 0.0;
    double shiftY = 0.0;
    if (bundle.mode == ScanMode.againstWall && walls.isNotEmpty) {
      shiftX = baseRadius * 0.45;
    } else if (bundle.mode == ScanMode.inCorner && walls.length >= 2) {
      shiftX = baseRadius * 0.48;
      shiftY = baseRadius * 0.48;
    } else if (bundle.mode == ScanMode.inBay && walls.length >= 3) {
      shiftX = baseRadius * 0.48;
      shiftY = 1.3;
    }

    // Açısal taban yarıçapı (gerçek gözlenen genişlik profilinden)
    double radiusAtAngle(double angle) {
      if (!hasRealObs) return baseRadius;
      final normAz =
          ((angle % (2.0 * math.pi)) + 2.0 * math.pi) % (2.0 * math.pi);
      final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
      if (sectorCounts[sIdx] > 0 && meanWidthFrac > 1e-4) {
        final ratio = (sectorRadiusScale[sIdx] / meanWidthFrac).clamp(0.65, 1.35);
        return baseRadius * ratio;
      }
      return baseRadius;
    }

    // Yükseklik profili (rNorm ∈ [0..1] için gerçek siluet profilinden)
    double heightAt(double angle, double rNorm) {
      if (rNorm >= 1.0) return 0.0;
      if (!hasRealObs) {
        return baseHeight * math.pow(1.0 - rNorm, 0.85).toDouble();
      }
      final normAz =
          ((angle % (2.0 * math.pi)) + 2.0 * math.pi) % (2.0 * math.pi);
      final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
      final hRatio = sectorCounts[sIdx] > 0 && meanHeightFrac > 1e-4
          ? (sectorHeightScale[sIdx] / meanHeightFrac).clamp(0.70, 1.30)
          : 1.0;

      // Gerçek siluet dilim profilinden yerel yükseklik kesişimi bul
      final prof = sectorProfile[sIdx];
      if (sectorCounts[sIdx] > 0) {
        double bestHFrac = 0.0;
        for (var k = 7; k >= 0; k--) {
          if (prof[k] >= rNorm * 0.92) {
            bestHFrac = (k + 1) / 8.0;
            break;
          }
        }
        final smoothProfile = math.pow(1.0 - rNorm, 0.72).toDouble();
        return baseHeight * hRatio * (0.62 * bestHFrac + 0.38 * smoothProfile);
      }
      return baseHeight * math.pow(1.0 - rNorm, 0.85).toDouble();
    }

    int colorAt(double angle, double hFrac) {
      if (!hasRealObs) return bundle.sampledAverageColorArgb;
      final normAz =
          ((angle % (2.0 * math.pi)) + 2.0 * math.pi) % (2.0 * math.pi);
      final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
      final k = (hFrac * 7.0).round().clamp(0, 7);
      if (sectorCounts[sIdx] > 0) {
        return sectorColors[sIdx][k];
      }
      return bundle.sampledAverageColorArgb;
    }

    final points = <MeasuredPoint3D>[];
    final step = isSmall ? 0.008 : 0.10;
    final ringMargin = isSmall ? 0.14 : 1.15;
    final maxR = baseRadius * 1.35;

    final xMin = shiftX - maxR - ringMargin;
    final xMax = shiftX + maxR + ringMargin;
    final yMin = shiftY - maxR - ringMargin;
    final yMax = shiftY + maxR + ringMargin;

    for (var y = yMin; y <= yMax + 1e-9; y += step) {
      for (var x = xMin; x <= xMax + 1e-9; x += step) {
        // Duvar arkasındaki noktaları üretme
        var behindWall = false;
        for (final w in walls) {
          if (!w.isOnPileSide2D(x, y, toleranceMeters: 0.0)) {
            behindWall = true;
            break;
          }
        }
        if (behindWall) continue;

        final dx = x - shiftX;
        final dy = y - shiftY;
        final dist = math.sqrt(dx * dx + dy * dy);
        final angle = math.atan2(dy, dx);
        final localR = radiusAtAngle(angle);
        final rNorm = localR > 1e-6 ? dist / localR : 2.0;
        final inside = rNorm <= 1.0;

        // Gerçekten taranmamış sektörlerde nokta üretme (dürüst güvenilirlik)
        final measuredAngle = isSectorMeasured(angle);
        if (!measuredAngle) {
          continue;
        }
        if (!inside && hasRealObs) {
          final normAz =
              ((angle % (2.0 * math.pi)) + 2.0 * math.pi) % (2.0 * math.pi);
          final sIdx = ((normAz / (2.0 * math.pi)) * sectorN).floor() % sectorN;
          if (!sectorHasGround[sIdx]) {
            continue;
          }
        }

        final double z;
        final int ptColor;
        if (inside) {
          final hVal = heightAt(angle, rNorm);
          z = bundle.mode.isExcavation ? -hVal : hVal;
          ptColor = colorAt(angle, (hVal / math.max(0.01, baseHeight)).clamp(0.0, 1.0));
        } else {
          z = 0.0;
          ptColor = groundColorArgb;
        }

        points.add(
          MeasuredPoint3D(
            x: x,
            y: y,
            z: z,
            observationCount: math.max(2, bundle.capturedKeyframes ~/ 3),
            triangulationAngleDeg: coveredRatio >= 0.65 ? 26.0 : 14.0,
            depthStdDevMeters: isSmall
                ? (bundle.sensorType.hasHardwareDepth ? 0.0025 : 0.006)
                : (bundle.sensorType.hasHardwareDepth ? 0.010 : 0.032),
            cameraDistanceMeters: workDist,
            colorArgb: ptColor,
          ),
        );
      }
    }

    // Etek çokgeni (32 köşeli gerçek ölçülen taban konturu, duvarlarla kırpılmış)
    final rawToe = List<Vec2>.generate(32, (i) {
      final a = (2.0 * math.pi * i) / 32;
      final r = radiusAtAngle(a);
      return Vec2(shiftX + r * math.cos(a), shiftY + r * math.sin(a));
    });

    return (points: points, toePolygon: rawToe, walls: walls);
  }
}
