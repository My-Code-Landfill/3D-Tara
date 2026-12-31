import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_settings.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/math/dsm_volume_engine.dart';
import '../../core/math/marching_squares.dart';
import '../../core/models/geometry_types.dart';
import '../../core/models/scan_record.dart';
import '../../core/models/volume_result.dart';
import '../../core/theme/eg_tema.dart';
import 'widgets/dsm_viewer_painter.dart';

/// Etkileşimli 3D & 2D Plan İnceleyici (Inspector) + Manuel Etek Düzenleyici (Toe Editor).
class InspectorScreen extends StatefulWidget {
  final ScanRecord record;
  final List<MeasuredPoint3D>? sourcePoints;
  final InspectorOverlayLayer initialOverlayLayer;
  final double? initialContourInterval;
  final AppStrings strings;
  final ValueChanged<VolumeResult>? onResultUpdated;

  const InspectorScreen({
    super.key,
    required this.record,
    this.sourcePoints,
    this.initialOverlayLayer = InspectorOverlayLayer.height,
    this.initialContourInterval,
    this.strings = const AppStrings(AppLanguage.tr),
    this.onResultUpdated,
  });

  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  late VolumeResult _result;
  late List<ContourLine> _contours;

  InspectorCameraMode _cameraMode = InspectorCameraMode.view3d;
  InspectorOverlayLayer _overlayLayer = InspectorOverlayLayer.height;
  double? _selectedContourInterval; // null = OTO
  double _yaw = 0.65;
  double _pitch = 0.55;
  double _zoom = 1.0;
  double _scaleStartZoom = 1.0;
  Offset _lastFocalPoint = Offset.zero;

  bool _toeEditMode = false;
  int? _draggingVertexIdx;
  Size _canvasSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _result = widget.record.result!;
    _overlayLayer = widget.initialOverlayLayer;
    _selectedContourInterval = widget.initialContourInterval;
    _rebuildContours();
  }

  void _rebuildContours() {
    _contours = MarchingSquaresContourGenerator.generate(
      _result,
      intervalMeters: _selectedContourInterval,
    );
  }

  double get _effectiveInterval =>
      _selectedContourInterval ??
      MarchingSquaresContourGenerator.selectAutoInterval(
        _result.maxHeightMeters,
      );

  void _cycleContourInterval() {
    setState(() {
      if (widget.record.mode.isObjectScale) {
        if (_selectedContourInterval == null) {
          _selectedContourInterval = 0.02;
        } else if (_selectedContourInterval == 0.02) {
          _selectedContourInterval = 0.05;
        } else if (_selectedContourInterval == 0.05) {
          _selectedContourInterval = 0.10;
        } else {
          _selectedContourInterval = null;
        }
      } else {
        if (_selectedContourInterval == null) {
          _selectedContourInterval = 0.25;
        } else if (_selectedContourInterval == 0.25) {
          _selectedContourInterval = 0.50;
        } else if (_selectedContourInterval == 0.50) {
          _selectedContourInterval = 1.0;
        } else {
          _selectedContourInterval = null;
        }
      }
      _rebuildContours();
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _scaleStartZoom = _zoom;
    _lastFocalPoint = details.localFocalPoint;
    if (!_toeEditMode || _cameraMode != InspectorCameraMode.top) return;
    final t = DsmViewerPainter.computeTopTransform(_result, _canvasSize);
    int? nearest;
    double bestDist = 26.0;
    for (var i = 0; i < _result.toePolygon.length; i++) {
      final pt = DsmViewerPainter.worldToTopScreen(_result.toePolygon[i], t);
      final d = (pt - details.localFocalPoint).distance;
      if (d < bestDist) {
        bestDist = d;
        nearest = i;
      }
    }
    setState(() => _draggingVertexIdx = nearest);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    final delta = details.localFocalPoint - _lastFocalPoint;
    _lastFocalPoint = details.localFocalPoint;

    if (_cameraMode == InspectorCameraMode.view3d && !_toeEditMode) {
      setState(() {
        if (details.pointerCount >= 2 || (details.scale - 1.0).abs() > 0.02) {
          _zoom = (_scaleStartZoom * details.scale).clamp(0.75, 2.5);
        } else {
          _yaw += delta.dx * 0.01;
          _pitch = (_pitch + delta.dy * 0.01).clamp(0.15, 1.35);
        }
      });
      return;
    }

    if (_cameraMode == InspectorCameraMode.side &&
        (details.pointerCount >= 2 || (details.scale - 1.0).abs() > 0.02)) {
      setState(() {
        _zoom = (_scaleStartZoom * details.scale).clamp(0.75, 2.5);
      });
      return;
    }

    if (_toeEditMode &&
        _cameraMode == InspectorCameraMode.top &&
        _draggingVertexIdx != null &&
        widget.sourcePoints != null &&
        widget.sourcePoints!.length >= 20 &&
        _draggingVertexIdx! < _result.toePolygon.length) {
      final t = DsmViewerPainter.computeTopTransform(_result, _canvasSize);
      final updatedWorld =
          DsmViewerPainter.topScreenToWorld(details.localFocalPoint, t);
      final updatedPoly = List<Vec2>.from(_result.toePolygon);
      updatedPoly[_draggingVertexIdx!] = updatedWorld;

      try {
        final recomputed = DsmVolumeEngine.recalculateWithEditedToePolygon(
          previous: _result,
          points: widget.sourcePoints!,
          editedToePolygon: updatedPoly,
        );

        setState(() {
          _result = recomputed;
          if (recomputed.toePolygon.length != updatedPoly.length) {
            _draggingVertexIdx = null;
          }
          _rebuildContours();
        });
        widget.onResultUpdated?.call(recomputed);
      } catch (_) {
        setState(() => _draggingVertexIdx = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final s = widget.strings;
    final isSmallObj = widget.record.mode.isObjectScale;
    final majorEvery = _effectiveInterval >= 1.0 ? 2 : 1;
    final intervalText = isSmallObj && _effectiveInterval < 0.25
        ? '${(_effectiveInterval * 100).toStringAsFixed(0)} cm'
        : '${_effectiveInterval.toStringAsFixed(2)} m';
    final intervalLabel =
        _selectedContourInterval == null ? 'Oto $intervalText' : intervalText;
    final liters = _result.primaryVolumeM3 * 1000.0;
    final gridMm = (_result.gridResolutionMeters * 1000).round();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.record.title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            Text(
              '${DateFormat('dd.MM.yyyy HH:mm').format(widget.record.capturedAt)} · ${s.basePlaneLabel}',
              style: TextStyle(fontSize: 11.5, color: eg.text2),
            ),
          ],
        ),
        actions: [
          if (widget.sourcePoints != null && widget.sourcePoints!.length >= 20)
            TextButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _toeEditMode = !_toeEditMode;
                  if (_toeEditMode) {
                    _cameraMode = InspectorCameraMode.top;
                  }
                });
              },
              icon: Icon(
                _toeEditMode ? Icons.check : Icons.edit_location_alt_outlined,
                size: 18,
                color: _toeEditMode ? eg.ok : eg.accentText,
              ),
              label: Text(
                _toeEditMode ? s.finishEdit : s.editToe,
                style: TextStyle(
                  color: _toeEditMode ? eg.ok : eg.accentText,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: EgBosluk.x4,
              vertical: EgBosluk.x3,
            ),
            decoration: BoxDecoration(
              color: eg.surface,
              border: Border(bottom: BorderSide(color: eg.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSmallObj
                            ? '${liters.toStringAsFixed(2)} L'
                            : '${_result.primaryVolumeM3.toStringAsFixed(2)} m³',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: eg.accentText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        isSmallObj
                            ? '${(liters * 1000).toStringAsFixed(0)} cm³ · '
                                '${(_result.lengthMeters * 100).toStringAsFixed(1)}×${(_result.widthMeters * 100).toStringAsFixed(1)}×${(_result.maxHeightMeters * 100).toStringAsFixed(1)} cm'
                            : '± ${_result.confidence.volumeUncertaintyM3.toStringAsFixed(2)} m³ · '
                                '${_result.estimatedMetricTons(widget.record.material.densityTonPerM3).toStringAsFixed(1)} t',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: eg.text2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: EgBosluk.x2),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        isSmallObj
                            ? '$gridMm mm DSM · $intervalText eğri'
                            : '${_effectiveInterval.toStringAsFixed(2)} m eğriler · her $majorEvery m\'de kalın',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: eg.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.measuredShort}: %${_result.confidence.measuredPercent.toStringAsFixed(0)} · '
                        '${s.unmeasuredShort}: %${_result.confidence.unmeasuredPercent.toStringAsFixed(0)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: eg.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (_toeEditMode)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: EgBosluk.x4,
                vertical: EgBosluk.x2,
              ),
              color: eg.accent.withValues(alpha: 0.14),
              child: Text(
                s.toeEditBanner,
                style: TextStyle(
                  color: eg.accentText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),

          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _canvasSize = constraints.biggest;
                return Stack(
                  children: [
                    GestureDetector(
                      onScaleStart: _handleScaleStart,
                      onScaleUpdate: _handleScaleUpdate,
                      onScaleEnd: (_) =>
                          setState(() => _draggingVertexIdx = null),
                      child: CustomPaint(
                        painter: DsmViewerPainter(
                          result: _result,
                          contours: _contours,
                          cameraMode: _cameraMode,
                          overlayLayer: _overlayLayer,
                          yawRadians: _yaw,
                          pitchRadians: _pitch,
                          zoomFactor: _zoom,
                          toeEditMode: _toeEditMode,
                          selectedVertexIndex: _draggingVertexIdx,
                          colors: eg,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    // Yakınlaştırma / uzaklaştırma kontrolleri (3D ve Yan kesit için)
                    if (_cameraMode != InspectorCameraMode.top)
                      Positioned(
                        right: EgBosluk.x3,
                        bottom: EgBosluk.x3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: eg.surface.withValues(alpha: 0.9),
                            borderRadius:
                                BorderRadius.circular(EgYaricap.kucuk),
                            border: Border.all(color: eg.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: s.zoomOut,
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                icon: Icon(Icons.remove, size: 18, color: eg.text),
                                onPressed: () => setState(
                                  () => _zoom = (_zoom - 0.25).clamp(0.75, 2.5),
                                ),
                              ),
                              InkWell(
                                onTap: () => setState(() => _zoom = 1.0),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: EgBosluk.x1,
                                  ),
                                  child: Text(
                                    '%${(_zoom * 100).round()}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: eg.text2,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: s.zoomIn,
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                icon: Icon(Icons.add, size: 18, color: eg.text),
                                onPressed: () => setState(
                                  () => _zoom = (_zoom + 0.25).clamp(0.75, 2.5),
                                ),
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

          Container(
            padding: const EdgeInsets.fromLTRB(
              EgBosluk.x3,
              EgBosluk.x3,
              EgBosluk.x3,
              EgBosluk.x4,
            ),
            decoration: BoxDecoration(
              color: eg.surface,
              border: Border(top: BorderSide(color: eg.border)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _controlChip(
                        label: s.topView,
                        active: _cameraMode == InspectorCameraMode.top,
                        eg: eg,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _cameraMode = InspectorCameraMode.top);
                        },
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      _controlChip(
                        label: s.sideView,
                        active: _cameraMode == InspectorCameraMode.side,
                        eg: eg,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _toeEditMode = false;
                            _cameraMode = InspectorCameraMode.side;
                          });
                        },
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      _controlChip(
                        label: '3D',
                        active: _cameraMode == InspectorCameraMode.view3d,
                        eg: eg,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _toeEditMode = false;
                            _cameraMode = InspectorCameraMode.view3d;
                          });
                        },
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      Expanded(
                        child: _controlChip(
                          label: intervalLabel,
                          active: _selectedContourInterval != null,
                          eg: eg,
                          accent: eg.info,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _cycleContourInterval();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: EgBosluk.x2),
                  Row(
                    children: [
                      Expanded(
                        child: _controlChip(
                          label: s.heightLayer,
                          active: _overlayLayer == InspectorOverlayLayer.height,
                          eg: eg,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() =>
                                _overlayLayer = InspectorOverlayLayer.height);
                          },
                        ),
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      Expanded(
                        child: _controlChip(
                          label: s.confidenceLayer,
                          active:
                              _overlayLayer == InspectorOverlayLayer.confidence,
                          eg: eg,
                          accent: eg.ok,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _overlayLayer =
                                InspectorOverlayLayer.confidence);
                          },
                        ),
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      Expanded(
                        child: _controlChip(
                          label: s.photoLayer,
                          active: _overlayLayer == InspectorOverlayLayer.photo,
                          eg: eg,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() =>
                                _overlayLayer = InspectorOverlayLayer.photo);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlChip({
    required String label,
    required bool active,
    required EgRenkler eg,
    required VoidCallback onTap,
    Color? accent,
  }) {
    final activeColor = accent ?? eg.accentText;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(
          horizontal: EgBosluk.x3,
          vertical: EgBosluk.x2,
        ),
        decoration: BoxDecoration(
          color: active ? activeColor.withValues(alpha: 0.16) : eg.raised,
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          border: Border.all(
            color: active ? activeColor : eg.borderControl,
            width: 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: active ? activeColor : eg.text,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }
}
