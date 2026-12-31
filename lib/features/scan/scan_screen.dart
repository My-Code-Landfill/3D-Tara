import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/math/live_3d_reconstruction_engine.dart';
import '../../core/math/object_segmentation_engine.dart';
import '../../core/models/geometry_types.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/scan_telemetry.dart';
import '../../core/theme/eg_tema.dart';
import 'camera_frame_decoder.dart';
import 'scan_capture_service.dart';
import 'widgets/coverage_minimap_painter.dart';

enum _ScanScreenPhase {
  preparing,
  countdown,
  scanning,
}

/// 3DTARA Canlı Kameralı AR Tarama Ekranı.
///
/// İki aşamalı "Önce Nesneyi / Zemini Algıla & Kilitle → Sonra Tara" akışı:
/// - Gerçek arka kameraya bağlanır ve tam ekran canlı görüntü gösterir (`CameraPreview`).
/// - `LayoutBuilder` ile `BoxFit.cover` görünür penceresini hesaplayarak kamera görüntüsü,
///   dokunma odağı ve algılanan nesne konturunu birebir (1:1) hizalar.
/// - Hazırlık aşamasında zemin kilidi + `ObjectDetectionTracker` ile gerçek CIE-Lab nesne
///   algılama & kilitleme + (gerekliyse) duvar kilidi yapar; kullanıcı nesneye dokunarak
///   hedefi seçebilir.
/// - Tarama sırasında DC-sıfırlanmış 3-bantlı optik akış (otomatik pozlama titreşimine
///   bağışık) ve kilitli nesne takibi ile yalnızca gerçek gözlemleri kaydeder.
class ScanScreen extends StatefulWidget {
  final ScanMode mode;
  final DepthSensorType sensorType;
  final AppStrings strings;
  final bool keepScreenAwake;
  final void Function(CapturedScanBundle bundle, {required bool processNow})
      onFinishCapture;

  const ScanScreen({
    super.key,
    required this.mode,
    required this.sensorType,
    required this.strings,
    this.keepScreenAwake = true,
    required this.onFinishCapture,
  });

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  CameraController? _cameraController;
  int _sensorOrientation = 90;
  bool _cameraInitializing = true;
  bool _permissionDenied = false;
  bool _permissionPermanentlyDenied = false;
  String? _cameraError;

  _ScanScreenPhase _phase = _ScanScreenPhase.preparing;
  bool _groundLocked = false;
  bool _manualObjectLock = false;
  int _lockedWallCount = 0;
  bool _showManualFallback = false;
  int _countdownValue = 3;
  double _countdownProgress = 1.0;
  bool _finishing = false;

  Timer? _fallbackTimer;
  Timer? _countdownTimer;

  /// `LayoutBuilder` ile ölçülen görünür kamera boyutu (1:1 `BoxFit.cover` hizalama).
  Size _cameraViewportSize = Size.zero;

  /// İki aşamalı algısal CIE-Lab nesne algılama ve takip motoru.
  final ObjectDetectionTracker _objectTracker =
      ObjectDetectionTracker(requiredStableFrames: 4);
  ObjectDetectionResult? _lastDetection;

  // Canlı kamera akışı üzerinden gerçek dik (upright) RGB özellik, optik akış ve gözlem ölçümü
  DateTime _lastFrameAnalyzed = DateTime.fromMillisecondsSinceEpoch(0);
  bool _analyzingFrame = false;
  List<Float64List>? _prevBandProfiles;
  int _orbitSign = 1;
  bool _cameraStationary = false;
  bool _objectTrackingLost = false;
  double _accumulatedMotion = 0.0;
  int _capturedKeyframes = 0;
  int _sampledColorArgb = 0xFF8C847A;
  double _virtualWalkAngle = 0.0;
  final List<SectorCoverageState> _sectors =
      List<SectorCoverageState>.filled(24, SectorCoverageState.poor);
  List<Vec2> _liveFeatures = const [];
  final List<WallPlaneConstraint> _lockedWalls = [];
  final List<CapturedFrameObservation> _observations = [];

  late LiveScanTelemetry _telemetry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.keepScreenAwake) {
      WakelockPlus.enable().catchError((_) {});
    }
    _telemetry = _buildTelemetry();
    _initCamera();

    _fallbackTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && !_isSetupComplete) {
        setState(() => _showManualFallback = true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final controller = _cameraController;
      if (controller != null) {
        if (mounted) {
          setState(() => _cameraController = null);
        } else {
          _cameraController = null;
        }
        _disposeCameraSafely(controller);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraController == null && !_cameraInitializing) {
        _initCamera();
      }
    }
  }

  Future<void> _disposeCameraSafely(CameraController controller) async {
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}
  }

  Future<void> _initCamera() async {
    setState(() {
      _cameraInitializing = true;
      _cameraError = null;
      _permissionDenied = false;
      _permissionPermanentlyDenied = false;
    });

    try {
      final status = await Permission.camera.request();
      if (!mounted) return;

      if (status.isPermanentlyDenied) {
        setState(() {
          _cameraInitializing = false;
          _permissionDenied = true;
          _permissionPermanentlyDenied = true;
        });
        return;
      }

      if (!status.isGranted) {
        setState(() {
          _cameraInitializing = false;
          _permissionDenied = true;
        });
        return;
      }

      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _cameraInitializing = false;
          _cameraError = 'Cihazda kullanılabilir kamera bulunamadı.';
        });
        return;
      }

      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _sensorOrientation = backCamera.sensorOrientation;

      final controller = CameraController(
        backCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      _cameraController = controller;
      setState(() => _cameraInitializing = false);

      await controller.startImageStream(_onCameraImage);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraInitializing = false;
        _cameraError = 'Kamera başlatılamadı: $e';
      });
    }
  }

  LiveRgbFrame? _decodeCameraImage(CameraImage image) {
    return CameraFrameDecoder.decodeCameraImage(
      image: image,
      sensorOrientation: _sensorOrientation,
      previewSize: _cameraController?.value.previewSize,
      viewportSize: _cameraViewportSize,
      targetWidth: 56,
      targetHeight: 72,
    );
  }

  void _onCameraImage(CameraImage image) {
    if (_analyzingFrame || _finishing) return;
    final now = DateTime.now();
    if (now.difference(_lastFrameAnalyzed).inMilliseconds < 145) return;
    _lastFrameAnalyzed = now;

    _analyzingFrame = true;
    try {
      final rgbFrame = _decodeCameraImage(image);
      if (rgbFrame == null) return;

      final w = rgbFrame.width;
      final h = rgbFrame.height;
      final luma = rgbFrame.luma;

      // 1. Canlı CIE-Lab nesne algılama ve takip güncellemesi
      final detection = _objectTracker.update(rgbFrame);
      _lastDetection = detection;

      // Segmente edilen gerçek nesne rengini kaydet (arka plan rengiyle kirlenmez!)
      if (detection.hasObject) {
        _sampledColorArgb = detection.dominantColorArgb;
      }

      // 2. Dik (upright) görüntüden gerçek kenar/köşe özellik noktaları
      final detectedFeatures = <Vec2>[];
      for (var y = 3; y < h - 3; y += 4) {
        for (var x = 3; x < w - 3; x += 4) {
          final idx = y * w + x;
          final gradX = (luma[idx + 1] - luma[idx - 1]).abs();
          final gradY = (luma[idx + w] - luma[idx - w]).abs();
          if (gradX + gradY > 24) {
            detectedFeatures.add(Vec2(x / (w - 1), y / (h - 1)));
          }
        }
      }

      // 3. DC-sıfırlanmış 3-bantlı gerçek yatay optik akış (otomatik pozlama değişimine bağışık!)
      final bands = Live3DReconstructionEngine.extractZeroMeanBands(rgbFrame);
      int bestShift = 0;
      double bestErr = double.infinity;
      double zeroErr = 0.0;
      final prev = _prevBandProfiles;
      if (prev != null &&
          prev.length == bands.length &&
          prev.first.length == w &&
          w > 16) {
        const maxShift = 6;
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
          final avg = err / math.max(1, cnt);
          if (shift == 0) zeroErr = avg;
          if (avg < bestErr) {
            bestErr = avg;
            bestShift = shift;
          }
        }
      }
      _prevBandProfiles = bands;
      final flowGain = zeroErr - bestErr;
      final normStructDiff = zeroErr / 255.0;

      if (!mounted) return;

      // Hazırlık aşaması: alt zemin dokusu + nesne algılama & kilitleme
      if (_phase == _ScanScreenPhase.preparing) {
        var groundJustLocked = false;
        if (!_groundLocked &&
            detectedFeatures.where((f) => f.y > 0.58).length >= 5) {
          _groundLocked = true;
          groundJustLocked = true;
        }
        setState(() {
          if (groundJustLocked) {
            _groundLocked = true;
          }
          _liveFeatures = detectedFeatures;
        });
        return;
      }

      if (_phase == _ScanScreenPhase.scanning) {
        // Küçük nesne modunda nesne kadrajdan çıktıysa sahte gözlem üretme!
        if (widget.mode.isSmallObject && !detection.hasObject) {
          setState(() {
            _objectTrackingLost = true;
            _cameraStationary = false;
            _liveFeatures = detectedFeatures;
            _telemetry = _buildTelemetry();
          });
          return;
        }
        _objectTrackingLost = false;

        // YALNIZCA GERÇEK YAPISAL KAMERA HAREKETİ VARSA açı ilerlet ve anahtar kare ekle!
        final hasShiftMotion = bestShift.abs() >= 1 && flowGain >= 0.85;
        final hasPerspectiveChange = normStructDiff >= 0.042;
        final hasRealMotion =
            _capturedKeyframes == 0 || hasShiftMotion || hasPerspectiveChange;

        if (!hasRealMotion) {
          setState(() {
            _cameraStationary = true;
            _liveFeatures = detectedFeatures;
            _telemetry = _buildTelemetry();
          });
          return;
        }

        _cameraStationary = false;
        if (bestShift.abs() >= 2 && flowGain >= 1.2) {
          _orbitSign = bestShift < 0 ? -1 : 1;
        }

        final shiftFrac = bestShift.abs() / math.max(16, w);
        final angleStep = _capturedKeyframes == 0
            ? 0.0
            : (shiftFrac * 2.8 + normStructDiff * 0.90).clamp(0.05, 0.28);

        _virtualWalkAngle += _orbitSign * angleStep;
        _accumulatedMotion =
            (_accumulatedMotion + angleStep * 0.14).clamp(0.0, 1.0);
        _capturedKeyframes++;

        final normAz =
            ((_virtualWalkAngle % (2.0 * math.pi)) + 2.0 * math.pi) %
                (2.0 * math.pi);
        final sectorIdx = ((normAz / (2.0 * math.pi)) * 24).floor() % 24;

        final hasLowerGroundFeatures =
            detectedFeatures.where((f) => f.y > 0.65).length >= 3;
        _sectors[sectorIdx] = hasLowerGroundFeatures
            ? SectorCoverageState.good
            : SectorCoverageState.missingToeGround;

        // Yalnızca gerçek nesne/yığın silueti algılandıysa gözlem ekle (sahte koni üretme!)
        final obs = CapturedFrameObservation.tryFromRgbFrame(
          frame: rgbFrame,
          azimuthRadians: normAz,
          hasGroundFeatures: hasLowerGroundFeatures,
          precomputedSilhouette: detection.silhouette,
        );
        if (obs != null) {
          if (_observations.length < 48) {
            _observations.add(obs);
          } else {
            _observations[_capturedKeyframes % 48] = obs;
          }
        }

        setState(() {
          _liveFeatures = detectedFeatures;
          _telemetry = _buildTelemetry();
        });
      } else {
        setState(() => _liveFeatures = detectedFeatures);
      }
    } finally {
      _analyzingFrame = false;
    }
  }

  /// Kullanıcı kamera görüntüsünde nesneye dokunduğunda algılama odağını oraya taşır.
  void _onCameraTapDown(TapDownDetails details) {
    if (_cameraViewportSize.width <= 1 || _cameraViewportSize.height <= 1) {
      return;
    }
    final nx = (details.localPosition.dx / _cameraViewportSize.width)
        .clamp(0.12, 0.88);
    final ny = (details.localPosition.dy / _cameraViewportSize.height)
        .clamp(0.12, 0.88);

    final ctrl = _cameraController;
    if (ctrl != null && ctrl.value.isInitialized) {
      ctrl.setFocusPoint(Offset(nx, ny)).catchError((_) {});
      ctrl.setExposurePoint(Offset(nx, ny)).catchError((_) {});
    }

    setState(() {
      if (_phase == _ScanScreenPhase.preparing) {
        if (_showManualFallback && !_groundLocked) {
          _groundLocked = true;
        } else if (_showManualFallback &&
            _groundLocked &&
            _lockedWallCount < widget.mode.requiredWallCount) {
          _lockWall();
        } else {
          // Dokunulan noktadaki nesneye odaklan ve yeniden kilitle
          _manualObjectLock = false;
          _objectTracker.setFocusPoint(nx, ny, relock: true);
        }
      } else if (_phase == _ScanScreenPhase.scanning) {
        _objectTracker.setFocusPoint(nx, ny, relock: false);
      }
    });
  }

  LiveScanTelemetry _buildTelemetry() {
    final goodCount =
        _sectors.where((s) => s == SectorCoverageState.good).length;
    final orangeCount = _sectors
        .where((s) => s == SectorCoverageState.missingToeGround)
        .length;
    final pct = ((goodCount + orangeCount * 0.5) / 24.0) * 100.0;

    final phase = pct < 12
        ? GuidanceWalkPhase.startWalking
        : (pct < 55
            ? GuidanceWalkPhase.keepWalking
            : (pct < 82
                ? GuidanceWalkPhase.almostDone
                : GuidanceWalkPhase.ready));

    final isSmallObj = widget.mode.isSmallObject;
    final orbitRadius = isSmallObj ? 0.45 : 2.3;
    String? warning;
    if (_objectTrackingLost) {
      warning =
          'Nesne kadrajdan çıktı — gözlem kaydı geçici duraklatıldı, nesneyi tekrar ortalayın.';
    } else if (_cameraStationary && pct < 85) {
      warning = isSmallObj
          ? 'Kamera sabit duruyor. Yeni açı yakalamak için nesnenin etrafında yavaşça dönün.'
          : 'Kamera sabit duruyor. Yeni sektör taramak için yığının etrafında yürümeye devam edin.';
    } else if (orangeCount > 0 && pct < 85) {
      warning = isSmallObj
          ? 'Nesnenin bir kenarındaki masa/taban yüzeyi görülmedi (turuncu). Kamerayı o kenara doğru hafifçe eğin.'
          : 'Bir kenarın etek kısmındaki zemin görülmedi (haritada turuncu). Bitirmeden önce kamerayı oraya doğru aşağı eğin.';
    } else if (pct >= 75 && pct < 92) {
      warning = 'Döngü kapaması için başlangıç bayrağını biraz geçin.';
    }

    return LiveScanTelemetry(
      groundDetected: _groundLocked,
      lockedWalls: List.unmodifiable(_lockedWalls),
      userPosition2D: Vec2(
        orbitRadius * math.cos(_virtualWalkAngle),
        orbitRadius * math.sin(_virtualWalkAngle),
      ),
      userHeadingRadians: _virtualWalkAngle + math.pi,
      startFlagPosition2D: Vec2(orbitRadius, 0.0),
      pileCenter2D: const Vec2(0, 0),
      estimatedPileRadiusMeters: isSmallObj ? 0.16 : 1.5,
      sectorCoverage: List<SectorCoverageState>.from(_sectors),
      sparseFeatureOverlay: _liveFeatures,
      capturedKeyframes: _capturedKeyframes,
      distanceToPileMeters: isSmallObj ? 0.45 : 2.2,
      overallCoveragePercent: pct,
      walkPhase: phase,
      liveWarningBannerTr: warning,
    );
  }

  bool get _isObjectLocked => _objectTracker.isLocked || _manualObjectLock;

  bool get _requiresObjectLockBeforeStart => widget.mode.isSmallObject;

  bool get _isSetupComplete =>
      _groundLocked &&
      _lockedWallCount >= widget.mode.requiredWallCount &&
      (!_requiresObjectLockBeforeStart || _isObjectLocked);

  void _lockWall() {
    HapticFeedback.mediumImpact();
    final nextIdx = _lockedWallCount + 1;
    final normal = switch (nextIdx) {
      1 => const Vec3(1, 0, 0),
      2 => const Vec3(0, 1, 0),
      _ => const Vec3(0, -1, 0),
    };
    setState(() {
      _lockedWallCount = nextIdx;
      _lockedWalls.add(
        WallPlaneConstraint(
          id: 'wall_$nextIdx',
          label: 'Duvar $nextIdx',
          normal: normal,
          d: nextIdx == 3 ? 2.6 : 0.0,
          lockConfidence: 0.90,
        ),
      );
    });
  }

  void _startCountdown() {
    HapticFeedback.mediumImpact();
    setState(() {
      _phase = _ScanScreenPhase.countdown;
      _countdownValue = 3;
      _countdownProgress = 1.0;
    });

    var tick = 0;
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      tick++;
      final remaining = 3.0 - tick * 0.05;
      if (remaining <= 0) {
        timer.cancel();
        if (mounted) {
          setState(() => _phase = _ScanScreenPhase.scanning);
        }
      } else if (mounted) {
        setState(() {
          _countdownValue = remaining.ceil();
          _countdownProgress = remaining - remaining.floor();
          if (_countdownProgress == 0) _countdownProgress = 1.0;
        });
      }
    });
  }

  Future<void> _completeCapture({required bool processNow}) async {
    if (_finishing) return;
    HapticFeedback.mediumImpact();
    setState(() => _finishing = true);

    String? savedPhotoPath;
    final controller = _cameraController;
    if (controller != null && controller.value.isInitialized) {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
        final xFile = await controller.takePicture();
        final docs = await getApplicationDocumentsDirectory();
        final photoDir = Directory(p.join(docs.path, 'scan_photos'));
        if (!await photoDir.exists()) {
          await photoDir.create(recursive: true);
        }
        final dest = p.join(
          photoDir.path,
          'ref_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await File(xFile.path).copy(dest);
        savedPhotoPath = dest;
      } catch (_) {
        // Kamera referans fotoğrafı alınamazsa tarama devam eder.
      }
    }

    final bundle = CapturedScanBundle(
      id: 'scan_${DateTime.now().millisecondsSinceEpoch}',
      mode: widget.mode,
      sensorType: widget.sensorType,
      capturedKeyframes: math.max(1, _capturedKeyframes),
      coveragePercent: _telemetry.overallCoveragePercent,
      motionEnergy: _accumulatedMotion,
      sampledAverageColorArgb: _sampledColorArgb,
      lockedWalls: List.unmodifiable(_lockedWalls),
      observations: List.unmodifiable(_observations),
      capturedAt: DateTime.now(),
      referencePhotoPath: savedPhotoPath,
    );

    if (mounted) {
      widget.onFinishCapture(bundle, processNow: processNow);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.keepScreenAwake) {
      WakelockPlus.disable().catchError((_) {});
    }
    _fallbackTimer?.cancel();
    _countdownTimer?.cancel();
    final ctrl = _cameraController;
    _cameraController = null;
    if (ctrl != null) {
      _disposeCameraSafely(ctrl);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final s = widget.strings;
    final det = _lastDetection;
    final detState = det?.state ?? ObjectDetectionState.searching;

    return Scaffold(
      backgroundColor: EgRenkler.dark.bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          _cameraViewportSize = Size(
            constraints.maxWidth,
            constraints.maxHeight,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. GERÇEK CANLI KAMERA GÖRÜNTÜSÜ
              _buildCameraLayer(eg, s),

              // 2. Birebir hizalı Nesne Algılama Konturu + AR Zemin Izgarası + Özellik Noktaları
              if (!_permissionDenied && _cameraError == null)
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: _onCameraTapDown,
                  child: CustomPaint(
                    painter: _ArViewportOverlayPainter(
                      groundDetected: _groundLocked,
                      sparseFeatures: _liveFeatures,
                      detection: det,
                      focusPoint: _objectTracker.focusPoint,
                      showObjectReticle: widget.mode.isSmallObject &&
                          _phase == _ScanScreenPhase.preparing,
                      gridColor: eg.ok,
                      featureColor: eg.warn,
                      accentColor: eg.accent,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),

              // 3. Üst ve Alt HUD Kontrolleri
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(EgBosluk.x3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    IconButton(
                                      style: IconButton.styleFrom(
                                        backgroundColor: EgRenkler.dark.bg
                                            .withValues(alpha: 0.78),
                                        foregroundColor: EgRenkler.dark.text,
                                        minimumSize: const Size(44, 44),
                                      ),
                                      icon: const Icon(Icons.close),
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                    ),
                                    const SizedBox(width: EgBosluk.x2),
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: EgBosluk.x3,
                                          vertical: EgBosluk.x2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: EgRenkler.dark.bg
                                              .withValues(alpha: 0.8),
                                          borderRadius: BorderRadius.circular(
                                            EgYaricap.kucuk,
                                          ),
                                          border: Border.all(
                                            color: eg.accent,
                                            width: 1,
                                          ),
                                        ),
                                        child: Text(
                                          widget.mode.displayNameTr,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: EgRenkler.dark.text,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: EgBosluk.x2),
                                _statusChip(
                                  icon: _groundLocked
                                      ? Icons.check_circle_outline
                                      : Icons.grid_on,
                                  color: _groundLocked ? eg.ok : eg.warn,
                                  text: _groundLocked
                                      ? s.groundFound
                                      : s.searchingGround,
                                ),
                                const SizedBox(height: EgBosluk.x1),
                                _statusChip(
                                  icon: _isObjectLocked
                                      ? Icons.center_focus_strong
                                      : (detState ==
                                              ObjectDetectionState.stabilizing
                                          ? Icons.track_changes
                                          : Icons.center_focus_weak),
                                  color: _isObjectLocked
                                      ? eg.ok
                                      : (detState ==
                                              ObjectDetectionState.stabilizing
                                          ? eg.accentText
                                          : eg.warn),
                                  text: _isObjectLocked
                                      ? '${s.objectLocked}${det != null && det.confidence > 0 ? ' (%${(det.confidence * 100).round()})' : ''}'
                                      : (detState ==
                                              ObjectDetectionState.stabilizing
                                          ? '${s.stabilizingObject} %${((det?.lockProgress ?? 0) * 100).round()}'
                                          : s.searchingObject),
                                ),
                                if (widget.mode.requiredWallCount > 0) ...[
                                  const SizedBox(height: EgBosluk.x1),
                                  _statusChip(
                                    icon: Icons.view_quilt_outlined,
                                    color: _lockedWallCount >=
                                            widget.mode.requiredWallCount
                                        ? eg.ok
                                        : eg.accentText,
                                    text:
                                        'Duvar kilidi: $_lockedWallCount / ${widget.mode.requiredWallCount}',
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_phase == _ScanScreenPhase.scanning) ...[
                            const SizedBox(width: EgBosluk.x2),
                            CoverageMinimapWidget(telemetry: _telemetry),
                          ],
                        ],
                      ),
                      if (_phase == _ScanScreenPhase.preparing &&
                          !widget.sensorType.hasHardwareDepth) ...[
                        const SizedBox(height: EgBosluk.x3),
                        _banner(
                          color: eg.warn,
                          icon: Icons.info_outline,
                          text:
                              'Bu cihazda LiDAR veya derinlik sensörü bulunamadı. Ölçüm fotoğraf tabanlı yapılacak, hassasiyet daha kaba olabilir.',
                        ),
                      ],
                      if (_phase == _ScanScreenPhase.preparing &&
                          _showManualFallback &&
                          !_isSetupComplete) ...[
                        const SizedBox(height: EgBosluk.x2),
                        _banner(
                          color: eg.info,
                          icon: Icons.touch_app_outlined,
                          text:
                              'Otomatik algılama tamamlanamadıysa ekrandan doğrudan nesneye dokunarak veya aşağıdaki manuel düğmeyle kilitleyebilirsiniz.',
                        ),
                      ],
                      if (_phase == _ScanScreenPhase.scanning &&
                          _telemetry.liveWarningBannerTr != null) ...[
                        const SizedBox(height: EgBosluk.x2),
                        _banner(
                          color: _objectTrackingLost ? eg.danger : eg.accentText,
                          icon: _objectTrackingLost
                              ? Icons.warning_amber_rounded
                              : Icons.assistant_direction_outlined,
                          text: _telemetry.liveWarningBannerTr!,
                        ),
                      ],
                      const Spacer(),
                      if (!_permissionDenied && _cameraError == null) ...[
                        if (_phase == _ScanScreenPhase.preparing)
                          _buildPreparationControls(eg, s)
                        else if (_phase == _ScanScreenPhase.scanning)
                          _buildLiveScanBottomBar(eg, s),
                      ],
                    ],
                  ),
                ),
              ),

              // 4. Merkez Dairesel Geri Sayım: 3 - 2 - 1 Hazırlan
              if (_phase == _ScanScreenPhase.countdown)
                Container(
                  color: EgRenkler.dark.bg.withValues(alpha: 0.62),
                  child: Center(
                    child: SizedBox(
                      width: 164,
                      height: 164,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: _countdownProgress,
                            strokeWidth: 8,
                            backgroundColor: EgRenkler.dark.border,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(eg.accent),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$_countdownValue',
                                style: TextStyle(
                                  fontSize: 56,
                                  fontWeight: FontWeight.w700,
                                  color: EgRenkler.dark.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                s.prepareLabel,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: eg.accentText,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCameraLayer(EgRenkler eg, AppStrings s) {
    if (_cameraInitializing) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: eg.accent),
            const SizedBox(height: EgBosluk.x3),
            Text(
              s.cameraInitializingMsg,
              style: TextStyle(color: EgRenkler.dark.text2, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (_permissionDenied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(EgBosluk.x6),
          child: Container(
            padding: const EdgeInsets.all(EgBosluk.x6),
            decoration: BoxDecoration(
              color: EgRenkler.dark.surface,
              borderRadius: BorderRadius.circular(EgYaricap.orta),
              border: Border.all(color: EgRenkler.dark.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.videocam_off_outlined, size: 36, color: eg.warn),
                const SizedBox(height: EgBosluk.x3),
                Text(
                  s.cameraPermissionTitle,
                  style: TextStyle(
                    color: EgRenkler.dark.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: EgBosluk.x2),
                Text(
                  s.cameraPermissionDesc,
                  style: TextStyle(color: EgRenkler.dark.text2, fontSize: 13),
                ),
                const SizedBox(height: EgBosluk.x4),
                ElevatedButton(
                  onPressed: _permissionPermanentlyDenied
                      ? openAppSettings
                      : _initCamera,
                  child: Text(
                    _permissionPermanentlyDenied
                        ? s.openSystemSettings
                        : s.grantPermission,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_cameraError != null ||
        _cameraController == null ||
        !_cameraController!.value.isInitialized) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(EgBosluk.x6),
          child: Text(
            _cameraError ?? 'Kamera önizlemesi hazırlanamadı.',
            textAlign: TextAlign.center,
            style: TextStyle(color: EgRenkler.dark.text2),
          ),
        ),
      );
    }

    final uprightPortrait =
        _sensorOrientation == 90 || _sensorOrientation == 270;
    final pv = _cameraController!.value.previewSize;
    final boxW = pv != null ? (uprightPortrait ? pv.height : pv.width) : 720.0;
    final boxH = pv != null ? (uprightPortrait ? pv.width : pv.height) : 1280.0;

    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: boxW,
          height: boxH,
          child: CameraPreview(_cameraController!),
        ),
      ),
    );
  }

  Widget _buildPreparationControls(EgRenkler eg, AppStrings s) {
    final needsWall =
        _groundLocked && _lockedWallCount < widget.mode.requiredWallCount;
    final needsObject =
        _groundLocked && _requiresObjectLockBeforeStart && !_isObjectLocked;
    final det = _lastDetection;

    return Container(
      padding: const EdgeInsets.all(EgBosluk.x4),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(
          color: _isSetupComplete ? eg.ok : EgRenkler.dark.border,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            needsObject
                ? (det != null
                    ? (s.isTr ? det.statusHintTr : det.statusHintEn)
                    : 'Önce nesneyi çerçeveye alın veya doğrudan üzerine dokunarak kilitleyin.')
                : (widget.mode.isSmallObject
                    ? 'Nesne ve zemin kilitlendi. Taramayı başlatıp 30–60 cm mesafeden etrafında 360° yavaşça dönün.'
                    : 'Yığından 1.5–3 m uzakta durun ve etek çevresinde yaklaşık 1 m boş zemin göründüğünden emin olun.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: EgRenkler.dark.text2, fontSize: 13),
          ),
          const SizedBox(height: EgBosluk.x3),
          if (!_groundLocked)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: EgRenkler.dark.text,
                  side: BorderSide(color: EgRenkler.dark.borderControl),
                ),
                onPressed: () => setState(() => _groundLocked = true),
                icon: const Icon(Icons.grid_on, size: 18),
                label: Text(s.lockGroundManualBtn),
              ),
            )
          else if (needsWall)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _lockWall,
                icon: const Icon(Icons.lock_outline, size: 18),
                label: Text('Duvar ${_lockedWallCount + 1} kilitle'),
              ),
            )
          else if (needsObject)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (det != null &&
                    det.state == ObjectDetectionState.stabilizing) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                    child: LinearProgressIndicator(
                      value: det.lockProgress,
                      minHeight: 6,
                      backgroundColor: EgRenkler.dark.field,
                      valueColor: AlwaysStoppedAnimation<Color>(eg.accent),
                    ),
                  ),
                  const SizedBox(height: EgBosluk.x2),
                ],
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: EgRenkler.dark.text,
                    side: BorderSide(color: EgRenkler.dark.borderControl),
                  ),
                  onPressed: () => setState(() => _manualObjectLock = true),
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                  label: Text(s.lockObjectManualBtn),
                ),
              ],
            )
          else
            Row(
              children: [
                if (widget.mode.isSmallObject) ...[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: EgRenkler.dark.text2,
                      side: BorderSide(color: EgRenkler.dark.borderControl),
                      padding: const EdgeInsets.symmetric(
                        horizontal: EgBosluk.x3,
                        vertical: EgBosluk.x3,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _manualObjectLock = false;
                        _objectTracker.reset();
                      });
                    },
                    child: Text(s.redetectObject),
                  ),
                  const SizedBox(width: EgBosluk.x2),
                ],
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _startCountdown,
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: Text('${s.startScan} (3-2-1)'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildLiveScanBottomBar(EgRenkler eg, AppStrings s) {
    final canFinish = _capturedKeyframes >= 4 && !_finishing;

    return Container(
      padding: const EdgeInsets.all(EgBosluk.x3),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: EgRenkler.dark.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Mesafe: ${_telemetry.distanceToPileMeters.toStringAsFixed(1)} m',
                style: TextStyle(
                  color: EgRenkler.dark.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Kare: $_capturedKeyframes',
                style: TextStyle(
                  color: EgRenkler.dark.text2,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Kapsam: %${_telemetry.overallCoveragePercent.toStringAsFixed(0)}',
                style: TextStyle(
                  color: _telemetry.overallCoveragePercent >= 75
                      ? eg.ok
                      : eg.accentText,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: EgBosluk.x3),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: EgRenkler.dark.text,
                    side: BorderSide(color: EgRenkler.dark.borderControl),
                  ),
                  onPressed: canFinish
                      ? () => _completeCapture(processNow: false)
                      : null,
                  child: Text(s.saveForLater),
                ),
              ),
              const SizedBox(width: EgBosluk.x2),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _telemetry.overallCoveragePercent >= 75
                        ? eg.ok
                        : eg.accent,
                    foregroundColor: EgRenkler.dark.onAccent,
                  ),
                  onPressed: canFinish
                      ? () => _completeCapture(processNow: true)
                      : null,
                  icon: _finishing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check, size: 18),
                  label: Text(s.finishAndMeasure),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x3,
        vertical: EgBosluk.x1 + 2,
      ),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(EgYaricap.kucuk),
        border: Border.all(color: color.withValues(alpha: 0.75)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: EgBosluk.x2),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner({
    required Color color,
    required IconData icon,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x3,
        vertical: EgBosluk.x2,
      ),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(EgYaricap.kucuk),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: EgBosluk.x2),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: EgRenkler.dark.text,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gerçek kamera görüntüsü üzerine şeffaf AR zemin ızgarası, canlı algılanan
/// nesne konturu/köşe çerçevesi ve kenar/özellik noktalarını çizen katman.
class _ArViewportOverlayPainter extends CustomPainter {
  final bool groundDetected;
  final List<Vec2> sparseFeatures;
  final ObjectDetectionResult? detection;
  final Vec2 focusPoint;
  final bool showObjectReticle;
  final Color gridColor;
  final Color featureColor;
  final Color accentColor;

  _ArViewportOverlayPainter({
    required this.groundDetected,
    required this.sparseFeatures,
    required this.detection,
    required this.focusPoint,
    required this.showObjectReticle,
    required this.gridColor,
    required this.featureColor,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (groundDetected) {
      final gridPaint = Paint()
        ..color = gridColor.withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      final horizonY = size.height * 0.60;
      final bottomY = size.height * 0.90;
      for (var i = 0; i <= 5; i++) {
        final t = i / 5.0;
        final y = horizonY + (bottomY - horizonY) * (t * t);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
      final vp = Offset(size.width / 2, horizonY - 36);
      for (var j = -4; j <= 4; j++) {
        final bx = size.width / 2 + j * (size.width * 0.16);
        canvas.drawLine(vp, Offset(bx, bottomY), gridPaint);
      }
    }

    // Canlı algılanan nesne konturu + köşe kilit çerçevesi
    final det = detection;
    if (det != null && det.hasObject) {
      final sil = det.silhouette;
      final hCount = sil.rowValid.length;
      final contourColor = det.isLocked ? gridColor : accentColor;

      if (hCount >= 4) {
        final leftPts = <Offset>[];
        final rightPts = <Offset>[];
        for (var r = sil.topRow; r <= sil.bottomRow; r++) {
          if (!sil.rowValid[r]) continue;
          final y = (r / (hCount - 1)) * size.height;
          leftPts.add(Offset(sil.rowLeftNorm[r] * size.width, y));
          rightPts.add(Offset(sil.rowRightNorm[r] * size.width, y));
        }
        if (leftPts.length >= 2) {
          final path = Path()..moveTo(leftPts.first.dx, leftPts.first.dy);
          for (var i = 1; i < leftPts.length; i++) {
            path.lineTo(leftPts[i].dx, leftPts[i].dy);
          }
          for (var i = rightPts.length - 1; i >= 0; i--) {
            path.lineTo(rightPts[i].dx, rightPts[i].dy);
          }
          path.close();

          canvas.drawPath(
            path,
            Paint()
              ..color = contourColor.withValues(alpha: 0.12)
              ..style = PaintingStyle.fill,
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = contourColor.withValues(alpha: 0.82)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }
      }

      final bbox = det.boundingBox;
      if (bbox != null) {
        final rect = Rect.fromLTRB(
          bbox.left * size.width - 5,
          bbox.top * size.height - 5,
          bbox.right * size.width + 5,
          bbox.bottom * size.height + 5,
        );
        final cornerLen = math.min(20.0, rect.shortestSide * 0.22);
        final bp = Paint()
          ..color = contourColor.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round;

        canvas.drawLine(rect.topLeft, rect.topLeft + Offset(cornerLen, 0), bp);
        canvas.drawLine(rect.topLeft, rect.topLeft + Offset(0, cornerLen), bp);
        canvas.drawLine(rect.topRight, rect.topRight + Offset(-cornerLen, 0), bp);
        canvas.drawLine(rect.topRight, rect.topRight + Offset(0, cornerLen), bp);
        canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(cornerLen, 0), bp);
        canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(0, -cornerLen), bp);
        canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(-cornerLen, 0), bp);
        canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(0, -cornerLen), bp);
      }
    } else if (showObjectReticle) {
      final fc = Offset(focusPoint.x * size.width, focusPoint.y * size.height);
      final r = math.min(size.width, size.height) * 0.13;
      final rp = Paint()
        ..color = Colors.white.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(fc, r, rp);
      canvas.drawLine(fc + const Offset(-9, 0), fc + const Offset(9, 0), rp);
      canvas.drawLine(fc + const Offset(0, -9), fc + const Offset(0, 9), rp);
    }

    // Özellik noktaları (sadeleştirilmiş yoğunluk)
    final ptPaint = Paint()..color = featureColor.withValues(alpha: 0.72);
    final haloPaint = Paint()
      ..color = featureColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final pt in sparseFeatures) {
      final center = Offset(pt.x * size.width, pt.y * size.height);
      canvas.drawCircle(center, 2.2, ptPaint);
      canvas.drawCircle(center, 4.8, haloPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArViewportOverlayPainter oldDelegate) =>
      oldDelegate.groundDetected != groundDetected ||
      oldDelegate.sparseFeatures != sparseFeatures ||
      oldDelegate.detection != detection ||
      oldDelegate.focusPoint != focusPoint;
}
