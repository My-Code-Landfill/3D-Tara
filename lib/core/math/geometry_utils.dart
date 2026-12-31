import 'dart:math' as math;

import '../models/geometry_types.dart';

/// 2D/3D haritacılık geometri yardımcı algoritmaları:
/// - Nokta çokgen içinde testi (Ray Casting)
/// - Çokgen alanı (Shoelace), ağırlık merkezi, sınıra en kısa mesafe
/// - Konveks Kabuk (Andrew's Monotone Chain)
/// - Minimum Alanlı Çevreleyen Dikdörtgen (Rotating Calipers / OBB)
/// - Duvar düzlemleriyle çokgen kırpma (Sutherland-Hodgman)
class GeometryUtils {
  /// Ray-casting algoritması ile noktanın kapalı çokgen içinde olup olmadığını döner.
  static bool isPointInPolygon(Vec2 p, List<Vec2> polygon) {
    final n = polygon.length;
    if (n < 3) return false;

    var inside = false;
    var j = n - 1;
    for (var i = 0; i < n; i++) {
      final pi = polygon[i];
      final pj = polygon[j];

      final intersects = ((pi.y > p.y) != (pj.y > p.y)) &&
          (p.x < (pj.x - pi.x) * (p.y - pi.y) / ((pj.y - pi.y) + 1e-15) + pi.x);
      if (intersects) inside = !inside;
      j = i;
    }
    return inside;
  }

  /// Shoelace formülü ile 2D çokgen alanı (m²).
  static double polygonArea(List<Vec2> polygon) {
    final n = polygon.length;
    if (n < 3) return 0.0;
    double sum = 0.0;
    for (var i = 0; i < n; i++) {
      final p1 = polygon[i];
      final p2 = polygon[(i + 1) % n];
      sum += p1.x * p2.y - p2.x * p1.y;
    }
    return 0.5 * sum.abs();
  }

  /// Çokgen köşelerinin ağırlık merkezi.
  static Vec2 polygonCentroid(List<Vec2> polygon) {
    if (polygon.isEmpty) return const Vec2(0, 0);
    double sx = 0, sy = 0;
    for (final p in polygon) {
      sx += p.x;
      sy += p.y;
    }
    return Vec2(sx / polygon.length, sy / polygon.length);
  }

  /// Noktanın çokgen kenarlarına en kısa Öklid mesafesi (metre).
  static double distanceToPolygonBoundary(Vec2 p, List<Vec2> polygon) {
    if (polygon.length < 2) return double.infinity;
    var minDist = double.infinity;
    final n = polygon.length;
    for (var i = 0; i < n; i++) {
      final d = distancePointToSegment(p, polygon[i], polygon[(i + 1) % n]);
      if (d < minDist) minDist = d;
    }
    return minDist;
  }

  /// Noktanın AB doğru parçasına en kısa mesafesi.
  static double distancePointToSegment(Vec2 p, Vec2 a, Vec2 b) {
    final ab = b - a;
    final lenSq = ab.x * ab.x + ab.y * ab.y;
    if (lenSq < 1e-12) return p.distanceTo(a);
    final t = (((p - a).dot(ab)) / lenSq).clamp(0.0, 1.0);
    final proj = Vec2(a.x + t * ab.x, a.y + t * ab.y);
    return p.distanceTo(proj);
  }

  /// Andrew's Monotone Chain ile saat yönünün tersine (CCW) 2D konveks kabuk.
  static List<Vec2> convexHull(List<Vec2> points) {
    if (points.length <= 2) return List<Vec2>.from(points);

    final sorted = List<Vec2>.from(points)
      ..sort((a, b) {
        final cmpX = a.x.compareTo(b.x);
        return cmpX != 0 ? cmpX : a.y.compareTo(b.y);
      });

    double cross(Vec2 o, Vec2 a, Vec2 b) =>
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);

    final lower = <Vec2>[];
    for (final p in sorted) {
      while (lower.length >= 2 &&
          cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }

    final upper = <Vec2>[];
    for (var i = sorted.length - 1; i >= 0; i--) {
      final p = sorted[i];
      while (upper.length >= 2 &&
          cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }

    lower.removeLast();
    upper.removeLast();
    return [...lower, ...upper];
  }

  /// Rotating Calipers prensibiyle Minimum Alanlı Çevreleyen Dikdörtgen (OBB).
  /// Minimum alanlı dikdörtgenin en az bir kenarı konveks kabuğun bir kenarıyla
  /// çakışır (Freeman & Shapira teoremi).
  static OrientedBoundingBox2D computeOrientedBoundingBox(List<Vec2> polygon) {
    if (polygon.isEmpty) {
      return const OrientedBoundingBox2D(
        center: Vec2(0, 0),
        lengthMeters: 0,
        widthMeters: 0,
        angleRadians: 0,
        corners: [],
      );
    }

    final hull = convexHull(polygon);
    if (hull.length < 2) {
      final p = hull.first;
      return OrientedBoundingBox2D(
        center: p,
        lengthMeters: 0,
        widthMeters: 0,
        angleRadians: 0,
        corners: [p, p, p, p],
      );
    }

    double bestArea = double.infinity;
    double bestMinU = 0, bestMaxU = 0, bestMinV = 0, bestMaxV = 0;
    Vec2 bestAxisU = const Vec2(1, 0);
    Vec2 bestAxisV = const Vec2(0, 1);

    final m = hull.length;
    for (var i = 0; i < m; i++) {
      final edge = hull[(i + 1) % m] - hull[i];
      final edgeLen = edge.length;
      if (edgeLen < 1e-9) continue;

      final axisU = Vec2(edge.x / edgeLen, edge.y / edgeLen);
      final axisV = Vec2(-axisU.y, axisU.x);

      double minU = double.infinity, maxU = -double.infinity;
      double minV = double.infinity, maxV = -double.infinity;

      for (final p in hull) {
        final u = p.dot(axisU);
        final v = p.dot(axisV);
        if (u < minU) minU = u;
        if (u > maxU) maxU = u;
        if (v < minV) minV = v;
        if (v > maxV) maxV = v;
      }

      final area = (maxU - minU) * (maxV - minV);
      if (area < bestArea) {
        bestArea = area;
        bestMinU = minU;
        bestMaxU = maxU;
        bestMinV = minV;
        bestMaxV = maxV;
        bestAxisU = axisU;
        bestAxisV = axisV;
      }
    }

    if (!bestArea.isFinite) {
      final p = hull.first;
      return OrientedBoundingBox2D(
        center: p,
        lengthMeters: 0,
        widthMeters: 0,
        angleRadians: 0,
        corners: [p, p, p, p],
      );
    }

    final spanU = bestMaxU - bestMinU;
    final spanV = bestMaxV - bestMinV;

    final lengthMeters = math.max(spanU, spanV);
    final widthMeters = math.min(spanU, spanV);
    final primaryAxis = spanU >= spanV ? bestAxisU : bestAxisV;
    final angleRadians = math.atan2(primaryAxis.y, primaryAxis.x);

    final centerU = 0.5 * (bestMinU + bestMaxU);
    final centerV = 0.5 * (bestMinV + bestMaxV);
    final center = Vec2(
      bestAxisU.x * centerU + bestAxisV.x * centerV,
      bestAxisU.y * centerU + bestAxisV.y * centerV,
    );

    Vec2 toWorld(double u, double v) => Vec2(
          bestAxisU.x * u + bestAxisV.x * v,
          bestAxisU.y * u + bestAxisV.y * v,
        );

    final corners = [
      toWorld(bestMinU, bestMinV),
      toWorld(bestMaxU, bestMinV),
      toWorld(bestMaxU, bestMaxV),
      toWorld(bestMinU, bestMaxV),
    ];

    return OrientedBoundingBox2D(
      center: center,
      lengthMeters: lengthMeters,
      widthMeters: widthMeters,
      angleRadians: angleRadians,
      corners: corners,
    );
  }

  /// Sutherland-Hodgman algoritmasıyla 2D çokgeni dikey duvar yarı-düzlemine
  /// (`wall.signedDistance2D(x, y) >= 0`) kırpar.
  static List<Vec2> clipPolygonByWall(
    List<Vec2> polygon,
    WallPlaneConstraint wall,
  ) {
    if (polygon.isEmpty) return const [];

    final output = <Vec2>[];
    final n = polygon.length;

    for (var i = 0; i < n; i++) {
      final current = polygon[i];
      final prev = polygon[(i + n - 1) % n];

      final dCurr = wall.signedDistance2D(current.x, current.y);
      final dPrev = wall.signedDistance2D(prev.x, prev.y);
      final currIn = dCurr >= 0.0;
      final prevIn = dPrev >= 0.0;

      if (currIn) {
        if (!prevIn) {
          final t = dPrev / (dPrev - dCurr);
          output.add(Vec2(
            prev.x + t * (current.x - prev.x),
            prev.y + t * (current.y - prev.y),
          ));
        }
        output.add(current);
      } else if (prevIn) {
        final t = dPrev / (dPrev - dCurr);
        output.add(Vec2(
          prev.x + t * (current.x - prev.x),
          prev.y + t * (current.y - prev.y),
        ));
      }
    }

    return output;
  }

  /// Birden fazla duvar kısıtıyla (Duvar / Köşe / Bölme) çokgen kırpma.
  static List<Vec2> clipPolygonByWalls(
    List<Vec2> polygon,
    List<WallPlaneConstraint> walls,
  ) {
    var clipped = List<Vec2>.from(polygon);
    for (final w in walls) {
      clipped = clipPolygonByWall(clipped, w);
      if (clipped.length < 3) break;
    }
    return clipped;
  }

  /// Açısal tarama + yükseklik eşiği ile otomatik Etek Çizgisi (Toe Polygon) çıkarımı.
  ///
  /// [points]: Ölçülen 3D noktalar.
  /// [groundPlane]: Referans zemin düzlemi.
  /// [isExcavation]: Hendek/çukur modunda Δh < -threshold, yığın modunda Δh > +threshold aranır.
  /// [heightThresholdMeters]: Yığın başlangıç yükseklik eşiği (varsayılan 5 cm).
  /// [angularBins]: Etek çokgeni köşe çözünürlüğü (varsayılan 36 açısal dilim).
  static List<Vec2> extractAutoToePolygon({
    required List<Vec3> points,
    required GroundPlane groundPlane,
    required bool isExcavation,
    List<WallPlaneConstraint> walls = const [],
    double heightThresholdMeters = 0.05,
    int angularBins = 36,
  }) {
    final activePoints = <Vec2>[];
    for (final p in points) {
      final dh = p.z - groundPlane.evaluateZ(p.x, p.y);
      final isFeature = isExcavation
          ? dh <= -heightThresholdMeters
          : dh >= heightThresholdMeters;
      if (isFeature) {
        activePoints.add(p.xy);
      }
    }

    if (activePoints.length < 3) return const [];

    // Ağırlık merkezinden açısal sektörlere göre en dış etek noktalarını çıkar
    final centroid = polygonCentroid(activePoints);
    final maxDist = List<double>.filled(angularBins, -1.0);
    final bestPt = List<Vec2?>.filled(angularBins, null);

    for (final pt in activePoints) {
      final dx = pt.x - centroid.x;
      final dy = pt.y - centroid.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      final angle = math.atan2(dy, dx);
      var bin = (((angle + math.pi) / (2.0 * math.pi)) * angularBins).floor();
      bin = bin.clamp(0, angularBins - 1);
      if (dist > maxDist[bin]) {
        maxDist[bin] = dist;
        bestPt[bin] = pt;
      }
    }

    final polygon = <Vec2>[];
    for (final pt in bestPt) {
      if (pt != null) polygon.add(pt);
    }

    final rawPoly = polygon.length < 3 ? convexHull(activePoints) : polygon;
    return walls.isEmpty ? rawPoly : clipPolygonByWalls(rawPoly, walls);
  }
}
