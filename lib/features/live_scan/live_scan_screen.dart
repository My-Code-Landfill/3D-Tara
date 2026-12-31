import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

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
import '../../core/models/live_mesh_3d.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/volume_result.dart';
import '../../core/theme/eg_tema.dart';
import '../scan/camera_frame_decoder.dart';
import 'widgets/live_3d_mesh_painter.dart';

/// Tamamlanan Canlı 3B Tarama paketi.
class CompletedLiveScan {
  final String id;
  final DateTime capturedAt;
  final DepthSensorType sensorType;
  final LiveMesh3D mesh;
  final VolumeResult result;
  final List<MeasuredPoint3D> pointCloud;
  final String? referencePhotoPath;

  const CompletedLiveScan({
    required this.id,
    required this.capturedAt,
    required this.sensorType,
    required this.mesh,
    required this.result,
    required this.pointCloud,
    this.referencePhotoPath,
  });
}

/// 3DTARA Gerçek Zamanlı Canlı 3B Tarama Ekranı.
///
/// İki aşamalı "Önce Nesneyi Algıla & Kilitle → Sonra Tara" akışı:
/// 1. Kamera açıldığında algısal CIE-Lab segmentasyonu ve 2B bağlantılı bileşen analizi ile
///    gerçek ön plan nesnesini (gölge/duvar/masa ayrımıyla) algılar ve ekranda birebir
///    (`BoxFit.cover` hizalı) kontur + köşe çerçevesiyle gösterir. Kullanıcı nesneye dokunarak
///    doğrudan hedef seçebilir.
/// 2. Nesne kararlı biçimde kilitlendiğinde (veya kullanıcı kayıt düğmesine bastığında nesne
///    kilitlenir kilitlenmez otomatik olarak) 3B görsel kabuk + RGB doku füzyonuna başlar.
/// 3. Tarama sırasında nesne kadrajdan çıkarsa 3B füzyonu duraklatarak modelin arka planla
///    bozulmasını önler.
class LiveScanScreen extends StatefulWidget {
  final DepthSensorType sensorType;
  final AppStrings strings;
  final bool keepScreenAwake;
  final void Function(CompletedLiveScan completed) onComplete;

  const LiveScanScreen({
    super.key,
    required this.sensorType,
    required this.strings,
    this.keepScreenAwake = true,
    required this.onComplete,
  });

  @override
  State<LiveScanScreen> createState() => _LiveScanScreenState();
}

class _LiveScanScreenState extends State<LiveScanScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  int _sensorOrientation = 90;
  bool _cameraInitializing = true;
  bool _permissionDenied = false;
  bool _permissionPermanentlyDenied = false;
  String? _cameraError;

  final Live3DReconstructionEngine _engine = Live3DReconstructionEngine();
  LiveReconstructionSnapshot? _snapshot;

  bool _isRecording = false;

  /// Kullanıcı nesne henüz kilitlenmeden kayıt düğmesine bastıysa, kilitlenir kilitlenmez
  /// taramayı otomatik başlatır.
  bool _pendingAutoStart = false;
  bool _finishing = false;
  bool _splitStudioPreview = false;
  LiveRenderStyle _previewStyle = LiveRenderStyle.textured;
  double _previewYaw = 0.52;
  double _previewPitch = 0.24;

  /// `LayoutBuilder` ile ölçülen canlı kamera alanı boyutu (1:1 `BoxFit.cover` kırpma için).
  Size _cameraViewportSize = Size.zero;

  DateTime _lastFrameTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _processingFrame = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.keepScreenAwake) {
      WakelockPlus.enable().catchError((_) {});
    }
    _initCamera();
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

  void _onCameraImage(CameraImage image) {
    if (_processingFrame || _finishing) return;
    final now = DateTime.now();
    // Kayıt sırasında ~8 FPS, nesne algılama aşamasında ~6 FPS hızlı kilitleme
    final minIntervalMs = (_isRecording || _pendingAutoStart) ? 120 : 165;
    if (now.difference(_lastFrameTime).inMilliseconds < minIntervalMs) return;
    _lastFrameTime = now;

    _processingFrame = true;
    try {
      final rgbFrame = _decodeCameraImage(image);
      if (rgbFrame == null) return;

      if (_isRecording) {
        final snap = _engine.processFrame(
          rgbFrame,
          requireObjectLock: true,
        );
        if (!mounted) return;
        setState(() {
          _snapshot = snap;
          if (!snap.metrics.cameraStationary && !snap.metrics.trackingLost) {
            _previewYaw = snap.metrics.currentAzimuthRadians + 0.45;
          }
        });
      } else {
        // AŞAMA 1: Önce nesneyi algıla, kararlılığını doğrula ve kilitle!
        var snap = _engine.detectOnlyFrame(rgbFrame);

        // Kullanıcı kayıt düğmesine bastıysa ve nesne kilitlendiyse ANINDA taramaya geç!
        if (_pendingAutoStart && _engine.isObjectLocked) {
          _pendingAutoStart = false;
          _isRecording = true;
          snap = _engine.processFrame(
            rgbFrame,
            requireObjectLock: true,
          );
        }

        if (!mounted) return;
        setState(() {
          _snapshot = snap;
          if (_isRecording) {
            _previewYaw = snap.metrics.currentAzimuthRadians + 0.45;
          }
        });
      }
    } finally {
      _processingFrame = false;
    }
  }

  LiveRgbFrame? _decodeCameraImage(CameraImage image) {
    return CameraFrameDecoder.decodeCameraImage(
      image: image,
      sensorOrientation: _sensorOrientation,
      previewSize: _cameraController?.value.previewSize,
      viewportSize: _cameraViewportSize,
    );
  }

  /// Kullanıcı kamera görüntüsünde doğrudan bir nesneye dokunduğunda o nesneyi hedef alır.
  void _onCameraTapDown(TapDownDetails details, Size viewSize) {
    if (viewSize.width <= 1 || viewSize.height <= 1 || _finishing) return;
    HapticFeedback.selectionClick();
    final nx = (details.localPosition.dx / viewSize.width).clamp(0.12, 0.88);
    final ny = (details.localPosition.dy / viewSize.height).clamp(0.12, 0.88);

    // Donanım oto-odak + pozlamayı da dokunulan nesneye yönlendir
    final ctrl = _cameraController;
    if (ctrl != null && ctrl.value.isInitialized) {
      ctrl.setFocusPoint(Offset(nx, ny)).catchError((_) {});
      ctrl.setExposurePoint(Offset(nx, ny)).catchError((_) {});
    }

    setState(() {
      _engine.setFocusPoint(nx, ny, relock: !_isRecording);
    });
  }

  void _toggleRecording() {
    HapticFeedback.mediumImpact();
    if (_isRecording) {
      // Kaydı duraklat
      setState(() {
        _isRecording = false;
        _pendingAutoStart = false;
      });
      return;
    }

    if (_pendingAutoStart) {
      // Otomatik başlatma beklemesini iptal et
      setState(() => _pendingAutoStart = false);
      return;
    }

    // İKİ AŞAMALI KORUMA:
    // Nesne zaten kilitlendiyse anında 3B taramaya başla;
    // henüz kilitlenmediyse önce nesneyi algıla & kilitle, kilitlendiği anda otomatik başlat!
    if (_engine.isObjectLocked) {
      setState(() {
        _isRecording = true;
        _pendingAutoStart = false;
      });
    } else {
      setState(() {
        _pendingAutoStart = true;
      });
    }
  }

  void _redetectObject() {
    if (_finishing) return;
    setState(() {
      _isRecording = false;
      _pendingAutoStart = false;
      _engine.resetObjectLock();
    });
  }

  void _cyclePreviewStyle() {
    HapticFeedback.selectionClick();
    setState(() {
      _previewStyle = switch (_previewStyle) {
        LiveRenderStyle.textured => LiveRenderStyle.clay,
        LiveRenderStyle.clay => LiveRenderStyle.wireframe,
        LiveRenderStyle.wireframe => LiveRenderStyle.textured,
        LiveRenderStyle.sideBySide => LiveRenderStyle.textured,
      };
    });
  }

  void _resetLiveScan() {
    setState(() {
      _isRecording = false;
      _pendingAutoStart = false;
      _engine.reset();
      _snapshot = null;
      _previewYaw = 0.52;
      _previewPitch = 0.24;
    });
  }

  Future<void> _finishAndSave() async {
    if (_finishing || _engine.capturedFrames < 1) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _finishing = true;
      _isRecording = false;
      _pendingAutoStart = false;
    });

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
          'live_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await File(xFile.path).copy(dest);
        savedPhotoPath = dest;
      } catch (_) {
        // Referans fotoğraf alınamazsa 3B model kaydı devam eder.
      }
    }

    final finalized = _engine.finalizeResult(sensorType: widget.sensorType);
    final completed = CompletedLiveScan(
      id: 'live_${DateTime.now().millisecondsSinceEpoch}',
      capturedAt: DateTime.now(),
      sensorType: widget.sensorType,
      mesh: finalized.mesh,
      result: finalized.result,
      pointCloud: finalized.pointCloud,
      referencePhotoPath: savedPhotoPath,
    );

    if (mounted) {
      widget.onComplete(completed);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.keepScreenAwake) {
      WakelockPlus.disable().catchError((_) {});
    }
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
    final snap = _snapshot;
    final metrics = snap?.metrics;
    final detection = snap?.detection;
    final hasModel = snap != null && !snap.mesh.isEmpty;
    final detState = detection?.state ?? ObjectDetectionState.searching;

    return Scaffold(
      backgroundColor: EgRenkler.dark.bg,
      body: Column(
        children: [
          // Üst bölüm: Canlı Kamera + Birebir Hizalı Nesne Algılama Konturu + Yüzen 3B Önizleme
          Expanded(
            flex: _splitStudioPreview ? 5 : 10,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _cameraViewportSize = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildCameraLayer(eg, s),

                    // Dokunarak nesne seçme + Canlı nesne konturu + köşe çerçevesi + 360° halka
                    if (!_permissionDenied && _cameraError == null)
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: (d) =>
                            _onCameraTapDown(d, _cameraViewportSize),
                        child: CustomPaint(
                          painter: _LiveScanHudOverlayPainter(
                            silhouette: snap?.silhouette,
                            detection: detection,
                            focusPoint: _engine.tracker.focusPoint,
                            sectorObserved: metrics?.sectorObserved ??
                                List<bool>.filled(
                                  Live3DReconstructionEngine.sectorCount,
                                  false,
                                ),
                            isRecording: _isRecording,
                            pendingAutoStart: _pendingAutoStart,
                            accentColor: eg.accent,
                            okColor: eg.ok,
                            warnColor: eg.warn,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),

                    // Üst çubuk + Yüzen Canlı 3B Model Önizleme Kartı
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.all(EgBosluk.x3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Sol üst: Kapat + Canlı 3B rozeti + Nesne kilidi durumu + Canlı metrik
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          IconButton(
                                            tooltip: s.cancel,
                                            style: IconButton.styleFrom(
                                              backgroundColor: EgRenkler.dark.bg
                                                  .withValues(alpha: 0.78),
                                              foregroundColor:
                                                  EgRenkler.dark.text,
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
                                                    .withValues(alpha: 0.80),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                  EgYaricap.kucuk,
                                                ),
                                                border: Border.all(
                                                  color: _isRecording
                                                      ? const Color(0xFFEF4444)
                                                      : (detState.isLocked
                                                          ? eg.ok
                                                          : eg.accent),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: _isRecording
                                                          ? const Color(
                                                              0xFFEF4444)
                                                          : (detState.isLocked
                                                              ? eg.ok
                                                              : eg.warn),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      s.liveScanTitle,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 12.5,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: EgBosluk.x2),
                                      // Nesne algılama & kilit durumu kapsülü
                                      if (!_permissionDenied &&
                                          _cameraError == null)
                                        _objectDetectionPill(
                                          detection: detection,
                                          eg: eg,
                                          s: s,
                                        ),
                                      const SizedBox(height: EgBosluk.x2),
                                      // Canlı hesap göstergesi (Hacim / Boyut / Kapsam)
                                      if (metrics != null &&
                                          metrics.capturedFrames > 0)
                                        _liveStatsPill(metrics, eg),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: EgBosluk.x2),
                                // Sağ üst: Yüzen Canlı 3B Model Kartı (Kil / Dokulu)
                                if (!_splitStudioPreview)
                                  _floating3DPreviewCard(snap, eg, s),
                              ],
                            ),
                            const Spacer(),

                            // Durum & rehber banner'ı
                            if (!_permissionDenied && _cameraError == null)
                              _buildLiveGuidanceBanner(
                                detState: detState,
                                detection: detection,
                                metrics: metrics,
                                hasModel: hasModel,
                                eg: eg,
                                s: s,
                              ),

                            // Alt stüdyo kamera kontrol çubuğu
                            if (!_permissionDenied &&
                                _cameraError == null &&
                                !_splitStudioPreview)
                              _buildBottomCaptureBar(
                                eg: eg,
                                s: s,
                                hasModel: hasModel,
                                isObjectLocked: detState.isLocked,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Alt bölünmüş canlı stüdyo paneli: Solda Kil 3B Model | Sağda Dokulu 3B Model
          if (_splitStudioPreview)
            Expanded(
              flex: 5,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFE5E7EB),
                  border: Border(
                    top: BorderSide(color: eg.accent, width: 1.5),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      color: EgRenkler.dark.surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: EgBosluk.x3,
                        vertical: EgBosluk.x1,
                      ),
                      child: Row(
                        children: [
                          Text(
                            s.studioClayTag,
                            style: TextStyle(
                              color: EgRenkler.dark.text2,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: EgBosluk.x2),
                          Expanded(
                            child: Text(
                              metrics != null && metrics.capturedFrames > 0
                                  ? '${metrics.volumeLiters.toStringAsFixed(2)} L · %${metrics.coveragePercent.toStringAsFixed(0)} · ${metrics.triangleCount} ${s.trianglesUnit}'
                                  : s.liveScanTitle,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: eg.accentText,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: EgBosluk.x2),
                          Text(
                            s.studioTexturedTag,
                            style: TextStyle(
                              color: EgRenkler.dark.text2,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onPanUpdate: (d) {
                          setState(() {
                            _previewYaw += d.delta.dx * 0.014;
                            _previewPitch = (_previewPitch + d.delta.dy * 0.01)
                                .clamp(-0.25, 1.10);
                          });
                        },
                        child: Row(
                          children: [
                            Expanded(
                              child: CustomPaint(
                                painter: Live3DMeshPainter(
                                  mesh: snap?.mesh ??
                                      const LiveMesh3D(
                                        positions: [],
                                        colorsArgb: [],
                                        indices: [],
                                        coveragePercent: 0,
                                        capturedFrames: 0,
                                      ),
                                  style: LiveRenderStyle.clay,
                                  yawRadians: _previewYaw,
                                  pitchRadians: _previewPitch,
                                  lightStudioBackground: true,
                                  showDimensionLabels: true,
                                  colors: eg,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Container(width: 1, color: const Color(0xFFCBD5E1)),
                            Expanded(
                              child: CustomPaint(
                                painter: Live3DMeshPainter(
                                  mesh: snap?.mesh ??
                                      const LiveMesh3D(
                                        positions: [],
                                        colorsArgb: [],
                                        indices: [],
                                        coveragePercent: 0,
                                        capturedFrames: 0,
                                      ),
                                  style: LiveRenderStyle.textured,
                                  yawRadians: _previewYaw,
                                  pitchRadians: _previewPitch,
                                  lightStudioBackground: true,
                                  showDimensionLabels: false,
                                  colors: eg,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Container(
                        color: EgRenkler.dark.bg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: EgBosluk.x4,
                          vertical: EgBosluk.x2,
                        ),
                        child: _buildBottomCaptureBar(
                          eg: eg,
                          s: s,
                          hasModel: hasModel,
                          isObjectLocked: detState.isLocked,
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

  Widget _objectDetectionPill({
    required ObjectDetectionResult? detection,
    required EgRenkler eg,
    required AppStrings s,
  }) {
    final st = detection?.state ?? ObjectDetectionState.searching;
    final confPct = ((detection?.confidence ?? 0.0) * 100).round();
    final lockPct = ((detection?.lockProgress ?? 0.0) * 100).round();

    final (IconData icon, Color color, String label) = switch (st) {
      ObjectDetectionState.searching => (
          Icons.center_focus_weak,
          eg.warn,
          s.searchingObject,
        ),
      ObjectDetectionState.stabilizing => (
          Icons.track_changes,
          eg.accentText,
          '${s.stabilizingObject} %$lockPct',
        ),
      ObjectDetectionState.locked => (
          Icons.center_focus_strong,
          eg.ok,
          '${s.objectLocked} (%$confPct)',
        ),
      ObjectDetectionState.trackingLost => (
          Icons.warning_amber_rounded,
          eg.danger,
          s.objectLost,
        ),
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: EgBosluk.x2 + 2,
              vertical: EgBosluk.x1 + 1,
            ),
            decoration: BoxDecoration(
              color: EgRenkler.dark.bg.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(EgYaricap.kucuk),
              border: Border.all(color: color.withValues(alpha: 0.80)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (st.isLocked && !_isRecording) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: s.redetectObject,
            child: InkWell(
              onTap: _redetectObject,
              borderRadius: BorderRadius.circular(EgYaricap.kucuk),
              child: Container(
                constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: EgRenkler.dark.bg.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                  border: Border.all(color: EgRenkler.dark.borderControl),
                ),
                child: Icon(
                  Icons.my_location,
                  size: 16,
                  color: EgRenkler.dark.text2,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLiveGuidanceBanner({
    required ObjectDetectionState detState,
    required ObjectDetectionResult? detection,
    required LiveScanMetrics? metrics,
    required bool hasModel,
    required EgRenkler eg,
    required AppStrings s,
  }) {
    String? text;
    Color borderColor = EgRenkler.dark.border;
    Color textColor = EgRenkler.dark.text;

    if (_isRecording && (metrics?.trackingLost ?? false)) {
      text = s.isTr
          ? 'Nesne kadrajdan çıktı — 3B işleme geçici duraklatıldı, nesneyi tekrar ortalayın.'
          : 'Object out of frame — 3D fusion paused, re-center the object.';
      borderColor = eg.danger;
      textColor = eg.danger;
    } else if (_isRecording &&
        (metrics?.cameraStationary ?? false) &&
        (metrics?.coveragePercent ?? 0) < 90) {
      text = s.isTr
          ? 'Yeni açı yakalamak için nesnenin etrafında yavaşça dönün.'
          : 'Orbit slowly around the object to capture new angles.';
      borderColor = eg.warn;
      textColor = eg.warn;
    } else if (_pendingAutoStart && !detState.isLocked) {
      text = s.waitingForObjectLock;
      borderColor = eg.accent;
      textColor = eg.accentText;
    } else if (!_isRecording && !hasModel) {
      text = detection != null
          ? (s.isTr ? detection.statusHintTr : detection.statusHintEn)
          : s.liveScanHint;
      borderColor = detState.isLocked ? eg.ok : EgRenkler.dark.border;
      textColor = detState.isLocked ? eg.ok : EgRenkler.dark.text;
    }

    if (text == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: EgBosluk.x2),
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x3,
        vertical: EgBosluk.x2,
      ),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(EgYaricap.kucuk),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: textColor,
          fontSize: 12.2,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _liveStatsPill(LiveScanMetrics m, EgRenkler eg) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x3,
        vertical: EgBosluk.x2,
      ),
      decoration: BoxDecoration(
        color: EgRenkler.dark.bg.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(EgYaricap.kucuk),
        border: Border.all(color: EgRenkler.dark.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${m.volumeLiters.toStringAsFixed(2)} L · ${m.volumeCm3.toStringAsFixed(0)} cm³',
            style: TextStyle(
              color: eg.accentText,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${(m.lengthMeters * 100).toStringAsFixed(1)}×${(m.widthMeters * 100).toStringAsFixed(1)}×${(m.heightMeters * 100).toStringAsFixed(1)} cm',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            'Kapsam: %${m.coveragePercent.toStringAsFixed(0)} · ${m.triangleCount} üçgen',
            style: TextStyle(
              color: m.coveragePercent >= 75 ? eg.ok : EgRenkler.dark.text2,
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _floating3DPreviewCard(
    LiveReconstructionSnapshot? snap,
    EgRenkler eg,
    AppStrings s,
  ) {
    return GestureDetector(
      onPanUpdate: (d) {
        setState(() {
          _previewYaw += d.delta.dx * 0.018;
          _previewPitch =
              (_previewPitch + d.delta.dy * 0.012).clamp(-0.25, 1.10);
        });
      },
      child: Container(
        width: 132,
        height: 162,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFFEAECEF),
          borderRadius: BorderRadius.circular(EgYaricap.orta),
          border: Border.all(
            color:
                _isRecording ? eg.accent : Colors.white.withValues(alpha: 0.7),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: Live3DMeshPainter(
                mesh: snap?.mesh ??
                    const LiveMesh3D(
                      positions: [],
                      colorsArgb: [],
                      indices: [],
                      coveragePercent: 0,
                      capturedFrames: 0,
                    ),
                style: _previewStyle,
                yawRadians: _previewYaw,
                pitchRadians: _previewPitch,
                lightStudioBackground: true,
                showTurntableRing: true,
                showDimensionLabels: false,
                colors: eg,
              ),
            ),
            Positioned(
              left: 6,
              top: 6,
              child: Tooltip(
                message: s.open3dStudio,
                child: InkWell(
                  onTap: _cyclePreviewStyle,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      s.isTr
                          ? _previewStyle.labelTr()
                          : _previewStyle.labelEn(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: Tooltip(
                message: s.splitStudioBtn,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _splitStudioPreview = true);
                  },
                  customBorder: const CircleBorder(),
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.compare_outlined,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            if (snap == null || snap.mesh.isEmpty)
              const Positioned(
                left: 6,
                right: 6,
                bottom: 8,
                child: Text(
                  'Canlı 3B\nönizleme',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomCaptureBar({
    required EgRenkler eg,
    required AppStrings s,
    required bool hasModel,
    required bool isObjectLocked,
  }) {
    final activeOrWaiting = _isRecording || _pendingAutoStart;

    return Padding(
      padding: const EdgeInsets.only(bottom: EgBosluk.x2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () {
                  setState(() => _splitStudioPreview = !_splitStudioPreview);
                },
                customBorder: const CircleBorder(),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _splitStudioPreview
                        ? eg.accent.withValues(alpha: 0.25)
                        : Colors.black.withValues(alpha: 0.45),
                    border: Border.all(
                      color: _splitStudioPreview ? eg.accent : Colors.white,
                      width: 2.2,
                    ),
                  ),
                  child: Icon(
                    _splitStudioPreview
                        ? Icons.fullscreen_exit
                        : Icons.view_column_outlined,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _splitStudioPreview ? s.fullscreenBtn : s.splitStudioBtn,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),

          // Merkez: İkonik Kırmızı Kayıt / Durdur düğmesi (nesne kilitli değilse önce kilitler)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: _finishing ? null : _toggleRecording,
                child: Container(
                  width: 74,
                  height: 74,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _pendingAutoStart
                          ? eg.accent
                          : (isObjectLocked ? eg.ok : Colors.white),
                      width: 3.5,
                    ),
                    color: Colors.black.withValues(alpha: 0.25),
                  ),
                  child: Center(
                    child: _pendingAutoStart
                        ? SizedBox(
                            width: 30,
                            height: 30,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: eg.accent,
                            ),
                          )
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: _isRecording ? 28 : 56,
                            height: _isRecording ? 28 : 56,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF233C),
                              borderRadius:
                                  BorderRadius.circular(_isRecording ? 8 : 28),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _isRecording
                    ? s.pauseLabel
                    : (_pendingAutoStart
                        ? s.detectingLabel
                        : (isObjectLocked ? s.startScanBtn : s.detectAndScanBtn)),
                style: TextStyle(
                  color: activeOrWaiting
                      ? eg.accentText
                      : (isObjectLocked ? eg.ok : Colors.white),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),

          // Sağ: Kaydet / Tamamla + Sıfırla
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasModel)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Tooltip(
                        message: s.resetScan,
                        child: InkWell(
                          onTap: _finishing ? null : _resetLiveScan,
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.50),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.6),
                                width: 1.5,
                              ),
                            ),
                            child: const Icon(
                              Icons.refresh,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  InkWell(
                    onTap: (hasModel && !_finishing) ? _finishAndSave : null,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasModel
                            ? eg.ok
                            : Colors.white.withValues(alpha: 0.16),
                        border: Border.all(
                          color: hasModel
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.35),
                          width: 2.0,
                        ),
                      ),
                      child: _finishing
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              Icons.check_rounded,
                              color: hasModel
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.45),
                              size: 26,
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                s.saveModel,
                style: TextStyle(
                  color: hasModel
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.45),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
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
              s.liveCameraInitializingMsg,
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
}

/// Canlı kamera görüntüsü üzerinde algılanan nesnenin birebir hizalı 2B konturunu,
/// köşe kilit çerçevesini, odak nişangâhını ve tabandaki 360° tarama halkasını çizer.
class _LiveScanHudOverlayPainter extends CustomPainter {
  final LiveFrameSilhouette? silhouette;
  final ObjectDetectionResult? detection;
  final Vec2 focusPoint;
  final List<bool> sectorObserved;
  final bool isRecording;
  final bool pendingAutoStart;
  final Color accentColor;
  final Color okColor;
  final Color warnColor;

  _LiveScanHudOverlayPainter({
    required this.silhouette,
    required this.detection,
    required this.focusPoint,
    required this.sectorObserved,
    required this.isRecording,
    required this.pendingAutoStart,
    required this.accentColor,
    required this.okColor,
    required this.warnColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final det = detection;
    final detState = det?.state ?? ObjectDetectionState.searching;
    final bbox = det?.boundingBox;

    // 1. Taban 360° tarama yörünge halkası (kilitlenen nesnenin tabanına hizalı!)
    final ringCenter = bbox != null
        ? Offset(
            bbox.centerX * size.width,
            (bbox.bottom * size.height).clamp(size.height * 0.45, size.height * 0.84),
          )
        : Offset(size.width * 0.5, size.height * 0.74);
    final ringRx = bbox != null
        ? (bbox.width * size.width * 0.62).clamp(size.width * 0.22, size.width * 0.42)
        : size.width * 0.34;
    final ringRy = ringRx * 0.32;
    final n = sectorObserved.length;

    for (var i = 0; i < n; i++) {
      final a0 = (2.0 * math.pi * i) / n;
      final a1 = (2.0 * math.pi * (i + 0.82)) / n;
      final p0 = Offset(
        ringCenter.dx + ringRx * math.cos(a0),
        ringCenter.dy + ringRy * math.sin(a0),
      );
      final p1 = Offset(
        ringCenter.dx + ringRx * math.cos(a1),
        ringCenter.dy + ringRy * math.sin(a1),
      );
      final observed = sectorObserved[i];
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..color = observed
              ? okColor.withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: isRecording ? 0.38 : 0.22)
          ..strokeWidth = observed ? 3.2 : 1.7
          ..strokeCap = StrokeCap.round,
      );
    }

    // 2. Nesne henüz bulunmadıysa veya aranıyorsa odak nişangâhı çiz
    if (!isRecording && (det == null || !det.hasObject)) {
      final fc = Offset(focusPoint.x * size.width, focusPoint.y * size.height);
      final r = math.min(size.width, size.height) * 0.14;
      final reticlePaint = Paint()
        ..color = (pendingAutoStart ? accentColor : Colors.white)
            .withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawCircle(fc, r, reticlePaint);
      canvas.drawLine(fc + const Offset(-10, 0), fc + const Offset(10, 0), reticlePaint);
      canvas.drawLine(fc + const Offset(0, -10), fc + const Offset(0, 10), reticlePaint);
      return;
    }

    final sil = silhouette;
    if (sil == null || !sil.hasObject) return;
    final hCount = sil.rowValid.length;
    if (hCount < 4) return;

    final contourColor = switch (detState) {
      ObjectDetectionState.locked => okColor,
      ObjectDetectionState.stabilizing => accentColor,
      ObjectDetectionState.trackingLost => warnColor,
      ObjectDetectionState.searching => accentColor,
    };

    // 3. Canlı algılanan nesnenin kapalı siluet konturu + yarı saydam dolgu
    final leftPts = <Offset>[];
    final rightPts = <Offset>[];
    for (var r = sil.topRow; r <= sil.bottomRow; r++) {
      if (!sil.rowValid[r]) continue;
      final y = (r / (hCount - 1)) * size.height;
      leftPts.add(Offset(sil.rowLeftNorm[r] * size.width, y));
      rightPts.add(Offset(sil.rowRightNorm[r] * size.width, y));
    }

    if (leftPts.length >= 2) {
      final hullPath = Path()..moveTo(leftPts.first.dx, leftPts.first.dy);
      for (var i = 1; i < leftPts.length; i++) {
        hullPath.lineTo(leftPts[i].dx, leftPts[i].dy);
      }
      for (var i = rightPts.length - 1; i >= 0; i--) {
        hullPath.lineTo(rightPts[i].dx, rightPts[i].dy);
      }
      hullPath.close();

      canvas.drawPath(
        hullPath,
        Paint()
          ..color = contourColor.withValues(alpha: isRecording ? 0.10 : 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        hullPath,
        Paint()
          ..color = contourColor.withValues(alpha: isRecording ? 0.85 : 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      // Kayıt sırasında nesne üzerinde yatay 3B tarama dilim eğrileri çiz
      if (isRecording) {
        final slicePaint = Paint()
          ..color = contourColor.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1;
        for (var i = 0; i < leftPts.length; i += 4) {
          final l = leftPts[i];
          final r = rightPts[i];
          final midX = (l.dx + r.dx) * 0.5;
          final arch = (r.dx - l.dx) * 0.08;
          final slicePath = Path()
            ..moveTo(l.dx, l.dy)
            ..quadraticBezierTo(midX, l.dy + arch, r.dx, r.dy);
          canvas.drawPath(slicePath, slicePaint);
        }
      }
    }

    // 4. Köşe kilit çerçevesi (Bounding Box Corner Brackets) + kilitlenme ilerleme çemberi
    if (bbox != null) {
      final rect = Rect.fromLTRB(
        bbox.left * size.width - 6,
        bbox.top * size.height - 6,
        bbox.right * size.width + 6,
        bbox.bottom * size.height + 6,
      );
      final cornerLen = math.min(22.0, rect.shortestSide * 0.22);
      final bracketPaint = Paint()
        ..color = contourColor.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;

      // Sol üst
      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(cornerLen, 0), bracketPaint);
      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(0, cornerLen), bracketPaint);
      // Sağ üst
      canvas.drawLine(rect.topRight, rect.topRight + Offset(-cornerLen, 0), bracketPaint);
      canvas.drawLine(rect.topRight, rect.topRight + Offset(0, cornerLen), bracketPaint);
      // Sol alt
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(cornerLen, 0), bracketPaint);
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(0, -cornerLen), bracketPaint);
      // Sağ alt
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(-cornerLen, 0), bracketPaint);
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(0, -cornerLen), bracketPaint);

      // Stabilizasyon aşamasında merkezde kilit ilerleme halkası
      if (detState == ObjectDetectionState.stabilizing && det != null) {
        final c = rect.center;
        final progRect = Rect.fromCircle(center: c, radius: 22);
        canvas.drawCircle(
          c,
          22,
          Paint()
            ..color = Colors.black.withValues(alpha: 0.35)
            ..style = PaintingStyle.fill,
        );
        canvas.drawArc(
          progRect,
          -math.pi / 2,
          2.0 * math.pi * det.lockProgress,
          false,
          Paint()
            ..color = accentColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LiveScanHudOverlayPainter oldDelegate) => true;
}
