import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/models/geometry_types.dart';
import '../../../core/models/grid_cell.dart';
import '../../../core/models/volume_result.dart';
import '../../../core/theme/eg_tema.dart';

enum InspectorCameraMode { top, side, view3d }

enum InspectorOverlayLayer { height, confidence, photo }

class _Quad3D {
  final List<Offset> pts;
  final double depth;
  final Color fill;
  final Color? stroke;
  final bool crossHatch;

  const _Quad3D({
    required this.pts,
    required this.depth,
    required this.fill,
    this.stroke,
    this.crossHatch = false,
  });
}

/// 3DTARA Etkileşimli 3D / Üstten Plan / Yan Kesit Çizicisi (CustomPainter).
///
/// Özellikler:
/// - ÜST (TOP), YAN (SIDE) ve 3D (Lambertian ışık gölgelendirmeli sürekli 3D ağ + taban eteği)
/// - Küçük nesneler (5 cm – 1.5 m) için otomatik yakınlaştırma, mm/cm etiketler ve 2–20 cm ölçek çubuğu
/// - Katmanlar: YÜKSEKLİK (hipsometrik renk), GÜVENİLİRLİK (4 sınıf), FOTOĞRAF (gerçek RGB)
/// - Marching Squares eşyükselti eğrileri + Turuncu Etek Çizgisi + Kırmızı-Beyaz Çapraz Tarama
class DsmViewerPainter extends CustomPainter {
  final VolumeResult result;
  final List<ContourLine> contours;
  final InspectorCameraMode cameraMode;
  final InspectorOverlayLayer overlayLayer;
  final double yawRadians;
  final double pitchRadians;
  final double zoomFactor;
  final bool toeEditMode;
  final int? selectedVertexIndex;
  final bool showScaleBar;
  final bool showAxisGizmo;
  final EgRenkler colors;

  DsmViewerPainter({
    required this.result,
    required this.contours,
    required this.cameraMode,
    required this.overlayLayer,
    this.yawRadians = 0.65,
    this.pitchRadians = 0.55,
    this.zoomFactor = 1.0,
    this.toeEditMode = false,
    this.selectedVertexIndex,
    this.showScaleBar = true,
    this.showAxisGizmo = true,
    this.colors = EgRenkler.dark,
  });

  bool get _useCm =>
      result.mode.isObjectScale ||
      (result.lengthMeters < 0.90 && result.maxHeightMeters < 0.90);

  String _fmtDim(double meters) {
    if (_useCm) {
      return '${(meters * 100.0).toStringAsFixed(1)} cm';
    }
    return '${meters.toStringAsFixed(2)} m';
  }

  /// Üstten görünümde dünya (x, y) -> ekran Offset dönüşümü (Manuel Etek Düzenleyici için paylaşılır).
  static ({double scale, Offset origin, double minX, double minY})
      computeTopTransform(VolumeResult result, Size size) {
    final worldW = result.cols * result.gridResolutionMeters;
    final worldH = result.rows * result.gridResolutionMeters;
    const pad = 38.0;
    final availW = math.max(10.0, size.width - pad * 2);
    final availH = math.max(10.0, size.height - pad * 2);
    final scale = math.min(
      availW / math.max(0.04, worldW),
      availH / math.max(0.04, worldH),
    );
    final offsetX = (size.width - worldW * scale) * 0.5;
    final offsetY = (size.height - worldH * scale) * 0.5;
    return (
      scale: scale,
      origin: Offset(offsetX, offsetY + worldH * scale),
      minX: result.originX,
      minY: result.originY,
    );
  }

  static Offset worldToTopScreen(
    Vec2 world,
    ({double scale, Offset origin, double minX, double minY}) t,
  ) {
    return Offset(
      t.origin.dx + (world.x - t.minX) * t.scale,
      t.origin.dy - (world.y - t.minY) * t.scale,
    );
  }

  static Vec2 topScreenToWorld(
    Offset screen,
    ({double scale, Offset origin, double minX, double minY}) t,
  ) {
    return Vec2(
      t.minX + (screen.dx - t.origin.dx) / t.scale,
      t.minY + (t.origin.dy - screen.dy) / t.scale,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Teknik çizim zemini (EG token field)
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = colors.field,
    );

    final pixelsPerMeter = switch (cameraMode) {
      InspectorCameraMode.top => _paintTopPlan(canvas, size),
      InspectorCameraMode.side => _paintSideProfile(canvas, size),
      InspectorCameraMode.view3d => _paint3DProjection(canvas, size),
    };

    if (showScaleBar) {
      _paintScaleBar(canvas, size, pixelsPerMeter);
    }
    if (showAxisGizmo) {
      _paintAxisGizmo(canvas, size);
    }

    canvas.restore();
  }

  double _paintTopPlan(Canvas canvas, Size size) {
    final t = computeTopTransform(result, size);
    final cellPx = result.gridResolutionMeters * t.scale;

    // 1. DSM Hücreleri
    for (final cell in result.cells) {
      if (!cell.insideToePolygon) continue;
      final center = worldToTopScreen(Vec2(cell.centerX, cell.centerY), t);
      final rect = Rect.fromCenter(
        center: center,
        width: cellPx + 0.7,
        height: cellPx + 0.7,
      );

      final color = _colorForCell(cell);
      canvas.drawRect(rect, Paint()..color = color);

      if (cell.confidenceClass == CellConfidenceClass.unmeasured) {
        _drawCrossHatch(canvas, rect);
      }
    }

    // 2. Eşyükselti Eğrileri (Marching Squares)
    for (final contour in contours) {
      if (contour.points.length < 2) continue;
      final path = Path();
      final first = worldToTopScreen(contour.points.first, t);
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < contour.points.length; i++) {
        final pt = worldToTopScreen(contour.points[i], t);
        path.lineTo(pt.dx, pt.dy);
      }
      final paint = Paint()
        ..color = contour.isMajor
            ? Colors.white.withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = contour.isMajor ? 1.8 : 0.85;
      canvas.drawPath(path, paint);

      if (contour.isMajor && contour.points.length >= 4) {
        final mid = worldToTopScreen(
          contour.points[contour.points.length ~/ 2],
          t,
        );
        final elevLabel = _useCm
            ? '${(contour.elevationMeters * 100).toStringAsFixed(0)} cm'
            : '${contour.elevationMeters.toStringAsFixed(1)} m';
        _drawLabel(
          canvas,
          elevLabel,
          mid,
          Colors.white,
          fontSize: 9.5,
          bounds: size,
        );
      }
    }

    // 3. Etek Çizgisi (Turuncu) + Manuel Düzenleme Tutamaçları
    if (result.toePolygon.length >= 3) {
      final toePath = Path();
      final p0 = worldToTopScreen(result.toePolygon.first, t);
      toePath.moveTo(p0.dx, p0.dy);
      for (var i = 1; i < result.toePolygon.length; i++) {
        final pi = worldToTopScreen(result.toePolygon[i], t);
        toePath.lineTo(pi.dx, pi.dy);
      }
      toePath.close();

      canvas.drawPath(
        toePath,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = toeEditMode ? 2.8 : 2.2,
      );

      if (toeEditMode) {
        for (var i = 0; i < result.toePolygon.length; i++) {
          final pt = worldToTopScreen(result.toePolygon[i], t);
          final isSel = i == selectedVertexIndex;
          canvas.drawCircle(
            pt,
            isSel ? 8.5 : 6.0,
            Paint()..color = isSel ? colors.text : colors.accent,
          );
          canvas.drawCircle(
            pt,
            isSel ? 5.0 : 3.0,
            Paint()..color = colors.bg,
          );
        }
      }
    }

    // 4. Boyut Etiketleri (Uzunluk × Genişlik)
    final obb = result.orientedBoundingBox;
    if (obb.corners.length == 4) {
      final c0 = worldToTopScreen(obb.corners[0], t);
      final c1 = worldToTopScreen(obb.corners[1], t);
      final c2 = worldToTopScreen(obb.corners[2], t);
      final midL = Offset((c0.dx + c1.dx) / 2, (c0.dy + c1.dy) / 2 - 12);
      final midW = Offset((c1.dx + c2.dx) / 2 + 16, (c1.dy + c2.dy) / 2);
      _drawLabel(
        canvas,
        'U: ${_fmtDim(result.lengthMeters)}',
        midL,
        colors.warn,
        bounds: size,
      );
      _drawLabel(
        canvas,
        'G: ${_fmtDim(result.widthMeters)}',
        midW,
        colors.warn,
        bounds: size,
      );
    }

    return t.scale;
  }

  double _paintSideProfile(Canvas canvas, Size size) {
    final midRow = result.rows ~/ 2;
    final worldW = math.max(0.05, result.cols * result.gridResolutionMeters);
    final maxH = math.max(0.04, result.maxHeightMeters * 1.35);

    const padX = 36.0;
    final baseY = size.height * 0.72;
    final scaleX = (size.width - padX * 2) / worldW;
    final scaleY = (size.height * 0.48) / maxH;
    final scale = math.min(scaleX, scaleY) * zoomFactor.clamp(0.7, 2.0);

    // Zemin referans çizgisi (En iyi uyan taban düzlemi)
    canvas.drawLine(
      Offset(padX - 10, baseY),
      Offset(size.width - padX + 10, baseY),
      Paint()
        ..color = colors.ok
        ..strokeWidth = 2.0,
    );

    final profilePath = Path();
    var started = false;
    final startX = (size.width - worldW * scale) * 0.5;

    for (var c = 0; c < result.cols; c++) {
      final cell = result.cellAt(midRow, c);
      if (cell == null) continue;
      final sx = startX + (c + 0.5) * result.gridResolutionMeters * scale;
      final h = cell.insideToePolygon ? cell.deltaH : 0.0;
      final sy = baseY - h * scale;
      if (!started) {
        profilePath.moveTo(sx, baseY);
        profilePath.lineTo(sx, sy);
        started = true;
      } else {
        profilePath.lineTo(sx, sy);
      }
    }
    if (started) {
      profilePath.lineTo(startX + worldW * scale, baseY);
      profilePath.close();

      canvas.drawPath(
        profilePath,
        Paint()..color = colors.accent.withValues(alpha: 0.30),
      );
      canvas.drawPath(
        profilePath,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    _drawLabel(
      canvas,
      'Maks. yükseklik: ${_fmtDim(result.maxHeightMeters)}',
      Offset(size.width * 0.5, baseY - result.maxHeightMeters * scale - 18),
      colors.warn,
      bounds: size,
    );
    _drawLabel(
      canvas,
      'Taban düzlemi (RMSE: ${result.groundPlane.rmseCm.toStringAsFixed(2)} cm)',
      Offset(size.width * 0.5, baseY + 18),
      colors.ok,
      bounds: size,
    );

    return scale;
  }

  double _paint3DProjection(Canvas canvas, Size size) {
    // Gerçek dolu hücrelerden sıkı sınır kutusu (tight bounding box) hesapla
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    double maxZ = 0.0;
    for (final cell in result.cells) {
      if (!cell.insideToePolygon) continue;
      if (cell.centerX < minX) minX = cell.centerX;
      if (cell.centerX > maxX) maxX = cell.centerX;
      if (cell.centerY < minY) minY = cell.centerY;
      if (cell.centerY > maxY) maxY = cell.centerY;
      if (cell.deltaH.abs() > maxZ) maxZ = cell.deltaH.abs();
    }

    final hasInside = minX.isFinite && maxX.isFinite;
    final centerWorldX = hasInside
        ? (minX + maxX) * 0.5
        : result.originX + result.cols * result.gridResolutionMeters * 0.5;
    final centerWorldY = hasInside
        ? (minY + maxY) * 0.5
        : result.originY + result.rows * result.gridResolutionMeters * 0.5;
    final spanX = hasInside
        ? math.max(result.gridResolutionMeters * 2, maxX - minX)
        : result.cols * result.gridResolutionMeters;
    final spanY = hasInside
        ? math.max(result.gridResolutionMeters * 2, maxY - minY)
        : result.rows * result.gridResolutionMeters;
    final spanZ = math.max(0.02, maxZ);

    // Küçük nesneler dahil her boyutu görünüm alanının ~%66'sına otomatik sığdır
    final diagXY = math.sqrt(spanX * spanX + spanY * spanY);
    final effectiveSpan = math.max(0.04, math.max(diagXY * 0.85, spanZ * 1.45));
    final scale = (size.shortestSide * 0.68 * zoomFactor) / effectiveSpan;

    final cosY = math.cos(yawRadians);
    final sinY = math.sin(yawRadians);
    final cosP = math.cos(pitchRadians);
    final sinP = math.sin(pitchRadians);

    final verticalCenterOffset =
        size.height * 0.56 + (spanZ * 0.25 * cosP * scale);

    Offset project(double x, double y, double z) {
      final dx = x - centerWorldX;
      final dy = y - centerWorldY;
      final rx = dx * cosY - dy * sinY;
      final ry = dx * sinY + dy * cosY;
      final px = rx;
      final py = ry * sinP - z * cosP;
      return Offset(
        size.width * 0.5 + px * scale,
        verticalCenterOffset + py * scale,
      );
    }

    double viewDepth(double x, double y) =>
        (x - centerWorldX) * sinY + (y - centerWorldY) * cosY;

    // 1. Referans taban düzlemi ince teknik ızgarası (z = 0)
    final gridHalf = math.max(spanX, spanY) * 0.68;
    const gridLines = 6;
    final gridPaint = Paint()
      ..color = colors.border.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;
    for (var i = 0; i <= gridLines; i++) {
      final t = -1.0 + (2.0 * i / gridLines);
      final gx = centerWorldX + t * gridHalf;
      final gy = centerWorldY + t * gridHalf;
      canvas.drawLine(
        project(gx, centerWorldY - gridHalf, 0),
        project(gx, centerWorldY + gridHalf, 0),
        gridPaint,
      );
      canvas.drawLine(
        project(centerWorldX - gridHalf, gy, 0),
        project(centerWorldX + gridHalf, gy, 0),
        gridPaint,
      );
    }

    // 2. Sürekli, Lambertian ışık gölgelendirmeli 3D yüzey dörtgenleri + yan etek duvarları
    // Çok yoğun ızgaralarda (örn. 5 mm küçük nesne) kare hızını akıcı tutmak için adaptif adım
    final maxDim = math.max(result.rows, result.cols);
    final stride = maxDim > 70 ? 2 : 1;

    // Yönlü ışık vektörü (sol-üst-ön)
    const lx = -0.45, ly = -0.35, lz = 0.82;
    Color shadeSurface(Color base, double nx, double ny, double nz) {
      final nLen = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (nLen < 1e-9) return base;
      final dot = ((nx * lx + ny * ly + nz * lz) / nLen).clamp(-1.0, 1.0);
      final light = (0.58 + 0.42 * math.max(0.0, dot)).clamp(0.42, 1.12);
      final r = (base.r * 255.0 * light).round().clamp(0, 255);
      final g = (base.g * 255.0 * light).round().clamp(0, 255);
      final b = (base.b * 255.0 * light).round().clamp(0, 255);
      return Color.fromARGB((base.a * 255.0).round(), r, g, b);
    }

    final quads = <_Quad3D>[];
    final rows = result.rows;
    final cols = result.cols;

    GridCell? insideCell(int r, int c) {
      if (r < 0 || r >= rows || c < 0 || c >= cols) return null;
      final cell = result.cells[r * cols + c];
      return cell.insideToePolygon ? cell : null;
    }

    for (var r = 0; r < rows - stride; r += stride) {
      for (var c = 0; c < cols - stride; c += stride) {
        final c00 = insideCell(r, c);
        final c10 = insideCell(r, c + stride);
        final c11 = insideCell(r + stride, c + stride);
        final c01 = insideCell(r + stride, c);

        if (c00 != null && c10 != null && c11 != null && c01 != null) {
          final p00 = project(c00.centerX, c00.centerY, c00.deltaH);
          final p10 = project(c10.centerX, c10.centerY, c10.deltaH);
          final p11 = project(c11.centerX, c11.centerY, c11.deltaH);
          final p01 = project(c01.centerX, c01.centerY, c01.deltaH);

          // Yüzey normali (Lambertian 3D ışık gölgesi)
          final ux = c10.centerX - c00.centerX;
          final uy = c10.centerY - c00.centerY;
          final uz = c10.deltaH - c00.deltaH;
          final vx = c01.centerX - c00.centerX;
          final vy = c01.centerY - c00.centerY;
          final vz = c01.deltaH - c00.deltaH;
          final nx = uy * vz - uz * vy;
          final ny = uz * vx - ux * vz;
          final nz = ux * vy - uy * vx;

          final baseColor = _colorForCell(c00);
          final shaded = shadeSurface(baseColor, nx, ny, nz);
          final mx = (c00.centerX + c11.centerX) * 0.5;
          final my = (c00.centerY + c11.centerY) * 0.5;

          quads.add(
            _Quad3D(
              pts: [p00, p10, p11, p01],
              depth: viewDepth(mx, my),
              fill: shaded,
              stroke: shaded.withValues(alpha: 0.65),
              crossHatch: c00.confidenceClass == CellConfidenceClass.unmeasured,
            ),
          );

          // Sınır kenarlarında taban düzlemine inen yan duvar (skirt) ekle
          void addSkirtIfEdge(GridCell a, GridCell b, bool isOuter) {
            if (!isOuter) return;
            final wallColor = shadeSurface(baseColor, 0.0, -0.7, 0.35);
            quads.add(
              _Quad3D(
                pts: [
                  project(a.centerX, a.centerY, a.deltaH),
                  project(b.centerX, b.centerY, b.deltaH),
                  project(b.centerX, b.centerY, 0.0),
                  project(a.centerX, a.centerY, 0.0),
                ],
                depth: viewDepth(
                  (a.centerX + b.centerX) * 0.5,
                  (a.centerY + b.centerY) * 0.5,
                ) - 0.001,
                fill: wallColor,
              ),
            );
          }

          addSkirtIfEdge(c00, c10, insideCell(r - stride, c) == null);
          addSkirtIfEdge(c01, c11, insideCell(r + stride * 2, c) == null);
          addSkirtIfEdge(c00, c01, insideCell(r, c - stride) == null);
          addSkirtIfEdge(c10, c11, insideCell(r, c + stride * 2) == null);
        }
      }
    }

    // Painter's Algorithm: arkadan öne doğru çiz
    quads.sort((a, b) => a.depth.compareTo(b.depth));

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;

    for (final q in quads) {
      final path = Path()
        ..moveTo(q.pts[0].dx, q.pts[0].dy)
        ..lineTo(q.pts[1].dx, q.pts[1].dy)
        ..lineTo(q.pts[2].dx, q.pts[2].dy)
        ..lineTo(q.pts[3].dx, q.pts[3].dy)
        ..close();

      fillPaint.color = q.fill;
      canvas.drawPath(path, fillPaint);

      if (q.stroke != null) {
        edgePaint.color = q.stroke!;
        canvas.drawPath(path, edgePaint);
      }

      if (q.crossHatch) {
        canvas.drawLine(
          q.pts[0],
          q.pts[2],
          Paint()
            ..color = Colors.white
            ..strokeWidth = 0.8,
        );
      }
    }

    // 3. 3D Turuncu Etek Çizgisi (taban kotunda)
    if (result.toePolygon.length >= 3) {
      final toePath = Path();
      final f = project(result.toePolygon.first.x, result.toePolygon.first.y, 0);
      toePath.moveTo(f.dx, f.dy);
      for (var i = 1; i < result.toePolygon.length; i++) {
        final pt = project(result.toePolygon[i].x, result.toePolygon[i].y, 0);
        toePath.lineTo(pt.dx, pt.dy);
      }
      toePath.close();
      canvas.drawPath(
        toePath,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // 4. 3D Tepe Yükseklik / Kazı Derinlik Etiketi (üst kenardan taşmayacak şekilde hizalı)
    final peakZ = result.mode.isExcavation
        ? -result.maxHeightMeters
        : result.maxHeightMeters;
    final peak = project(centerWorldX, centerWorldY, peakZ);
    _drawLabel(
      canvas,
      result.mode.isExcavation
          ? 'D: ${_fmtDim(result.maxHeightMeters)}'
          : 'Y: ${_fmtDim(result.maxHeightMeters)}',
      Offset(peak.dx, math.max(16.0, peak.dy - 14)),
      colors.warn,
      bounds: size,
    );

    return scale;
  }

  Color _colorForCell(GridCell cell) {
    switch (overlayLayer) {
      case InspectorOverlayLayer.confidence:
        return switch (cell.confidenceClass) {
          CellConfidenceClass.measured => colors.ok,
          CellConfidenceClass.lessCertain => colors.warn,
          CellConfidenceClass.poorlySeen => colors.danger,
          CellConfidenceClass.unmeasured =>
            colors.danger.withValues(alpha: 0.65),
        };
      case InspectorOverlayLayer.photo:
        if (cell.colorArgb != null) return Color(cell.colorArgb!);
        final shade = (cell.deltaH / math.max(0.02, result.maxHeightMeters))
            .clamp(0.0, 1.0);
        return Color.lerp(colors.muted, colors.text, shade)!;
      case InspectorOverlayLayer.height:
        final t = (cell.deltaH.abs() / math.max(0.02, result.maxHeightMeters))
            .clamp(0.0, 1.0);
        if (t < 0.33) {
          return Color.lerp(colors.info, colors.ok, t / 0.33)!;
        } else if (t < 0.66) {
          return Color.lerp(colors.ok, colors.warn, (t - 0.33) / 0.33)!;
        } else {
          return Color.lerp(colors.warn, colors.danger, (t - 0.66) / 0.34)!;
        }
    }
  }

  void _drawCrossHatch(Canvas canvas, Rect rect) {
    final hatchPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 0.9;
    canvas.drawLine(rect.topLeft, rect.bottomRight, hatchPaint);
    canvas.drawLine(rect.bottomLeft, rect.topRight, hatchPaint);
  }

  /// Sol altta dinamik ölçek çubuğu (`2 cm`, `5 cm`, `10 cm`, `20 cm`, `50 cm`, `1 m`, `2 m`).
  void _paintScaleBar(Canvas canvas, Size size, double pixelsPerMeter) {
    final double meters;
    final String label;
    if (pixelsPerMeter >= 1800) {
      meters = 0.02;
      label = '2 cm';
    } else if (pixelsPerMeter >= 900) {
      meters = 0.05;
      label = '5 cm';
    } else if (pixelsPerMeter >= 450) {
      meters = 0.10;
      label = '10 cm';
    } else if (pixelsPerMeter >= 220) {
      meters = 0.20;
      label = '20 cm';
    } else if (pixelsPerMeter >= 110) {
      meters = 0.50;
      label = '50 cm';
    } else if (pixelsPerMeter < 35) {
      meters = 2.0;
      label = '2 m';
    } else {
      meters = 1.0;
      label = '1 m';
    }
    final barPx = (meters * pixelsPerMeter).clamp(36.0, 120.0);
    const x = 14.0;
    final y = size.height - 16.0;

    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.2;
    canvas.drawLine(Offset(x, y), Offset(x + barPx, y), p);
    canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), p);
    canvas.drawLine(Offset(x + barPx, y - 4), Offset(x + barPx, y + 4), p);

    _drawLabel(
      canvas,
      label,
      Offset(x + barPx / 2, y - 13),
      Colors.white,
      fontSize: 10.5,
      bounds: size,
    );
  }

  /// Sağ üstte 3D Eksen Gizmosu (X=Kırmızı, Y=Yeşil, Z=Mavi).
  void _paintAxisGizmo(Canvas canvas, Size size) {
    final origin = Offset(size.width - 34, 34);
    const len = 18.0;

    void drawAxis(Offset dir, Color color, String label) {
      final end = origin + dir * len;
      canvas.drawLine(
        origin,
        end,
        Paint()
          ..color = color
          ..strokeWidth = 2.0,
      );
      _drawLabel(canvas, label, end + dir * 7, color, fontSize: 10, bounds: size);
    }

    drawAxis(Offset(math.cos(yawRadians), math.sin(yawRadians) * 0.5),
        colors.danger, 'X');
    drawAxis(Offset(-math.sin(yawRadians), math.cos(yawRadians) * 0.5),
        colors.ok, 'Y');
    drawAxis(const Offset(0, -1), colors.info, 'Z');
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center,
    Color color, {
    double fontSize = 11,
    Size? bounds,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    var dx = center.dx - tp.width / 2;
    var dy = center.dy - tp.height / 2;
    if (bounds != null) {
      dx = dx.clamp(6.0, math.max(6.0, bounds.width - tp.width - 6.0));
      dy = dy.clamp(4.0, math.max(4.0, bounds.height - tp.height - 4.0));
    }
    tp.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(covariant DsmViewerPainter oldDelegate) =>
      oldDelegate.result != result ||
      oldDelegate.contours != contours ||
      oldDelegate.cameraMode != cameraMode ||
      oldDelegate.overlayLayer != overlayLayer ||
      oldDelegate.yawRadians != yawRadians ||
      oldDelegate.pitchRadians != pitchRadians ||
      oldDelegate.zoomFactor != zoomFactor ||
      oldDelegate.toeEditMode != toeEditMode ||
      oldDelegate.selectedVertexIndex != selectedVertexIndex ||
      oldDelegate.showScaleBar != showScaleBar ||
      oldDelegate.showAxisGizmo != showAxisGizmo ||
      oldDelegate.colors != colors;
}
