import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/models/live_mesh_3d.dart';
import '../../../core/theme/eg_tema.dart';

/// Stüdyo kalitesinde gerçek zamanlı 3B Kil (Clay), Dokulu (RGB), ve Tel Kafes Çizicisi.
///
/// - Pürüzsüz Gouraud köşe gölgelendirmesi (`ui.Vertices.raw` ile GPU hızlandırmalı).
/// - 3 noktalı stüdyo aydınlatması (ana ışık + soğuk dolgu ışığı + kenar/rim ışığı + taban AO).
/// - Perspektif 3B projeksiyon, arka yüz ayıklama (backface culling) ve derinlik sıralama.
/// - Referans görseldeki gibi solda mat gri Kil model, sağda gerçek renkli Dokulu model desteği.
class Live3DMeshPainter extends CustomPainter {
  final LiveMesh3D mesh;
  final LiveRenderStyle style;
  final double yawRadians;
  final double pitchRadians;
  final double zoomFactor;
  final bool lightStudioBackground;
  final bool showTurntableRing;
  final bool showDimensionLabels;
  final bool transparentBackground;
  final EgRenkler colors;

  Live3DMeshPainter({
    required this.mesh,
    required this.style,
    this.yawRadians = 0.52,
    this.pitchRadians = 0.24,
    this.zoomFactor = 1.0,
    this.lightStudioBackground = true,
    this.showTurntableRing = true,
    this.showDimensionLabels = true,
    this.transparentBackground = false,
    this.colors = EgRenkler.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // 1. Stüdyo arka planı (referans resimdeki gibi temiz açık gri veya koyu teknik stüdyo)
    if (!transparentBackground) {
      final bgTop = lightStudioBackground
          ? const Color(0xFFEAECEF)
          : colors.field;
      final bgBottom = lightStudioBackground
          ? const Color(0xFFDADDE2)
          : colors.bg;
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, 0),
            Offset(0, size.height),
            [bgTop, bgBottom],
          ),
      );
    }

    if (mesh.isEmpty) {
      _paintEmptyPlaceholder(canvas, size);
      canvas.restore();
      return;
    }

    final bounds = mesh.computeBounds();
    final cx = bounds.centerX;
    final cy = bounds.centerY;
    final cz = bounds.centerZ;
    final maxSpan = math.max(0.05, bounds.maxSpan);

    // 3B rotasyon + perspektif kamera kurulumu
    final cosY = math.cos(yawRadians);
    final sinY = math.sin(yawRadians);
    final cosP = math.cos(pitchRadians);
    final sinP = math.sin(pitchRadians);

    final cameraDist = maxSpan * 3.4;
    final baseScale = (size.shortestSide * 0.64 * zoomFactor) / maxSpan;
    final screenCenterX = size.width * 0.5;
    final screenCenterY = size.height * 0.53;

    final vCount = mesh.vertexCount;
    final projX = Float64List(vCount);
    final projY = Float64List(vCount);
    final viewZ = Float64List(vCount);

    for (var i = 0; i < vCount; i++) {
      final lx = mesh.positions[i * 3] - cx;
      final ly = mesh.positions[i * 3 + 1] - cy;
      final lz = mesh.positions[i * 3 + 2] - cz;

      // Z ekseni etrafında yaw dönüşü
      final rx = lx * cosY - ly * sinY;
      final ry = lx * sinY + ly * cosY;

      // Sağ-el kamera uzayı: kamera (0, -cameraDist, 0) noktasından +Y'ye bakar
      // (+X = ekran sağı, +Z = ekran yukarısı, -ry = kameraya yakınlık)
      final towardCam = -ry * cosP + lz * sinP;
      final upScreen = lz * cosP + ry * sinP;

      final denom = math.max(0.15 * maxSpan, cameraDist - towardCam);
      final persp = cameraDist / denom;

      projX[i] = screenCenterX + rx * baseScale * persp;
      projY[i] = screenCenterY - upScreen * baseScale * persp;
      viewZ[i] = towardCam;
    }

    Offset projectPoint(double x, double y, double z) {
      final lx = x - cx;
      final ly = y - cy;
      final lz = z - cz;
      final rx = lx * cosY - ly * sinY;
      final ry = lx * sinY + ly * cosY;
      final towardCam = -ry * cosP + lz * sinP;
      final upScreen = lz * cosP + ry * sinP;
      final denom = math.max(0.15 * maxSpan, cameraDist - towardCam);
      final persp = cameraDist / denom;
      return Offset(
        screenCenterX + rx * baseScale * persp,
        screenCenterY - upScreen * baseScale * persp,
      );
    }

    // 2. Zemin stüdyo gölgesi + döner tabla halkası
    if (showTurntableRing) {
      _paintStudioGroundShadow(
        canvas,
        bounds: bounds,
        projectPoint: projectPoint,
      );
    }

    // 3. Pürüzsüz köşe normalleri + 3 noktalı stüdyo aydınlatması (Gouraud)
    final normals = mesh.computeVertexNormals();
    final shadedColors = Int32List(vCount);
    final isClay = style == LiveRenderStyle.clay;
    final heightSpan = math.max(0.01, bounds.sizeZ);

    // Kamera uzayında 3 stüdyo ışığı (döndürdükçe nesne üzerindeki hacim vurgusu sabit kalır)
    // View uzayı eksenleri: x = sağ, y = kameraya doğru, z = yukarı
    const keyX = 0.42, keyY = 0.70, keyZ = 0.58; // Ana stüdyo ışığı (sağ-üst-ön)
    const fillX = -0.68, fillY = 0.52, fillZ = 0.22; // Yumuşak soğuk dolgu ışığı (sol)
    // Yarı-vektör (ana ışık + görüş yönü (0,1,0) normalize)
    const hx = 0.22, hy = 0.91, hz = 0.31;

    for (var i = 0; i < vCount; i++) {
      final nx0 = normals[i * 3];
      final ny0 = normals[i * 3 + 1];
      final nz0 = normals[i * 3 + 2];

      // Normali sağ-el kamera uzayına döndür (towardCam = -rny*cosP + nz0*sinP)
      final rnx = nx0 * cosY - ny0 * sinY;
      final rny = nx0 * sinY + ny0 * cosY;
      final vny = -rny * cosP + nz0 * sinP;
      final vnz = nz0 * cosP + rny * sinP;

      final keyDot = math.max(0.0, rnx * keyX + vny * keyY + vnz * keyZ);
      final fillDot = math.max(0.0, rnx * fillX + vny * fillY + vnz * fillZ);
      final rim = math.pow(1.0 - vny.abs().clamp(0.0, 1.0), 2.2).toDouble();
      final spec = math.pow(
        math.max(0.0, rnx * hx + vny * hy + vnz * hz),
        isClay ? 14.0 : 18.0,
      ).toDouble();

      // Tabana yakın hafif ortam kapatması (Ambient Occlusion)
      final hFrac =
          ((mesh.positions[i * 3 + 2] - bounds.minZ) / heightSpan).clamp(0.0, 1.0);
      final baseAo = 0.84 + 0.16 * math.sqrt(hFrac);

      final double baseR, baseG, baseB;
      final double litR, litG, litB;

      if (isClay) {
        // Mat stüdyo kil grisi (referans görselin sol tarafındaki heykel görünümü)
        baseR = 216.0;
        baseG = 217.0;
        baseB = 220.0;
        final intensity =
            (0.28 + 0.56 * keyDot + 0.20 * fillDot + 0.14 * rim) * baseAo;
        final specBoost = spec * 24.0;
        litR = baseR * intensity + specBoost;
        litG = baseG * intensity + specBoost;
        litB = baseB * (intensity + 0.02 * fillDot) + specBoost;
      } else {
        // Gerçek kamera RGB renkleri + dengeli 3D derinlik aydınlatması (sağ taraf görünümü)
        final c = mesh.colorsArgb[i];
        baseR = ((c >> 16) & 0xFF).toDouble();
        baseG = ((c >> 8) & 0xFF).toDouble();
        baseB = (c & 0xFF).toDouble();
        final intensity =
            (0.42 + 0.48 * keyDot + 0.16 * fillDot + 0.10 * rim) * baseAo;
        final specBoost = spec * 18.0;
        litR = baseR * intensity + specBoost;
        litG = baseG * intensity + specBoost;
        litB = baseB * intensity + specBoost;
      }

      final rr = litR.round().clamp(12, 252);
      final gg = litG.round().clamp(12, 252);
      final bb = litB.round().clamp(12, 252);
      shadedColors[i] = (0xFF << 24) | (rr << 16) | (gg << 8) | bb;
    }

    // 4. Arka yüz ayıklama (backface culling) + derinlik sıralama (Painter's Algorithm)
    final triCount = mesh.triangleCount;
    final visibleTris = <int>[];
    final triDepth = Float64List(triCount);

    for (var t = 0; t < triCount; t++) {
      final ia = mesh.indices[t * 3];
      final ib = mesh.indices[t * 3 + 1];
      final ic = mesh.indices[t * 3 + 2];

      // Ekran koordinatlarında Y aşağı doğru olduğu için CCW dış yüzey -> cross < 0
      final ax = projX[ia], ay = projY[ia];
      final bx = projX[ib], by = projY[ib];
      final cx2 = projX[ic], cy2 = projY[ic];
      final cross2d = (bx - ax) * (cy2 - ay) - (by - ay) * (cx2 - ax);

      if (cross2d <= 0.5) {
        triDepth[t] = (viewZ[ia] + viewZ[ib] + viewZ[ic]) / 3.0;
        visibleTris.add(t);
      }
    }

    // Arkadan öne sırala (küçük viewZ önce, büyük viewZ = kameraya yakın en son)
    visibleTris.sort((a, b) => triDepth[a].compareTo(triDepth[b]));

    // 5. GPU hızlandırmalı pürüzsüz Gouraud üçgen çizimi
    if (visibleTris.isNotEmpty) {
      final posBuf = Float32List(visibleTris.length * 6);
      final colBuf = Int32List(visibleTris.length * 3);

      var pOff = 0;
      var cOff = 0;
      for (var k = 0; k < visibleTris.length; k++) {
        final t = visibleTris[k];
        final ia = mesh.indices[t * 3];
        final ib = mesh.indices[t * 3 + 1];
        final ic = mesh.indices[t * 3 + 2];

        posBuf[pOff++] = projX[ia];
        posBuf[pOff++] = projY[ia];
        posBuf[pOff++] = projX[ib];
        posBuf[pOff++] = projY[ib];
        posBuf[pOff++] = projX[ic];
        posBuf[pOff++] = projY[ic];

        colBuf[cOff++] = shadedColors[ia];
        colBuf[cOff++] = shadedColors[ib];
        colBuf[cOff++] = shadedColors[ic];
      }

      final vertices = ui.Vertices.raw(
        ui.VertexMode.triangles,
        posBuf,
        colors: colBuf,
      );
      canvas.drawVertices(
        vertices,
        BlendMode.modulate,
        Paint()..color = const Color(0xFFFFFFFF),
      );

      // Tel kafes modunda üçgen ağ topolojisini ince çizgilerle vurgula
      if (style == LiveRenderStyle.wireframe) {
        final wirePaint = Paint()
          ..color = (lightStudioBackground
                  ? const Color(0xFF1F2937)
                  : colors.accent)
              .withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.65;
        final wirePath = Path();
        for (var k = 0; k < visibleTris.length; k++) {
          final t = visibleTris[k];
          final ia = mesh.indices[t * 3];
          final ib = mesh.indices[t * 3 + 1];
          final ic = mesh.indices[t * 3 + 2];
          wirePath
            ..moveTo(projX[ia], projY[ia])
            ..lineTo(projX[ib], projY[ib])
            ..lineTo(projX[ic], projY[ic])
            ..close();
        }
        canvas.drawPath(wirePath, wirePaint);
      }
    }

    // 6. Boyut etiketi (cm cinsinden U × G × Y)
    if (showDimensionLabels) {
      final labelColor =
          lightStudioBackground ? const Color(0xFF334155) : colors.text2;
      final dimText =
          '${(bounds.sizeX * 100).toStringAsFixed(1)} × ${(bounds.sizeY * 100).toStringAsFixed(1)} × ${(bounds.sizeZ * 100).toStringAsFixed(1)} cm';
      final tp = TextPainter(
        text: TextSpan(
          text: dimText,
          style: TextStyle(
            color: labelColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(10, size.height - tp.height - 8));
    }

    canvas.restore();
  }

  void _paintStudioGroundShadow(
    Canvas canvas, {
    required MeshBounds3D bounds,
    required Offset Function(double x, double y, double z) projectPoint,
  }) {
    final rad = math.max(bounds.sizeX, bounds.sizeY) * 0.62;
    final centerPt = projectPoint(bounds.centerX, bounds.centerY, bounds.minZ);
    final edgeX = projectPoint(bounds.centerX + rad, bounds.centerY, bounds.minZ);
    final edgeY = projectPoint(bounds.centerX, bounds.centerY + rad, bounds.minZ);

    final rx = math.max(18.0, (edgeX - centerPt).distance);
    final ry = math.max(8.0, (edgeY - centerPt).distance * 0.65);

    // Yumuşak stüdyo temas gölgesi
    final shadowRect = Rect.fromCenter(
      center: centerPt + const Offset(0, 3),
      width: rx * 2.1,
      height: ry * 2.0,
    );
    canvas.drawOval(
      shadowRect,
      Paint()
        ..color = Colors.black.withValues(
          alpha: lightStudioBackground ? 0.14 : 0.34,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // İnce döner tabla referans halkası
    const ringSegs = 40;
    final ringPath = Path();
    for (var i = 0; i <= ringSegs; i++) {
      final a = (2.0 * math.pi * i) / ringSegs;
      final pt = projectPoint(
        bounds.centerX + rad * 1.18 * math.cos(a),
        bounds.centerY + rad * 1.18 * math.sin(a),
        bounds.minZ,
      );
      if (i == 0) {
        ringPath.moveTo(pt.dx, pt.dy);
      } else {
        ringPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      ringPath,
      Paint()
        ..color = (lightStudioBackground
                ? const Color(0xFF94A3B8)
                : colors.border)
            .withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  void _paintEmptyPlaceholder(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final r = math.min(size.width, size.height) * 0.22;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = (lightStudioBackground ? const Color(0xFF94A3B8) : colors.border)
            .withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant Live3DMeshPainter oldDelegate) =>
      oldDelegate.mesh != mesh ||
      oldDelegate.style != style ||
      oldDelegate.yawRadians != yawRadians ||
      oldDelegate.pitchRadians != pitchRadians ||
      oldDelegate.zoomFactor != zoomFactor ||
      oldDelegate.lightStudioBackground != lightStudioBackground ||
      oldDelegate.showTurntableRing != showTurntableRing ||
      oldDelegate.showDimensionLabels != showDimensionLabels ||
      oldDelegate.transparentBackground != transparentBackground ||
      oldDelegate.colors != colors;
}
