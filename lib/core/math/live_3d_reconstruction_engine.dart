import 'dart:math' as math;
import 'dart:typed_data';

import '../models/confidence_stats.dart';
import '../models/geometry_types.dart';
import '../models/grid_cell.dart';
import '../models/live_mesh_3d.dart';
import '../models/scan_mode.dart';
import '../models/volume_result.dart';
import 'geometry_utils.dart';
import 'object_segmentation_engine.dart';

/// Kamera akışından örneklenen dik (upright) küçük RGB + parlaklık karesi.
class LiveRgbFrame {
  final int width;
  final int height;

  /// Her piksel için `0xFFRRGGBB` formatında renk (`width * height`).
  final Uint32List argbPixels;

  /// Her piksel için parlaklık `0..255` (`width * height`).
  final Uint8List luma;

  /// `BoxFit.cover` görünür kırpma oranı (1.0 = tam sensör görüş açısı).
  final double visibleFracX;
  final double visibleFracY;

  const LiveRgbFrame({
    required this.width,
    required this.height,
    required this.argbPixels,
    required this.luma,
    this.visibleFracX = 1.0,
    this.visibleFracY = 1.0,
  });

  /// `FittedBox(fit: BoxFit.cover)` ile çizilen `CameraPreview` için görünür normalleştirilmiş
  /// kamera dikdörtgenini (`[0..1]`) hesaplar. Bu sayede algılanan nesne konturu ve
  /// dokunarak seçme koordinatı ekrandaki canlı görüntüyle birebir çakışır.
  static ({double minX, double maxX, double minY, double maxY})
      computeCoverCrop({
    required double camWidth,
    required double camHeight,
    required double viewWidth,
    required double viewHeight,
  }) {
    if (camWidth <= 0 || camHeight <= 0 || viewWidth <= 0 || viewHeight <= 0) {
      return (minX: 0.0, maxX: 1.0, minY: 0.0, maxY: 1.0);
    }
    final camAspect = camWidth / camHeight;
    final viewAspect = viewWidth / viewHeight;
    if ((camAspect - viewAspect).abs() < 1e-4) {
      return (minX: 0.0, maxX: 1.0, minY: 0.0, maxY: 1.0);
    }
    if (camAspect > viewAspect) {
      final frac = (viewAspect / camAspect).clamp(0.1, 1.0);
      final pad = (1.0 - frac) * 0.5;
      return (minX: pad, maxX: 1.0 - pad, minY: 0.0, maxY: 1.0);
    } else {
      final frac = (camAspect / viewAspect).clamp(0.1, 1.0);
      final pad = (1.0 - frac) * 0.5;
      return (minX: 0.0, maxX: 1.0, minY: pad, maxY: 1.0 - pad);
    }
  }

  /// Android `YUV420_888` / NV21 düzlemlerinden 2x2 kutu-ortalamalı (anti-aliased) gerçek RGB
  /// kare örnekler, görünür `BoxFit.cover` penceresine kırpar ve sensör yönüne göre dikleştirir.
  factory LiveRgbFrame.fromYuv420Planes({
    required int srcWidth,
    required int srcHeight,
    required Uint8List yBytes,
    required int yRowStride,
    required Uint8List uBytes,
    required Uint8List vBytes,
    required int uvRowStride,
    required int uvPixelStride,
    int? vRowStride,
    int? vPixelStride,
    int sensorOrientationDegrees = 90,
    int targetWidth = 64,
    int targetHeight = 80,
    double cropMinX = 0.0,
    double cropMaxX = 1.0,
    double cropMinY = 0.0,
    double cropMaxY = 1.0,
  }) {
    final argb = Uint32List(targetWidth * targetHeight);
    final lumaOut = Uint8List(targetWidth * targetHeight);
    final rot = ((sensorOrientationDegrees % 360) + 360) % 360;
    final actualVRowStride = vRowStride ?? uvRowStride;
    final actualVPixStride = vPixelStride ?? uvPixelStride;

    final cMinX = cropMinX.clamp(0.0, 0.9);
    final cMaxX = cropMaxX.clamp(cMinX + 0.1, 1.0);
    final cMinY = cropMinY.clamp(0.0, 0.9);
    final cMaxY = cropMaxY.clamp(cMinY + 0.1, 1.0);
    final spanX = cMaxX - cMinX;
    final spanY = cMaxY - cMinY;

    // 2x2 alt-örnekleme yarı adımı (sensör beneklenmesini ve renk gürültüsünü temizler)
    final useBox2x2 = srcWidth >= targetWidth * 2 && srcHeight >= targetHeight * 2;
    final halfStepX = useBox2x2 ? (spanX / targetWidth) * 0.25 : 0.0;
    final halfStepY = useBox2x2 ? (spanY / targetHeight) * 0.25 : 0.0;

    (int, int, int, int) sampleAt(double nx, double ny) {
      final double sxNorm;
      final double syNorm;
      switch (rot) {
        case 90:
          sxNorm = ny;
          syNorm = 1.0 - nx;
          break;
        case 180:
          sxNorm = 1.0 - nx;
          syNorm = 1.0 - ny;
          break;
        case 270:
          sxNorm = 1.0 - ny;
          syNorm = nx;
          break;
        default:
          sxNorm = nx;
          syNorm = ny;
      }

      final sx = (sxNorm * (srcWidth - 1)).round().clamp(0, srcWidth - 1);
      final sy = (syNorm * (srcHeight - 1)).round().clamp(0, srcHeight - 1);

      final yIdx = sy * yRowStride + sx;
      final yVal = yIdx >= 0 && yIdx < yBytes.length ? yBytes[yIdx] : 128;

      final uvX = sx >> 1;
      final uvY = sy >> 1;
      final uIdx = uvY * uvRowStride + uvX * uvPixelStride;
      final vIdx = uvY * actualVRowStride + uvX * actualVPixStride;
      final uVal = uIdx >= 0 && uIdx < uBytes.length ? uBytes[uIdx] : 128;
      final vVal = vIdx >= 0 && vIdx < vBytes.length ? vBytes[vIdx] : 128;

      final c = yVal - 16;
      final d = uVal - 128;
      final e = vVal - 128;
      final r = ((298 * c + 409 * e + 128) >> 8).clamp(0, 255);
      final g = ((298 * c - 100 * d - 208 * e + 128) >> 8).clamp(0, 255);
      final b = ((298 * c + 516 * d + 128) >> 8).clamp(0, 255);
      return (r, g, b, yVal);
    }

    for (var dy = 0; dy < targetHeight; dy++) {
      final nyCenter = cMinY + ((dy + 0.5) / targetHeight) * spanY;
      for (var dx = 0; dx < targetWidth; dx++) {
        final nxCenter = cMinX + ((dx + 0.5) / targetWidth) * spanX;
        final int r, g, b, yv;
        if (useBox2x2) {
          final s0 = sampleAt(nxCenter - halfStepX, nyCenter - halfStepY);
          final s1 = sampleAt(nxCenter + halfStepX, nyCenter - halfStepY);
          final s2 = sampleAt(nxCenter - halfStepX, nyCenter + halfStepY);
          final s3 = sampleAt(nxCenter + halfStepX, nyCenter + halfStepY);
          r = (s0.$1 + s1.$1 + s2.$1 + s3.$1) >> 2;
          g = (s0.$2 + s1.$2 + s2.$2 + s3.$2) >> 2;
          b = (s0.$3 + s1.$3 + s2.$3 + s3.$3) >> 2;
          yv = (s0.$4 + s1.$4 + s2.$4 + s3.$4) >> 2;
        } else {
          final s0 = sampleAt(nxCenter, nyCenter);
          r = s0.$1;
          g = s0.$2;
          b = s0.$3;
          yv = s0.$4;
        }

        final outIdx = dy * targetWidth + dx;
        argb[outIdx] = (0xFF << 24) | (r << 16) | (g << 8) | b;
        lumaOut[outIdx] = yv;
      }
    }

    return LiveRgbFrame(
      width: targetWidth,
      height: targetHeight,
      argbPixels: argb,
      luma: lumaOut,
      visibleFracX: spanX,
      visibleFracY: spanY,
    );
  }

  /// iOS `BGRA8888` tek düzlemden 2x2 kutu-ortalamalı gerçek RGB kare örnekler.
  factory LiveRgbFrame.fromBgra8888({
    required int srcWidth,
    required int srcHeight,
    required Uint8List bytes,
    required int bytesPerRow,
    int targetWidth = 64,
    int targetHeight = 80,
    double cropMinX = 0.0,
    double cropMaxX = 1.0,
    double cropMinY = 0.0,
    double cropMaxY = 1.0,
  }) {
    final argb = Uint32List(targetWidth * targetHeight);
    final lumaOut = Uint8List(targetWidth * targetHeight);

    final cMinX = cropMinX.clamp(0.0, 0.9);
    final cMaxX = cropMaxX.clamp(cMinX + 0.1, 1.0);
    final cMinY = cropMinY.clamp(0.0, 0.9);
    final cMaxY = cropMaxY.clamp(cMinY + 0.1, 1.0);
    final spanX = cMaxX - cMinX;
    final spanY = cMaxY - cMinY;
    final useBox2x2 = srcWidth >= targetWidth * 2 && srcHeight >= targetHeight * 2;
    final halfStepX = useBox2x2 ? (spanX / targetWidth) * 0.25 : 0.0;
    final halfStepY = useBox2x2 ? (spanY / targetHeight) * 0.25 : 0.0;

    (int, int, int) sampleAt(double nx, double ny) {
      final sx = (nx * (srcWidth - 1)).round().clamp(0, srcWidth - 1);
      final sy = (ny * (srcHeight - 1)).round().clamp(0, srcHeight - 1);
      final idx = sy * bytesPerRow + sx * 4;
      if (idx < 0 || idx + 3 >= bytes.length) return (128, 128, 128);
      return (bytes[idx + 2], bytes[idx + 1], bytes[idx]);
    }

    for (var dy = 0; dy < targetHeight; dy++) {
      final ny = cMinY + ((dy + 0.5) / targetHeight) * spanY;
      for (var dx = 0; dx < targetWidth; dx++) {
        final nx = cMinX + ((dx + 0.5) / targetWidth) * spanX;
        final int r, g, b;
        if (useBox2x2) {
          final s0 = sampleAt(nx - halfStepX, ny - halfStepY);
          final s1 = sampleAt(nx + halfStepX, ny - halfStepY);
          final s2 = sampleAt(nx - halfStepX, ny + halfStepY);
          final s3 = sampleAt(nx + halfStepX, ny + halfStepY);
          r = (s0.$1 + s1.$1 + s2.$1 + s3.$1) >> 2;
          g = (s0.$2 + s1.$2 + s2.$2 + s3.$2) >> 2;
          b = (s0.$3 + s1.$3 + s2.$3 + s3.$3) >> 2;
        } else {
          final s0 = sampleAt(nx, ny);
          r = s0.$1;
          g = s0.$2;
          b = s0.$3;
        }
        final outIdx = dy * targetWidth + dx;
        argb[outIdx] = (0xFF << 24) | (r << 16) | (g << 8) | b;
        lumaOut[outIdx] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
      }
    }

    return LiveRgbFrame(
      width: targetWidth,
      height: targetHeight,
      argbPixels: argb,
      luma: lumaOut,
      visibleFracX: spanX,
      visibleFracY: spanY,
    );
  }
}

/// Anlık canlı 3B tarama metrikleri ve 360° kapsam özeti.
class LiveScanMetrics {
  final double volumeM3;
  final double surfaceAreaM2;
  final double lengthMeters;
  final double widthMeters;
  final double heightMeters;
  final double coveragePercent;
  final int capturedFrames;
  final int vertexCount;
  final int triangleCount;
  final double currentAzimuthRadians;
  final List<bool> sectorObserved;
  final ScanVerdict verdict;
  final double foregroundRatio;
  final bool cameraStationary;
  final ObjectDetectionState detectionState;
  final double objectConfidence;
  final double lockProgress;
  final bool trackingLost;

  const LiveScanMetrics({
    required this.volumeM3,
    required this.surfaceAreaM2,
    required this.lengthMeters,
    required this.widthMeters,
    required this.heightMeters,
    required this.coveragePercent,
    required this.capturedFrames,
    required this.vertexCount,
    required this.triangleCount,
    required this.currentAzimuthRadians,
    required this.sectorObserved,
    required this.verdict,
    required this.foregroundRatio,
    this.cameraStationary = false,
    this.detectionState = ObjectDetectionState.searching,
    this.objectConfidence = 0.0,
    this.lockProgress = 0.0,
    this.trackingLost = false,
  });

  double get volumeLiters => volumeM3 * 1000.0;
  double get volumeCm3 => volumeM3 * 1e6;
  double get surfaceAreaCm2 => surfaceAreaM2 * 1e4;
}

/// Canlı kamera görüntüsü üzerinde gerçek zamanlı gösterilecek 2B siluet/kafes özeti.
class LiveFrameSilhouette {
  final List<double> rowLeftNorm;
  final List<double> rowRightNorm;
  final List<bool> rowValid;
  final int topRow;
  final int bottomRow;
  final double foregroundRatio;
  final double confidence;
  final double centerXNorm;
  final double centerYNorm;

  const LiveFrameSilhouette({
    required this.rowLeftNorm,
    required this.rowRightNorm,
    required this.rowValid,
    required this.topRow,
    required this.bottomRow,
    required this.foregroundRatio,
    this.confidence = 1.0,
    this.centerXNorm = 0.5,
    this.centerYNorm = 0.5,
  });

  bool get hasObject =>
      bottomRow > topRow + 3 && foregroundRatio >= 0.02 && confidence >= 0.25;
}

/// Canlı kare işleme çıktısı.
class LiveReconstructionSnapshot {
  final LiveMesh3D mesh;
  final LiveScanMetrics metrics;
  final LiveFrameSilhouette silhouette;
  final ObjectDetectionResult? detection;

  const LiveReconstructionSnapshot({
    required this.mesh,
    required this.metrics,
    required this.silhouette,
    this.detection,
  });
}

/// Gerçek Zamanlı Çok-Açılı 3B Görsel Kabuk + Fotometrik Kabartma & RGB Doku Füzyon Motoru.
///
/// - %100 cihaz üzerinde ve deterministiktir (bulut yok).
/// - İki aşamalı çalışma düzenini destekler:
///   1) **Önce Nesne Algılama & Kilitleme (`detectFrame` / `ObjectDetectionTracker`):**
///      Algısal CIE-Lab segmentasyonu, gölge bastırma ve 2B bağlantılı bileşen analizi ile
///      hedef nesnenin rengini ve sınır kutusunu kararlı biçimde kilitler.
///   2) **Takipli 3B Füzyon (`processFrame`):**
///      Kilitli nesneyi kareler arasında izler, DC-sıfırlanmış çok-bantlı optik akışla
///      (otomatik pozlama titreşimine bağışık!) gerçek yörünge açısını günceller,
///      asimetrik sol/sağ görsel kabuk oyması (visual hull carving) + gerçek RGB doku
///      kaynaştırmasıyla 3B ağı örer.
class Live3DReconstructionEngine {
  static const int angularSegments = 36;
  static const int heightRings = 24;
  static const int sectorCount = 24;

  /// Varsayılan kamera-nesne çalışma mesafesi (metre).
  final double workingDistanceMeters;

  /// Yatay görüş alanı yarım tanjantı (tipik mobil arka kamera ~56° yatay FOV).
  final double tanHalfFovX;

  /// Dikey görüş alanı yarım tanjantı (~70° dikey portre FOV).
  final double tanHalfFovY;

  /// İki aşamalı nesne algılama ve takip motoru.
  final ObjectDetectionTracker _tracker;

  // 360° × H radyal yüzey alanı ve ağırlıkları
  final List<Float64List> _radii;
  final List<Float64List> _radiusWeights;

  // Köşe RGB renk akümülatörleri (gerçek kamera piksellerinden kaynaştırılır)
  final List<Float64List> _colorR;
  final List<Float64List> _colorG;
  final List<Float64List> _colorB;
  final List<Float64List> _colorWeights;

  // Taban halkası (kaide/masa desteği) rengi
  double _baseColorR = 148.0;
  double _baseColorG = 145.0;
  double _baseColorB = 140.0;
  double _baseColorWeight = 0.0;

  double _estimatedHeightMeters = 0.22;
  double _heightWeight = 0.0;
  double _currentAzimuthRad = 0.0;
  int _orbitSign = 1;
  bool _cameraStationary = false;
  int _capturedFrames = 0;

  final List<bool> _sectorObserved = List<bool>.filled(sectorCount, false);
  List<Float64List>? _prevBandProfiles;
  LiveFrameSilhouette? _lastSilhouette;
  ObjectDetectionResult? _lastDetection;

  Live3DReconstructionEngine({
    this.workingDistanceMeters = 0.48,
    this.tanHalfFovX = 0.52,
    this.tanHalfFovY = 0.68,
    int requiredLockFrames = 4,
  })  : _tracker = ObjectDetectionTracker(
          requiredStableFrames: requiredLockFrames,
        ),
        _radii = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ),
        _radiusWeights = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ),
        _colorR = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ),
        _colorG = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ),
        _colorB = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ),
        _colorWeights = List<Float64List>.generate(
          heightRings,
          (_) => Float64List(angularSegments),
        ) {
    reset();
  }

  ObjectDetectionTracker get tracker => _tracker;
  bool get isObjectLocked => _tracker.isLocked;
  ObjectDetectionState get detectionState => _tracker.state;
  ObjectDetectionResult? get lastDetection => _lastDetection;

  /// Kullanıcı ekranda bir nesneye dokunduğunda algılama odağını oraya taşır.
  void setFocusPoint(double nx, double ny, {bool relock = true}) {
    _tracker.setFocusPoint(nx, ny, relock: relock);
  }

  /// Yalnızca nesne kilidini sıfırlar (mevcut 3B modeli korur veya yeni algılama başlatır).
  void resetObjectLock() {
    _tracker.reset();
    _lastDetection = null;
  }

  /// Tüm 3B hacim alanını ve nesne kilidini temizler.
  void reset({bool keepObjectLock = false}) {
    for (var k = 0; k < heightRings; k++) {
      for (var j = 0; j < angularSegments; j++) {
        _radii[k][j] = 0.0;
        _radiusWeights[k][j] = 0.0;
        _colorR[k][j] = 0.0;
        _colorG[k][j] = 0.0;
        _colorB[k][j] = 0.0;
        _colorWeights[k][j] = 0.0;
      }
    }
    _baseColorR = 148.0;
    _baseColorG = 145.0;
    _baseColorB = 140.0;
    _baseColorWeight = 0.0;
    _estimatedHeightMeters = 0.22;
    _heightWeight = 0.0;
    _currentAzimuthRad = 0.0;
    _orbitSign = 1;
    _cameraStationary = false;
    _capturedFrames = 0;
    _prevBandProfiles = null;
    _lastSilhouette = null;
    if (!keepObjectLock) {
      _tracker.reset();
      _lastDetection = null;
    }
    for (var i = 0; i < sectorCount; i++) {
      _sectorObserved[i] = false;
    }
  }

  int get capturedFrames => _capturedFrames;
  double get currentAzimuthRadians => _currentAzimuthRad;

  double get coveragePercent {
    final observed = _sectorObserved.where((v) => v).length;
    return (observed / sectorCount) * 100.0;
  }

  /// Aşama 1: Tarama başlamadan önce nesneyi canlı algılar, kararlılığını ölçer ve kilitler.
  /// 3B hacim alanına hiçbir veri yazmaz.
  LiveReconstructionSnapshot detectOnlyFrame(LiveRgbFrame frame) {
    final detection = _tracker.update(frame);
    _lastDetection = detection;
    _lastSilhouette = detection.silhouette;
    // Optik akış referansını hazırla ki tarama başladığı anda ilk hareket temiz yakalansın
    _prevBandProfiles = extractZeroMeanBands(frame);
    return buildSnapshot();
  }

  /// Aşama 2: Yeni bir canlı kamera karesini işler:
  /// 1) Kilitli nesne görünüm modeliyle algısal CIE-Lab segmentasyonu + takip yapar.
  /// 2) `requireObjectLock` açıksa ve nesne henüz kilitlenmediyse 3B füzyonu bekletir.
  /// 3) DC-sıfırlanmış çok-bantlı optik akışla yörünge açısını günceller.
  /// 4) Asimetrik sol/sağ görsel kabuk oyması + fotometrik kabartma + gerçek RGB kaynaştırır.
  LiveReconstructionSnapshot processFrame(
    LiveRgbFrame frame, {
    double? explicitAzimuthRadians,
    bool requireObjectLock = false,
  }) {
    final detection = _tracker.update(frame);
    _lastDetection = detection;
    final silhouette = detection.silhouette;
    _lastSilhouette = silhouette;

    // İki aşamalı modda nesne kilitlenmeden 3B işleme başlamaz!
    if (requireObjectLock && !_tracker.isLocked) {
      _prevBandProfiles = extractZeroMeanBands(frame);
      return buildSnapshot();
    }

    // Nesne kadrajda değilse veya takip kaybedildiyse 3B ağı arka planla kirletme!
    if (!silhouette.hasObject ||
        detection.state == ObjectDetectionState.trackingLost) {
      _cameraStationary = false;
      _prevBandProfiles = extractZeroMeanBands(frame);
      return buildSnapshot();
    }

    // 1. Kamera yörünge açısını yalnızca GERÇEK yapısal hareket algılandığında ilerlet
    var hasNewAngle = true;
    if (explicitAzimuthRadians != null) {
      _currentAzimuthRad = explicitAzimuthRadians;
      _cameraStationary = false;
    } else {
      final motion = _estimateAzimuthDelta(frame);
      if (_capturedFrames == 0) {
        _cameraStationary = false;
      } else if (motion.hasMotion) {
        _currentAzimuthRad += motion.deltaRad;
        _cameraStationary = false;
      } else {
        _cameraStationary = true;
        hasNewAngle = false;
      }
    }

    // 2. Güvenilir nesne siluetini 3B hacim alanına kaynaştır
    _fuseFrameIntoVolume(
      frame,
      silhouette,
      _currentAzimuthRad,
      weightScale: hasNewAngle ? 1.0 : 0.20,
    );

    if (hasNewAngle || _capturedFrames == 0) {
      _capturedFrames++;

      final normAngle =
          ((_currentAzimuthRad % (2.0 * math.pi)) + 2.0 * math.pi) %
              (2.0 * math.pi);
      final centerSector =
          ((normAngle / (2.0 * math.pi)) * sectorCount).floor() % sectorCount;
      _sectorObserved[centerSector] = true;
      if (_capturedFrames > 1) {
        _sectorObserved[(centerSector + 1) % sectorCount] = true;
        _sectorObserved[(centerSector - 1 + sectorCount) % sectorCount] = true;
      }
    }

    return buildSnapshot();
  }

  /// Mevcut birikmiş 3B alandan kapalı `LiveMesh3D` ve canlı metrikleri üretir.
  LiveReconstructionSnapshot buildSnapshot() {
    final mesh = buildMesh();
    final bounds = mesh.computeBounds();
    final vol = mesh.computeVolumeM3();
    final area = mesh.computeSurfaceAreaM2();
    final cov = coveragePercent;

    final ScanVerdict verdict;
    if (_capturedFrames < 3 || cov < 35.0 || mesh.isEmpty) {
      verdict = ScanVerdict.insufficientData;
    } else if (cov >= 75.0 && _capturedFrames >= 10) {
      verdict = ScanVerdict.goodScan;
    } else {
      verdict = ScanVerdict.usableScan;
    }

    final det = _lastDetection;
    final metrics = LiveScanMetrics(
      volumeM3: vol,
      surfaceAreaM2: area,
      lengthMeters: math.max(bounds.sizeX, bounds.sizeY),
      widthMeters: math.min(bounds.sizeX, bounds.sizeY),
      heightMeters: bounds.sizeZ,
      coveragePercent: cov,
      capturedFrames: _capturedFrames,
      vertexCount: mesh.vertexCount,
      triangleCount: mesh.triangleCount,
      currentAzimuthRadians: _currentAzimuthRad,
      sectorObserved: List<bool>.unmodifiable(_sectorObserved),
      verdict: verdict,
      foregroundRatio: _lastSilhouette?.foregroundRatio ?? 0.0,
      cameraStationary: _cameraStationary,
      detectionState: det?.state ?? _tracker.state,
      objectConfidence: det?.confidence ?? 0.0,
      lockProgress: det?.lockProgress ?? 0.0,
      trackingLost: det?.state == ObjectDetectionState.trackingLost,
    );

    final sil = _lastSilhouette ??
        const LiveFrameSilhouette(
          rowLeftNorm: [],
          rowRightNorm: [],
          rowValid: [],
          topRow: 0,
          bottomRow: 0,
          foregroundRatio: 0.0,
          confidence: 0.0,
        );

    return LiveReconstructionSnapshot(
      mesh: mesh,
      metrics: metrics,
      silhouette: sil,
      detection: det,
    );
  }

  /// Algısal CIE-Lab + gölge bastırma + çok-prototipli arka plan + GrabCut-lite MRF +
  /// 2B bağlantılı bileşen analizi ile gerçek ön plan nesne silueti çıkarır.
  /// (Boş masa / düz duvarda asla sahte oval uydurmaz!)
  static LiveFrameSilhouette extractSilhouette(
    LiveRgbFrame frame, {
    Vec2 focusPoint = const Vec2(0.5, 0.52),
    LockedObjectModel? lockedModel,
  }) {
    return ObjectSegmentationEngine.segmentFrame(
      frame,
      focusPoint: focusPoint,
      lockedModel: lockedModel,
    ).silhouette;
  }

  /// 3 yatay banttan ortalama-çıkarılmış (DC-sıfırlanmış) parlaklık profilleri çıkarır.
  /// Otomatik pozlama (AE) parlaklık dalgalanmalarına tamamen bağışıktır!
  static List<Float64List> extractZeroMeanBands(LiveRgbFrame frame) {
    final w = frame.width;
    final h = frame.height;
    const bandBounds = [
      (0.18, 0.38),
      (0.38, 0.62),
      (0.62, 0.82),
    ];

    final bands = <Float64List>[];
    for (final (y0Frac, y1Frac) in bandBounds) {
      final yStart = (h * y0Frac).round().clamp(0, h - 1);
      final yEnd = (h * y1Frac).round().clamp(yStart + 1, h);
      final rows = math.max(1, yEnd - yStart);
      final prof = Float64List(w);
      double totalMean = 0.0;
      for (var x = 0; x < w; x++) {
        double sum = 0.0;
        for (var y = yStart; y < yEnd; y++) {
          sum += frame.luma[y * w + x];
        }
        final v = sum / rows;
        prof[x] = v;
        totalMean += v;
      }
      totalMean /= math.max(1, w);
      // DC ofseti (ortalama parlaklığı) çıkar -> otomatik pozlama değişimi 0 hata üretir
      for (var x = 0; x < w; x++) {
        prof[x] -= totalMean;
      }
      bands.add(prof);
    }
    return bands;
  }

  /// İki ardışık kare arasında DC-sıfırlanmış 3-bantlı yatay çapraz-korelasyonla
  /// alt-piksel hassasiyetinde gerçek yörünge açı artışını ($\Delta\phi$) kestirir.
  ///
  /// - Sabit kamerada otomatik pozlama / parlaklık değişimi `hasMotion: false` döner!
  /// - Yalnızca gerçek yapısal yatay kayma veya belirgin şekil değişiminde açı ilerletir.
  ({bool hasMotion, double deltaRad}) _estimateAzimuthDelta(
    LiveRgbFrame frame,
  ) {
    final w = frame.width;
    final bands = extractZeroMeanBands(frame);
    final prev = _prevBandProfiles;

    if (prev == null || prev.length != bands.length || prev.first.length != w) {
      _prevBandProfiles = bands;
      return (hasMotion: true, deltaRad: 0.0);
    }

    const maxShift = 6;
    if (w <= maxShift * 2 + 4) {
      return (hasMotion: false, deltaRad: 0.0);
    }

    final errors = Float64List(maxShift * 2 + 1);
    int bestShift = 0;
    double bestError = double.infinity;
    double zeroError = 0.0;

    for (var shift = -maxShift; shift <= maxShift; shift++) {
      double err = 0.0;
      int cnt = 0;
      for (var b = 0; b < bands.length; b++) {
        final curP = bands[b];
        final prevP = prev[b];
        for (var x = maxShift; x < w - maxShift; x++) {
          err += (curP[x] - prevP[x + shift]).abs();
          cnt++;
        }
      }
      final avgErr = err / math.max(1, cnt);
      errors[shift + maxShift] = avgErr;
      if (shift == 0) zeroError = avgErr;
      if (avgErr < bestError) {
        bestError = avgErr;
        bestShift = shift;
      }
    }

    // Alt-piksel parabolik iyileştirme
    double refinedShift = bestShift.toDouble();
    final idx = bestShift + maxShift;
    if (idx > 0 && idx < errors.length - 1) {
      final eL = errors[idx - 1];
      final eC = errors[idx];
      final eR = errors[idx + 1];
      final denom = eL - 2.0 * eC + eR;
      if (denom.abs() > 1e-6) {
        final sub = (0.5 * (eL - eR) / denom).clamp(-0.5, 0.5);
        refinedShift = bestShift + sub;
      }
    }

    final gain = zeroError - bestError;
    final normStructDiff = zeroError / 255.0;

    // Gerçek hareket testi:
    // 1) Anlamlı yatay kayma var VE bu kayma 0-kayma hatasını gerçekten azaltıyor (gürültü değil),
    // 2) VEYA nesnenin görünümü/perspektifi belirgin biçimde değişti (DC-çıkarılmış yapısal fark >= %4.2).
    final hasShiftMotion = bestShift.abs() >= 1 && gain >= 0.85;
    final hasPerspectiveChange = normStructDiff >= 0.042;
    if (!hasShiftMotion && !hasPerspectiveChange) {
      return (hasMotion: false, deltaRad: 0.0);
    }
    _prevBandProfiles = bands;

    if (bestShift.abs() >= 2 && gain >= 1.2) {
      _orbitSign = bestShift < 0 ? -1 : 1;
    }

    // Genişliğe bağımsız açısal adım (64 piksel genişlikte 1 piksel kayma ≈ 0.045 rad)
    final shiftFrac = refinedShift.abs() / math.max(16, w);
    final step = (shiftFrac * 2.8 + normStructDiff * 0.85).clamp(0.045, 0.28);
    return (hasMotion: true, deltaRad: _orbitSign * step);
  }

  /// Çıkarılan asimetrik silueti ve gerçek kamera RGB piksellerini 360° × H hacmine kaynaştırır.
  ///
  /// Gerçek Görsel Kabuk (Shape-from-Silhouette) geometrisi:
  /// - Kameranın `φ` açısında gördüğü siluetin SAĞ kenarı `θ = φ + π/2` yarıçapını,
  ///   SOL kenarı ise `θ = φ - π/2` yarıçapını doğrudan ölçer (asimetrik kulp/çıkıntılar korunur!).
  /// - Tüm açılarda görsel kabuk oyma kısıtı (`r(θ) * |sin(θ - φ)| <= sideRadius`) uygulanarak
  ///   kutu/prizma gibi dar-geniş nesnelerin gerçek köşeli şekli oyulur.
  /// - Ön yüze (`cos(θ - φ) > 0`) yüksek keskinlikte gerçek kamera RGB dokusu yazılır.
  void _fuseFrameIntoVolume(
    LiveRgbFrame frame,
    LiveFrameSilhouette sil,
    double viewAzimuthRad, {
    double weightScale = 1.0,
  }) {
    final w = frame.width;
    final h = frame.height;
    final spanRows = math.max(4, sil.bottomRow - sil.topRow);

    // Görünür kırpma oranını hesaba katan gerçek kamera FOV metrik ölçeği
    final effTanY = tanHalfFovY * frame.visibleFracY;
    final effTanX = tanHalfFovX * frame.visibleFracX;

    final heightFraction = (spanRows / h).clamp(0.10, 0.90);
    final frameEstHeight =
        (2.0 * workingDistanceMeters * effTanY * heightFraction * 0.54)
            .clamp(0.05, 0.80);

    _estimatedHeightMeters =
        (_estimatedHeightMeters * _heightWeight + frameEstHeight * weightScale) /
            (_heightWeight + weightScale);
    _heightWeight = math.min(24.0, _heightWeight + weightScale);

    final fullWidthMeters = 2.0 * workingDistanceMeters * effTanX * 0.58;
    final objCenterX = sil.centerXNorm.clamp(0.18, 0.82);

    // Her yükseklik halkası k (0 = taban, heightRings-1 = tepe) için siluet ve RGB kaynaştır
    for (var k = 0; k < heightRings; k++) {
      final fracFromBottom = k / (heightRings - 1);
      final imgY = (sil.bottomRow - fracFromBottom * spanRows)
          .round()
          .clamp(sil.topRow, sil.bottomRow);

      var sampleY = imgY;
      if (!sil.rowValid[sampleY]) {
        for (var d = 1; d <= 3; d++) {
          if (sampleY - d >= sil.topRow && sil.rowValid[sampleY - d]) {
            sampleY = sampleY - d;
            break;
          }
          if (sampleY + d <= sil.bottomRow && sil.rowValid[sampleY + d]) {
            sampleY = sampleY + d;
            break;
          }
        }
      }
      if (!sil.rowValid[sampleY]) continue;

      final leftN = sil.rowLeftNorm[sampleY];
      final rightN = sil.rowRightNorm[sampleY];
      final sliceWidthNorm = (rightN - leftN).clamp(0.03, 0.90);

      // Asimetrik sol ve sağ yarı-genişlik (kulp/burun/eğik gövde şeklini korur!)
      final halfSymR = (sliceWidthNorm * 0.5 * fullWidthMeters).clamp(0.010, 0.30);
      final rawLeftR = ((objCenterX - leftN).clamp(0.012, 0.55)) * fullWidthMeters;
      final rawRightR = ((rightN - objCenterX).clamp(0.012, 0.55)) * fullWidthMeters;
      // Aşırı merkez kaymasına karşı yumuşak kararlılık (75% gerçek asimetri + 25% simetrik yarı-genişlik)
      final leftRadius = (rawLeftR * 0.75 + halfSymR * 0.25).clamp(0.010, 0.30);
      final rightRadius = (rawRightR * 0.75 + halfSymR * 0.25).clamp(0.010, 0.30);

      // Ortalama parlaklık (fotometrik mikro kabartma için)
      final xLeft = (leftN * (w - 1)).round().clamp(1, w - 2);
      final xRight = (rightN * (w - 1)).round().clamp(xLeft + 1, w - 2);
      double rowMeanLuma = 0.0;
      for (var x = xLeft; x <= xRight; x++) {
        rowMeanLuma += frame.luma[sampleY * w + x];
      }
      rowMeanLuma /= math.max(1, xRight - xLeft + 1);

      for (var j = 0; j < angularSegments; j++) {
        final theta = (2.0 * math.pi * j) / angularSegments;
        final relAngle = _wrapPi(theta - viewAzimuthRad);
        final cosRel = math.cos(relAngle);
        final sinRel = math.sin(relAngle);
        final absSin = sinRel.abs();

        // Bu açının denk geldiği siluet kenarı (sinRel >= 0: sağ kenar, sinRel < 0: sol kenar)
        final sideRadius = sinRel >= 0 ? rightRadius : leftRadius;

        // 1. Gerçek siluet kontur gözlemi: |sinRel| ≈ 1 (teğet yan kenarlar, ±90°)
        final limbWeight = math.pow(absSin, 3).toDouble();

        // 2. Görsel kabuk (Visual Hull) oyma üst sınırı:
        // Kamera projeksiyonunda r(theta) * |sin(theta - phi)| <= sideRadius olmalıdır!
        final hullUpperBound = absSin > 0.32
            ? (sideRadius / absSin).clamp(0.010, 0.34)
            : (halfSymR * 1.35);

        final prevRW = _radiusWeights[k][j];
        if (prevRW <= 1e-6) {
          // İlk karede başlangıç şekli (henüz görülmemiş eksenlerde simetrik ön kestirim)
          _radii[k][j] =
              (limbWeight > 0.35 ? sideRadius : halfSymR).clamp(0.010, 0.30);
          _radiusWeights[k][j] = (0.12 + 0.88 * limbWeight) * weightScale;
        } else {
          // Önce görsel kabuk üst sınırıyla fazla dışa taşmayı nazikçe oy
          var currentR = _radii[k][j];
          if (absSin > 0.42 && currentR > hullUpperBound * 1.05) {
            final carveAlpha = (0.45 * absSin * weightScale).clamp(0.10, 0.65);
            currentR = currentR * (1.0 - carveAlpha) + hullUpperBound * carveAlpha;
          }

          // Teğet kontur açılarında (|relAngle| ≈ π/2) kesin yarıçap güncellemesi
          if (limbWeight > 0.18) {
            final radW = limbWeight * 1.15 * weightScale;
            final blended =
                (currentR * prevRW + sideRadius * radW) / (prevRW + radW);
            _radii[k][j] = blended.clamp(0.010, 0.30);
            _radiusWeights[k][j] = math.min(20.0, prevRW + radW);
          } else {
            _radii[k][j] = currentR.clamp(0.010, 0.30);
          }
        }

        // 3. Ön yüz (cosRel > 0.06): gerçek kamera RGB dokusu + ince fotometrik mikro kabartma
        if (cosRel > 0.06) {
          final uNorm = (0.5 + 0.5 * sinRel).clamp(0.0, 1.0);
          final pxX =
              (xLeft + uNorm * (xRight - xLeft)).round().clamp(0, w - 1);
          final c = frame.argbPixels[sampleY * w + pxX];
          final rVal = (c >> 16) & 0xFF;
          final gVal = (c >> 8) & 0xFF;
          final bVal = c & 0xFF;
          final pixLuma = frame.luma[sampleY * w + pxX];

          // Mikro yüzey kabartması (yalnızca hafif doku derinliği; ana şekli bozmaz)
          final reliefDelta =
              ((pixLuma - rowMeanLuma) / 255.0) * halfSymR * 0.07;
          if (_radiusWeights[k][j] < 3.0) {
            _radii[k][j] = (_radii[k][j] + reliefDelta * 0.25).clamp(0.010, 0.30);
          }

          final colW = cosRel * cosRel * weightScale;
          final prevCW = _colorWeights[k][j];
          _colorR[k][j] =
              (_colorR[k][j] * prevCW + rVal * colW) / (prevCW + colW);
          _colorG[k][j] =
              (_colorG[k][j] * prevCW + gVal * colW) / (prevCW + colW);
          _colorB[k][j] =
              (_colorB[k][j] * prevCW + bVal * colW) / (prevCW + colW);
          _colorWeights[k][j] = math.min(18.0, prevCW + colW);
        }
      }

      // En alt 2 halkadan taban kaidesinin ortalama rengini örnekle
      if (k <= 1) {
        final midX = ((xLeft + xRight) ~/ 2).clamp(0, w - 1);
        final bc = frame.argbPixels[sampleY * w + midX];
        _baseColorR = (_baseColorR * _baseColorWeight +
                ((bc >> 16) & 0xFF) * weightScale) /
            (_baseColorWeight + weightScale);
        _baseColorG = (_baseColorG * _baseColorWeight +
                ((bc >> 8) & 0xFF) * weightScale) /
            (_baseColorWeight + weightScale);
        _baseColorB = (_baseColorB * _baseColorWeight +
                (bc & 0xFF) * weightScale) /
            (_baseColorWeight + weightScale);
        _baseColorWeight = math.min(20.0, _baseColorWeight + weightScale);
      }
    }
  }

  /// Mevcut silindirik-radyal yüzey alanından kapalı, pürüzsüzleştirilmiş `LiveMesh3D` üretir.
  LiveMesh3D buildMesh() {
    if (_capturedFrames == 0) {
      return const LiveMesh3D(
        positions: [],
        colorsArgb: [],
        indices: [],
        coveragePercent: 0.0,
        capturedFrames: 0,
      );
    }

    final smoothR = List<Float64List>.generate(
      heightRings,
      (k) => Float64List(angularSegments),
    );

    final ringFallback = Float64List(heightRings);
    for (var k = 0; k < heightRings; k++) {
      double sum = 0;
      int cnt = 0;
      for (var j = 0; j < angularSegments; j++) {
        if (_radiusWeights[k][j] > 0) {
          sum += _radii[k][j];
          cnt++;
        }
      }
      ringFallback[k] = cnt > 0 ? (sum / cnt) : 0.04;
    }

    for (var k = 0; k < heightRings; k++) {
      for (var j = 0; j < angularSegments; j++) {
        final prevJ = (j - 1 + angularSegments) % angularSegments;
        final nextJ = (j + 1) % angularSegments;
        final prevK = math.max(0, k - 1);
        final nextK = math.min(heightRings - 1, k + 1);

        double valAt(int rk, int rj) =>
            _radiusWeights[rk][rj] > 0 ? _radii[rk][rj] : ringFallback[rk];

        // Hafif 5-nokta Laplacian yumuşatma (köşe hatlarını korurken pürüzsüz kil yüzeyi verir)
        var r = (valAt(k, j) * 5.0 +
                valAt(k, prevJ) +
                valAt(k, nextJ) +
                valAt(prevK, j) +
                valAt(nextK, j)) /
            9.0;

        if (k == heightRings - 1) {
          r *= 0.55;
        }
        smoothR[k][j] = math.max(0.008, r);
      }
    }

    const sideVertCount = heightRings * angularSegments;
    const bottomCenterIdx = sideVertCount;
    const topCenterIdx = sideVertCount + 1;
    const totalVerts = sideVertCount + 2;

    final positions = List<double>.filled(totalVerts * 3, 0.0);
    final colors = List<int>.filled(totalVerts, 0xFF9C9892);

    double avgR = 0, avgG = 0, avgB = 0;
    int colSamples = 0;
    for (var k = 0; k < heightRings; k++) {
      for (var j = 0; j < angularSegments; j++) {
        if (_colorWeights[k][j] > 0.01) {
          avgR += _colorR[k][j];
          avgG += _colorG[k][j];
          avgB += _colorB[k][j];
          colSamples++;
        }
      }
    }
    if (colSamples > 0) {
      avgR /= colSamples;
      avgG /= colSamples;
      avgB /= colSamples;
    } else {
      avgR = 162;
      avgG = 148;
      avgB = 138;
    }

    for (var k = 0; k < heightRings; k++) {
      final z = (k / (heightRings - 1)) * _estimatedHeightMeters;
      for (var j = 0; j < angularSegments; j++) {
        final theta = (2.0 * math.pi * j) / angularSegments;
        final r = smoothR[k][j];
        final vIdx = k * angularSegments + j;
        positions[vIdx * 3] = r * math.cos(theta);
        positions[vIdx * 3 + 1] = r * math.sin(theta);
        positions[vIdx * 3 + 2] = z;

        final int rr, gg, bb;
        if (_colorWeights[k][j] > 0.01) {
          rr = _colorR[k][j].round().clamp(18, 248);
          gg = _colorG[k][j].round().clamp(18, 248);
          bb = _colorB[k][j].round().clamp(18, 248);
        } else {
          final nearest = _nearestObservedColor(k, j, avgR, avgG, avgB);
          rr = nearest.$1;
          gg = nearest.$2;
          bb = nearest.$3;
        }
        colors[vIdx] = (0xFF << 24) | (rr << 16) | (gg << 8) | bb;
      }
    }

    positions[bottomCenterIdx * 3] = 0.0;
    positions[bottomCenterIdx * 3 + 1] = 0.0;
    positions[bottomCenterIdx * 3 + 2] = 0.0;
    colors[bottomCenterIdx] = (0xFF << 24) |
        (_baseColorR.round().clamp(20, 240) << 16) |
        (_baseColorG.round().clamp(20, 240) << 8) |
        _baseColorB.round().clamp(20, 240);

    positions[topCenterIdx * 3] = 0.0;
    positions[topCenterIdx * 3 + 1] = 0.0;
    positions[topCenterIdx * 3 + 2] = _estimatedHeightMeters * 1.02;
    double topR = 0, topG = 0, topB = 0;
    for (var j = 0; j < angularSegments; j++) {
      final c = colors[(heightRings - 1) * angularSegments + j];
      topR += (c >> 16) & 0xFF;
      topG += (c >> 8) & 0xFF;
      topB += c & 0xFF;
    }
    colors[topCenterIdx] = (0xFF << 24) |
        ((topR / angularSegments).round().clamp(20, 248) << 16) |
        ((topG / angularSegments).round().clamp(20, 248) << 8) |
        (topB / angularSegments).round().clamp(20, 248);

    final indices = <int>[];
    for (var k = 0; k < heightRings - 1; k++) {
      for (var j = 0; j < angularSegments; j++) {
        final jNext = (j + 1) % angularSegments;
        final a = k * angularSegments + j;
        final b = k * angularSegments + jNext;
        final c = (k + 1) * angularSegments + jNext;
        final d = (k + 1) * angularSegments + j;

        indices
          ..add(a)
          ..add(b)
          ..add(c)
          ..add(a)
          ..add(c)
          ..add(d);
      }
    }

    const topRingOffset = (heightRings - 1) * angularSegments;
    for (var j = 0; j < angularSegments; j++) {
      final jNext = (j + 1) % angularSegments;
      indices
        ..add(topRingOffset + j)
        ..add(topRingOffset + jNext)
        ..add(topCenterIdx);
    }

    for (var j = 0; j < angularSegments; j++) {
      final jNext = (j + 1) % angularSegments;
      indices
        ..add(bottomCenterIdx)
        ..add(jNext)
        ..add(j);
    }

    return LiveMesh3D(
      positions: positions,
      colorsArgb: colors,
      indices: indices,
      coveragePercent: coveragePercent,
      capturedFrames: _capturedFrames,
      estimatedDistanceMeters: workingDistanceMeters,
    );
  }

  (int, int, int) _nearestObservedColor(
    int k,
    int j,
    double fallbackR,
    double fallbackG,
    double fallbackB,
  ) {
    for (var d = 1; d <= angularSegments ~/ 2; d++) {
      final j1 = (j + d) % angularSegments;
      final j2 = (j - d + angularSegments) % angularSegments;
      if (_colorWeights[k][j1] > 0.01) {
        return (
          _colorR[k][j1].round().clamp(18, 248),
          _colorG[k][j1].round().clamp(18, 248),
          _colorB[k][j1].round().clamp(18, 248),
        );
      }
      if (_colorWeights[k][j2] > 0.01) {
        return (
          _colorR[k][j2].round().clamp(18, 248),
          _colorG[k][j2].round().clamp(18, 248),
          _colorB[k][j2].round().clamp(18, 248),
        );
      }
    }
    return (
      fallbackR.round().clamp(18, 248),
      fallbackG.round().clamp(18, 248),
      fallbackB.round().clamp(18, 248),
    );
  }

  /// Canlı 3B modeli mevcut 3DTARA `VolumeResult` ve `List<MeasuredPoint3D>` yapısına
  /// senkronize dönüştürür.
  ({
    LiveMesh3D mesh,
    VolumeResult result,
    List<MeasuredPoint3D> pointCloud,
  }) finalizeResult({
    required DepthSensorType sensorType,
  }) {
    final snapshot = buildSnapshot();
    final mesh = snapshot.mesh;
    final metrics = snapshot.metrics;
    final bounds = mesh.computeBounds();

    final toePolygon = <Vec2>[];
    if (!mesh.isEmpty) {
      for (var j = 0; j < angularSegments; j++) {
        double maxR = 0.0;
        double bx = 0.0;
        double by = 0.0;
        for (var k = 0; k < math.min(6, heightRings); k++) {
          final idx = k * angularSegments + j;
          final x = mesh.positions[idx * 3];
          final y = mesh.positions[idx * 3 + 1];
          final r = math.sqrt(x * x + y * y);
          if (r > maxR) {
            maxR = r;
            bx = x;
            by = y;
          }
        }
        toePolygon.add(Vec2(bx, by));
      }
    } else {
      toePolygon.addAll(const [
        Vec2(-0.05, -0.05),
        Vec2(0.05, -0.05),
        Vec2(0.05, 0.05),
        Vec2(-0.05, 0.05),
      ]);
    }

    final obb = GeometryUtils.computeOrientedBoundingBox(toePolygon);

    final points = <MeasuredPoint3D>[];
    for (var i = 0; i < mesh.vertexCount; i++) {
      points.add(
        MeasuredPoint3D(
          x: mesh.positions[i * 3],
          y: mesh.positions[i * 3 + 1],
          z: mesh.positions[i * 3 + 2],
          observationCount: math.max(1, _capturedFrames ~/ 2),
          triangulationAngleDeg: 26.0,
          depthStdDevMeters: sensorType.hasHardwareDepth ? 0.0025 : 0.006,
          cameraDistanceMeters: workingDistanceMeters,
          colorArgb: mesh.colorsArgb[i],
        ),
      );
    }

    const gridStep = 0.01;
    final spanX = math.max(0.06, bounds.sizeX);
    final spanY = math.max(0.06, bounds.sizeY);
    final originX = bounds.minX - gridStep;
    final originY = bounds.minY - gridStep;
    final cols = (spanX / gridStep).ceil() + 2;
    final rows = (spanY / gridStep).ceil() + 2;

    final maxZGrid = List<double>.filled(rows * cols, 0.0);
    final colorGrid = List<int?>.filled(rows * cols, null);
    final countGrid = List<int>.filled(rows * cols, 0);

    for (var i = 0; i < mesh.vertexCount; i++) {
      final vx = mesh.positions[i * 3];
      final vy = mesh.positions[i * 3 + 1];
      final vz = mesh.positions[i * 3 + 2];
      final c = ((vx - originX) / gridStep).floor();
      final r = ((vy - originY) / gridStep).floor();
      if (r >= 0 && r < rows && c >= 0 && c < cols) {
        final idx = r * cols + c;
        if (vz >= maxZGrid[idx]) {
          maxZGrid[idx] = vz;
          colorGrid[idx] = mesh.colorsArgb[i];
        }
        countGrid[idx]++;
      }
    }

    final cells = <GridCell>[];
    int insideCount = 0;
    for (var r = 0; r < rows; r++) {
      final cy = originY + (r + 0.5) * gridStep;
      for (var c = 0; c < cols; c++) {
        final cx = originX + (c + 0.5) * gridStep;
        final idx = r * cols + c;
        final inside = GeometryUtils.isPointInPolygon(Vec2(cx, cy), toePolygon);
        if (inside) insideCount++;
        final hCell = inside ? maxZGrid[idx] : 0.0;
        final isMeasured = countGrid[idx] > 0;
        cells.add(
          GridCell(
            row: r,
            col: c,
            centerX: cx,
            centerY: cy,
            surfaceZ: hCell,
            baseZ: 0.0,
            deltaH: hCell,
            heightUncertaintyMeters: isMeasured ? 0.004 : 0.015,
            confidenceClass: isMeasured
                ? CellConfidenceClass.measured
                : (inside
                    ? CellConfidenceClass.lessCertain
                    : CellConfidenceClass.unmeasured),
            insideToePolygon: inside,
            sampleCount: countGrid[idx],
            isInterpolated: !isMeasured && inside,
            colorArgb: colorGrid[idx],
          ),
        );
      }
    }

    final footprintArea = math.max(1e-4, insideCount * gridStep * gridStep);
    final primaryVol = metrics.volumeM3;
    final avgH = primaryVol / footprintArea;
    final unmeasuredPct = (100.0 - metrics.coveragePercent).clamp(0.0, 100.0);
    final measuredPct = metrics.coveragePercent.clamp(0.0, 100.0);

    final warnings = <String>[];
    if (metrics.verdict == ScanVerdict.insufficientData) {
      warnings.add(
        '360° canlı tarama kapsamı yetersiz (%${metrics.coveragePercent.toStringAsFixed(0)}). '
        'Güvenilir 3B model ve hacim için nesnenin etrafında daha fazla açıdan dönün.',
      );
    } else if (unmeasuredPct > 20.0) {
      warnings.add(
        'Nesnenin %${unmeasuredPct.toStringAsFixed(0)} açısal bölümü doğrudan görülmedi; komşu açılardan tamamlandı.',
      );
    }

    final confidence = ConfidenceStats(
      measuredPercent: measuredPct,
      lessCertainPercent: (100.0 - measuredPct) * 0.4,
      poorlySeenPercent: 0.0,
      unmeasuredPercent: (100.0 - measuredPct) * 0.6,
      groundRingCoveragePercent: measuredPct,
      groundFitRmseCm: sensorType.hasHardwareDepth ? 0.25 : 0.55,
      volumeUncertaintyM3: primaryVol * (0.04 + (unmeasuredPct / 100.0) * 0.14),
      verdict: metrics.verdict,
      warningsTr: warnings,
    );

    final result = VolumeResult(
      mode: ScanMode.liveScan,
      sensorType: sensorType,
      gridResolutionMeters: gridStep,
      rows: rows,
      cols: cols,
      originX: originX,
      originY: originY,
      fillVolumeM3: primaryVol,
      cutVolumeM3: 0.0,
      netVolumeM3: primaryVol,
      footprintAreaM2: footprintArea,
      lengthMeters: math.max(obb.lengthMeters, metrics.lengthMeters),
      widthMeters: math.max(obb.widthMeters, metrics.widthMeters),
      maxHeightMeters: metrics.heightMeters,
      averageHeightMeters: avgH,
      oneCmGroundErrorM3: footprintArea * 0.01,
      groundPlane: GroundPlane(
        a: 0,
        b: 0,
        c: 0,
        rmseMeters: sensorType.hasHardwareDepth ? 0.0025 : 0.0055,
        inlierCount: math.max(12, _capturedFrames * 4),
        totalSampleCount: math.max(12, _capturedFrames * 4),
      ),
      walls: const [],
      toePolygon: toePolygon,
      orientedBoundingBox: obb,
      confidence: confidence,
      totalPointCount: points.length,
      cells: cells,
    );

    return (mesh: mesh, result: result, pointCloud: points);
  }

  static double _wrapPi(double angle) {
    var a = angle;
    while (a > math.pi) {
      a -= 2.0 * math.pi;
    }
    while (a < -math.pi) {
      a += 2.0 * math.pi;
    }
    return a;
  }
}
