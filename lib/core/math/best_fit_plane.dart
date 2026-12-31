import 'dart:math' as math;

import '../models/geometry_types.dart';
import 'geometry_utils.dart';

/// RANSAC + En Küçük Kareler (OLS) ile referans taban düzlemi çözücü:
///   z_base(x, y) = a * x + b * y + c
///
/// Eğimli arazileri doğal olarak destekler; taş, ot ve ekipman gibi aykırı
/// noktaları RANSAC ile eler, ardından iç noktalar (inliers) üzerinde tam
/// En Küçük Kareler çözümü üretir.
class BestFitPlaneCalculator {
  /// Deterministik RANSAC + OLS düzlem uydurma.
  ///
  /// [points]: Zemin halkasından (veya kazı çevresinden) örneklenen 3D noktalar.
  /// [inlierThresholdMeters]: RANSAC dikey mesafe eşiği (varsayılan 3 cm).
  /// [maxIterations]: RANSAC iterasyon sayısı.
  /// [seed]: Tekrarlanabilir/test edilebilir sonuç için deterministik tohum.
  static GroundPlane fitRansacOls(
    List<Vec3> points, {
    double inlierThresholdMeters = 0.03,
    int maxIterations = 300,
    int seed = 42,
  }) {
    if (points.length < 3) {
      throw ArgumentError(
        'Taban düzlemi hesabı için en az 3 zemin noktası gereklidir (gelen: ${points.length}).',
      );
    }

    final rng = math.Random(seed);
    final n = points.length;

    List<Vec3> bestInliers = const [];
    double bestErrorSum = double.infinity;

    // 1. Aşama: RANSAC ile aykırı değer temizliği
    if (n == 3) {
      bestInliers = points;
    } else {
      for (var iter = 0; iter < maxIterations; iter++) {
        final i0 = rng.nextInt(n);
        final i1 = rng.nextInt(n);
        final i2 = rng.nextInt(n);
        if (i0 == i1 || i1 == i2 || i0 == i2) continue;

        final p0 = points[i0];
        final p1 = points[i1];
        final p2 = points[i2];

        final coeffs = _planeFromThreePoints(p0, p1, p2);
        if (coeffs == null) continue; // Doğrusal (collinear) üçlü

        final (a, b, c) = coeffs;
        final inliers = <Vec3>[];
        double errorSum = 0.0;

        for (final p in points) {
          final residual = (p.z - (a * p.x + b * p.y + c)).abs();
          if (residual <= inlierThresholdMeters) {
            inliers.add(p);
            errorSum += residual * residual;
          }
        }

        if (inliers.length > bestInliers.length ||
            (inliers.length == bestInliers.length &&
                errorSum < bestErrorSum)) {
          bestInliers = inliers;
          bestErrorSum = errorSum;
        }
      }
    }

    // RANSAC yeterli iç nokta bulamazsa tüm noktalarla OLS dene (kalite uyarısı RMSE'ye yansır)
    final fitPoints = bestInliers.length >= 3 ? bestInliers : points;

    // 2. Aşama: İç noktalar üzerinde Ordinary Least Squares (OLS)
    final (a, b, c) = fitOrdinaryLeastSquares(fitPoints);

    // 3. Aşama: Final iç nokta değerlendirmesi ve RMSE hesabı
    double sqErrSum = 0.0;
    int finalInliers = 0;
    for (final p in fitPoints) {
      final r = p.z - (a * p.x + b * p.y + c);
      sqErrSum += r * r;
    }
    for (final p in points) {
      final r = (p.z - (a * p.x + b * p.y + c)).abs();
      if (r <= inlierThresholdMeters) {
        finalInliers++;
      }
    }

    final rmse = math.sqrt(sqErrSum / fitPoints.length);

    return GroundPlane(
      a: a,
      b: b,
      c: c,
      rmseMeters: rmse,
      inlierCount: finalInliers,
      totalSampleCount: points.length,
    );
  }

  /// Ordinary Least Squares: min Σ (z_i - (a*x_i + b*y_i + c))^2
  /// Normal denklemleri:
  ///   [ Σx²  Σxy  Σx ] [ a ]   [ Σxz ]
  ///   [ Σxy  Σy²  Σy ] [ b ] = [ Σyz ]
  ///   [ Σx   Σy   N  ] [ c ]   [ Σz  ]
  /// Sayısal kararlılık için koordinatlar ortalama etrafında merkezlenir.
  static (double a, double b, double c) fitOrdinaryLeastSquares(
    List<Vec3> points,
  ) {
    final n = points.length;
    if (n < 3) {
      throw ArgumentError('OLS düzlem çözümü için en az 3 nokta gereklidir.');
    }

    double mx = 0, my = 0, mz = 0;
    for (final p in points) {
      mx += p.x;
      my += p.y;
      mz += p.z;
    }
    mx /= n;
    my /= n;
    mz /= n;

    double sxx = 0, sxy = 0, syy = 0;
    double sxz = 0, syz = 0;
    for (final p in points) {
      final dx = p.x - mx;
      final dy = p.y - my;
      final dz = p.z - mz;
      sxx += dx * dx;
      sxy += dx * dy;
      syy += dy * dy;
      sxz += dx * dz;
      syz += dy * dz;
    }

    final det = sxx * syy - sxy * sxy;
    if (det.abs() < 1e-12) {
      // Noktalar tek bir doğru boyunca hizalıysa yatay ortalama düzlem döndür
      return (0.0, 0.0, mz);
    }

    final a = (syy * sxz - sxy * syz) / det;
    final b = (sxx * syz - sxy * sxz) / det;
    final c = mz - a * mx - b * my;
    return (a, b, c);
  }

  /// Etek çokgeninin [minMarginMeters, maxMarginMeters] dışındaki zemin
  /// halkasından noktaları süzer (varsayılan 0.5 m – 1.5 m).
  static List<Vec3> extractGroundRingPoints({
    required List<Vec3> allPoints,
    required List<Vec2> toePolygon,
    double minMarginMeters = 0.5,
    double maxMarginMeters = 1.5,
    List<WallPlaneConstraint> walls = const [],
  }) {
    if (toePolygon.length < 3) return const [];

    final ring = <Vec3>[];
    for (final p in allPoints) {
      final pt2 = p.xy;
      // Duvarların arkasındaki noktalar zemin halkasına alınmaz
      var behindWall = false;
      for (final w in walls) {
        if (!w.isOnPileSide2D(pt2.x, pt2.y, toleranceMeters: 0.02)) {
          behindWall = true;
          break;
        }
      }
      if (behindWall) continue;

      if (GeometryUtils.isPointInPolygon(pt2, toePolygon)) continue;

      final dist = GeometryUtils.distanceToPolygonBoundary(pt2, toePolygon);
      if (dist >= minMarginMeters && dist <= maxMarginMeters) {
        ring.add(p);
      }
    }
    return ring;
  }

  /// Zemin halkasının 360° (veya duvarlarla sınırlı açık açı) boyunca kaç
  /// sektöründe veri olduğunu hesaplar (0..100%).
  static double computeGroundRingCoveragePercent({
    required List<Vec3> ringPoints,
    required List<Vec2> toePolygon,
    List<WallPlaneConstraint> walls = const [],
    int angularSectors = 24,
  }) {
    if (toePolygon.length < 3) return 0.0;
    final centroid = GeometryUtils.polygonCentroid(toePolygon);

    // Hangi açısal sektörlerin duvar tarafından fiziksel olarak kapatılmadığını bul
    var expectedSectors = 0;
    final activeMask = List<bool>.filled(angularSectors, false);
    final hitMask = List<bool>.filled(angularSectors, false);

    // Ortalama etek yarıçapı + 1.0 m mesafede sektör testi
    double avgRadius = 0.0;
    for (final v in toePolygon) {
      avgRadius += v.distanceTo(centroid);
    }
    avgRadius = (avgRadius / toePolygon.length) + 1.0;

    for (var s = 0; s < angularSectors; s++) {
      final angle = (s + 0.5) * (2.0 * math.pi / angularSectors) - math.pi;
      final probeX = centroid.x + math.cos(angle) * avgRadius;
      final probeY = centroid.y + math.sin(angle) * avgRadius;

      var blockedByWall = false;
      for (final w in walls) {
        if (!w.isOnPileSide2D(probeX, probeY)) {
          blockedByWall = true;
          break;
        }
      }
      if (!blockedByWall) {
        activeMask[s] = true;
        expectedSectors++;
      }
    }

    if (expectedSectors == 0) return 0.0;

    for (final p in ringPoints) {
      final angle = math.atan2(p.y - centroid.y, p.x - centroid.x);
      var idx = (((angle + math.pi) / (2.0 * math.pi)) * angularSectors).floor();
      idx = idx.clamp(0, angularSectors - 1);
      if (activeMask[idx]) {
        hitMask[idx] = true;
      }
    }

    final covered = hitMask.where((h) => h).length;
    return (covered / expectedSectors) * 100.0;
  }

  /// 1 cm zemin düzlemi hatasının hacme etkisi: ΔV_1cm = A_taban * 0.01 m³.
  static double oneCmGroundErrorM3(double footprintAreaM2) =>
      footprintAreaM2 * 0.01;

  static (double a, double b, double c)? _planeFromThreePoints(
    Vec3 p0,
    Vec3 p1,
    Vec3 p2,
  ) {
    final u = p1 - p0;
    final v = p2 - p0;
    final normal = u.cross(v);
    // Dikey veya doğrusal (dejenere) düzlem kontrolü
    if (normal.z.abs() < 1e-7) return null;
    final a = -normal.x / normal.z;
    final b = -normal.y / normal.z;
    final c = (normal.x * p0.x + normal.y * p0.y + normal.z * p0.z) / normal.z;
    return (a, b, c);
  }
}
