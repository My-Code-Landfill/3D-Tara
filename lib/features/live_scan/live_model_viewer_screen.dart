import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/config/app_settings.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/models/live_mesh_3d.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/scan_record.dart';
import '../../core/theme/eg_tema.dart';
import '../reporting/model_3d_exporter.dart';
import 'widgets/live_3d_mesh_painter.dart';

/// Canlı 3B Tarama Stüdyo İnceleyici Ekranı.
///
/// - Referans görseldeki gibi:
///   - **Dokulu** (gerçek kamera RGB dokulu 3B model),
///   - **Kil** (stüdyo ışıklı mat gri 3B heykel ağı),
///   - **Yan Yana** (solda Kil | sağda Dokulu senkron dönen 3B karşılaştırma),
///   - **Kafes** (üçgen ağ topolojisi).
/// - 360° dokunmatik döndürme, yakınlaştırma, otomatik döner tabla ve 5 format 3D ihracat.
class LiveModelViewerScreen extends StatefulWidget {
  final ScanRecord record;
  final LiveRenderStyle initialStyle;
  final AppStrings strings;

  const LiveModelViewerScreen({
    super.key,
    required this.record,
    this.initialStyle = LiveRenderStyle.sideBySide,
    this.strings = const AppStrings(AppLanguage.tr),
  });

  @override
  State<LiveModelViewerScreen> createState() => _LiveModelViewerScreenState();
}

class _LiveModelViewerScreenState extends State<LiveModelViewerScreen> {
  late LiveRenderStyle _style;
  double _yaw = 0.52;
  double _pitch = 0.24;
  double _zoom = 1.0;
  double _scaleStartZoom = 1.0;
  Offset _lastFocalPoint = Offset.zero;
  bool _lightStudio = true;
  bool _autoRotate = false;
  bool _busyExport = false;
  Timer? _rotateTimer;

  @override
  void initState() {
    super.initState();
    _style = widget.initialStyle;
  }

  void _toggleAutoRotate() {
    HapticFeedback.selectionClick();
    setState(() => _autoRotate = !_autoRotate);
    _rotateTimer?.cancel();
    if (_autoRotate) {
      _rotateTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
        if (!mounted) return;
        setState(() => _yaw += 0.025);
      });
    }
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final s = widget.strings;
    final mesh = widget.record.liveMesh;
    if (mesh == null || mesh.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.record.title)),
        body: const Center(
          child: Text('Bu tarama için canlı 3B model verisi bulunamadı.'),
        ),
      );
    }

    final bounds = mesh.computeBounds();
    final volM3 = mesh.computeVolumeM3();
    final volLiters = volM3 * 1000.0;
    final areaCm2 = mesh.computeSurfaceAreaM2() * 1e4;
    final verdict = widget.record.result?.confidence.verdict ??
        ScanVerdict.usableScan;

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
              '${DateFormat('dd.MM.yyyy HH:mm').format(widget.record.capturedAt)} · ${s.live3dModelSubtitle}',
              style: TextStyle(fontSize: 11.5, color: eg.text2),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _lightStudio ? s.darkStudioTooltip : s.lightStudioTooltip,
            icon: Icon(
              _lightStudio ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              color: eg.text2,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _lightStudio = !_lightStudio);
            },
          ),
          IconButton(
            tooltip: _autoRotate ? s.stopRotateTooltip : s.autoRotateTooltip,
            icon: Icon(
              _autoRotate ? Icons.pause_circle_outline : Icons.threesixty,
              color: _autoRotate ? eg.accentText : eg.text2,
            ),
            onPressed: _toggleAutoRotate,
          ),
          IconButton(
            tooltip: s.export3dModel,
            icon: Icon(Icons.ios_share, color: eg.accentText),
            onPressed: _busyExport ? null : _showExportSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          // Canlı hesaplanmış 3B geometri ve hacim şeridi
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
                        '${volLiters.toStringAsFixed(2)} L',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: eg.accentText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        '${(volLiters * 1000).toStringAsFixed(0)} cm³ · Alan: ${areaCm2.toStringAsFixed(0)} cm²',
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
                        '${(bounds.sizeX * 100).toStringAsFixed(1)} × ${(bounds.sizeY * 100).toStringAsFixed(1)} × ${(bounds.sizeZ * 100).toStringAsFixed(1)} cm',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: eg.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        '${mesh.triangleCount} üçgen · %${mesh.coveragePercent.toStringAsFixed(0)} · ${verdict.badgeTr}',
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

          // Etkileşimli 3B Stüdyo Görüntüleme Alanı
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onScaleStart: (d) {
                    _scaleStartZoom = _zoom;
                    _lastFocalPoint = d.localFocalPoint;
                  },
                  onScaleUpdate: (d) {
                    final delta = d.localFocalPoint - _lastFocalPoint;
                    _lastFocalPoint = d.localFocalPoint;
                    setState(() {
                      if (d.pointerCount >= 2 || (d.scale - 1.0).abs() > 0.02) {
                        _zoom = (_scaleStartZoom * d.scale).clamp(0.6, 2.4);
                      } else {
                        _yaw += delta.dx * 0.012;
                        _pitch = (_pitch + delta.dy * 0.01).clamp(-0.35, 1.25);
                      }
                    });
                  },
                  child: _style == LiveRenderStyle.sideBySide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CustomPaint(
                                    painter: Live3DMeshPainter(
                                      mesh: mesh,
                                      style: LiveRenderStyle.clay,
                                      yawRadians: _yaw,
                                      pitchRadians: _pitch,
                                      zoomFactor: _zoom,
                                      lightStudioBackground: _lightStudio,
                                      showDimensionLabels: true,
                                      colors: eg,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                  Positioned(
                                    left: 10,
                                    top: 10,
                                    child: _studioTag(s.studioClayTag),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              width: 1,
                              color: _lightStudio
                                  ? const Color(0xFFCBD5E1)
                                  : eg.border,
                            ),
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CustomPaint(
                                    painter: Live3DMeshPainter(
                                      mesh: mesh,
                                      style: LiveRenderStyle.textured,
                                      yawRadians: _yaw,
                                      pitchRadians: _pitch,
                                      zoomFactor: _zoom,
                                      lightStudioBackground: _lightStudio,
                                      showDimensionLabels: false,
                                      colors: eg,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                  Positioned(
                                    left: 10,
                                    top: 10,
                                    child: _studioTag(s.studioTexturedTag),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : CustomPaint(
                          painter: Live3DMeshPainter(
                            mesh: mesh,
                            style: _style,
                            yawRadians: _yaw,
                            pitchRadians: _pitch,
                            zoomFactor: _zoom,
                            lightStudioBackground: _lightStudio,
                            showDimensionLabels: true,
                            colors: eg,
                          ),
                          child: const SizedBox.expand(),
                        ),
                ),

                // Yakınlaştırma / uzaklaştırma kontrolleri
                Positioned(
                  right: EgBosluk.x3,
                  bottom: EgBosluk.x3,
                  child: Container(
                    decoration: BoxDecoration(
                      color: eg.surface.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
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
                            () => _zoom = (_zoom - 0.2).clamp(0.6, 2.4),
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() {
                            _zoom = 1.0;
                            _yaw = 0.52;
                            _pitch = 0.24;
                          }),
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
                            () => _zoom = (_zoom + 0.2).clamp(0.6, 2.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Alt stil değiştirme çubuğu (Yan Yana | Dokulu | Kil | Kafes)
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
              child: Row(
                children: [
                  for (final st in [
                    LiveRenderStyle.sideBySide,
                    LiveRenderStyle.textured,
                    LiveRenderStyle.clay,
                    LiveRenderStyle.wireframe,
                  ]) ...[
                    Expanded(
                      child: _styleChip(
                        label: s.isTr ? st.labelTr() : st.labelEn(),
                        active: _style == st,
                        eg: eg,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _style = st);
                        },
                      ),
                    ),
                    if (st != LiveRenderStyle.wireframe)
                      const SizedBox(width: EgBosluk.x2),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _studioTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _styleChip({
    required String label,
    required bool active,
    required EgRenkler eg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: EgBosluk.x2),
        decoration: BoxDecoration(
          color: active ? eg.accent.withValues(alpha: 0.16) : eg.raised,
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          border: Border.all(
            color: active ? eg.accent : eg.borderControl,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: active ? eg.accentText : eg.text,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  void _showExportSheet() {
    final eg = EgRenkler.of(context);
    final s = widget.strings;
    showModalBottomSheet<Export3DFormat>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(EgBosluk.x4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.exportLive3dTitle,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: eg.text,
                ),
              ),
              const SizedBox(height: EgBosluk.x2),
              ...Export3DFormat.values.map(
                (fmt) => ListTile(
                  leading: Text(
                    fmt.shortLabel,
                    style: TextStyle(
                      color: eg.accentText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  title: Text(fmt.displayName),
                  subtitle: Text(
                    fmt.descriptionTr,
                    style: TextStyle(fontSize: 12, color: eg.text2),
                  ),
                  onTap: () => Navigator.of(ctx).pop(fmt),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((format) async {
      if (format == null || !mounted) return;
      setState(() => _busyExport = true);
      try {
        final file = await Model3DExporter.exportToFile(
          record: widget.record,
          format: format,
        );
        final sizeKb = (await file.length()) / 1024.0;
        await Share.shareXFiles(
          [XFile(file.path, mimeType: format.mimeType)],
          subject: '3DTARA ${widget.record.title} (${format.shortLabel})',
          text:
              '${widget.record.title} · Canlı 3B Model (${sizeKb.toStringAsFixed(1)} KB)',
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('3D dışa aktarım hatası: $e')),
        );
      } finally {
        if (mounted) setState(() => _busyExport = false);
      }
    });
  }
}
