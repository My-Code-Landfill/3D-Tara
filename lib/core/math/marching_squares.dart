import 'dart:math' as math;

import '../models/geometry_types.dart';
import '../models/volume_result.dart';

/// DSM yükseklik ızgarası (Δh) üzerinden Marching Squares algoritması ile
/// eşyükselti eğrileri (contour lines) üreteci.
///
/// Desteklenen aralıklar: Otomatik veya 0.25 m / 0.50 m / 1.0 m.
/// Ana (kalın/etiketli) eğriler: 0.25 m ve 0.50 m için her 1.0 m'de,
/// 1.0 m aralığı için her 2.0 m'de bir işaretlenir.
class MarchingSquaresContourGenerator {
  /// Yığın veya küçük nesne yüksekliğine göre en okunaklı eşyükselti aralığını otomatik seçer.
  static double selectAutoInterval(double maxHeightMeters) {
    if (maxHeightMeters <= 0.30) return 0.02;
    if (maxHeightMeters <= 0.80) return 0.05;
    if (maxHeightMeters <= 2.5) return 0.25;
    if (maxHeightMeters <= 6.0) return 0.50;
    return 1.0;
  }

  /// Verilen [VolumeResult] DSM ızgarasından tüm eşyükselti eğrilerini üretir.
  static List<ContourLine> generate(
    VolumeResult result, {
    double? intervalMeters,
  }) {
    final rows = result.rows;
    final cols = result.cols;
    if (rows < 2 || cols < 2) return const [];

    final step =
        intervalMeters ?? selectAutoInterval(result.maxHeightMeters);
    if (!step.isFinite || step <= 0.0) return const [];
    final majorStep = step >= 1.0 ? 2.0 : 1.0;

    // Yığın modunda pozitif yükseklik, hendek modunda pozitif derinlik alanı
    final isExcavation = result.mode.isExcavation;
    double valueAt(int r, int c) {
      final cell = result.cells[r * cols + c];
      if (!cell.insideToePolygon) return 0.0;
      return isExcavation
          ? math.max(0.0, -cell.deltaH)
          : math.max(0.0, cell.deltaH);
    }

    double maxVal = 0.0;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final v = valueAt(r, c);
        if (v > maxVal) maxVal = v;
      }
    }

    if (maxVal < step) return const [];

    final contours = <ContourLine>[];
    final levelCount = (maxVal / step).floor();

    for (var k = 1; k <= levelCount; k++) {
      final level = k * step;
      final isMajor = ((level / majorStep) - (level / majorStep).round()).abs() <
          1e-6;
      final segments = <(Vec2, Vec2)>[];

      for (var r = 0; r < rows - 1; r++) {
        final y0 = result.originY + (r + 0.5) * result.gridResolutionMeters;
        final y1 = result.originY + (r + 1.5) * result.gridResolutionMeters;

        for (var c = 0; c < cols - 1; c++) {
          final x0 = result.originX + (c + 0.5) * result.gridResolutionMeters;
          final x1 = result.originX + (c + 1.5) * result.gridResolutionMeters;

          // Dört köşe:
          // v3 (TL) --- v2 (TR)
          //    |           |
          // v0 (BL) --- v1 (BR)
          final v0 = valueAt(r, c);
          final v1 = valueAt(r, c + 1);
          final v2 = valueAt(r + 1, c + 1);
          final v3 = valueAt(r + 1, c);

          int code = 0;
          if (v0 >= level) code |= 1;
          if (v1 >= level) code |= 2;
          if (v2 >= level) code |= 4;
          if (v3 >= level) code |= 8;

          if (code == 0 || code == 15) continue;

          Vec2 interp(Vec2 a, Vec2 b, double va, double vb) {
            final denom = vb - va;
            final t = denom.abs() < 1e-12
                ? 0.5
                : ((level - va) / denom).clamp(0.0, 1.0);
            return Vec2(a.x + t * (b.x - a.x), a.y + t * (b.y - a.y));
          }

          final p0 = Vec2(x0, y0);
          final p1 = Vec2(x1, y0);
          final p2 = Vec2(x1, y1);
          final p3 = Vec2(x0, y1);

          // Kenar kesişimleri:
          // bottom (0): p0-p1, right (1): p1-p2, top (2): p3-p2, left (3): p0-p3
          Vec2 eBottom() => interp(p0, p1, v0, v1);
          Vec2 eRight() => interp(p1, p2, v1, v2);
          Vec2 eTop() => interp(p3, p2, v3, v2);
          Vec2 eLeft() => interp(p0, p3, v0, v3);

          switch (code) {
            case 1:
            case 14:
              segments.add((eLeft(), eBottom()));
              break;
            case 2:
            case 13:
              segments.add((eBottom(), eRight()));
              break;
            case 3:
            case 12:
              segments.add((eLeft(), eRight()));
              break;
            case 4:
            case 11:
              segments.add((eRight(), eTop()));
              break;
            case 5:
              // Belirsiz eyer (saddle) durumu: merkez ortalama ile çöz
              final center = 0.25 * (v0 + v1 + v2 + v3);
              if (center >= level) {
                segments.add((eLeft(), eTop()));
                segments.add((eBottom(), eRight()));
              } else {
                segments.add((eLeft(), eBottom()));
                segments.add((eRight(), eTop()));
              }
              break;
            case 6:
            case 9:
              segments.add((eBottom(), eTop()));
              break;
            case 7:
            case 8:
              segments.add((eLeft(), eTop()));
              break;
            case 10:
              final center = 0.25 * (v0 + v1 + v2 + v3);
              if (center >= level) {
                segments.add((eLeft(), eBottom()));
                segments.add((eRight(), eTop()));
              } else {
                segments.add((eLeft(), eTop()));
                segments.add((eBottom(), eRight()));
              }
              break;
          }
        }
      }

      // Doğru parçalarını sürekli polilinlere birleştir
      final polylines = _stitchSegments(segments);
      for (final poly in polylines) {
        if (poly.length >= 2) {
          contours.add(
            ContourLine(
              elevationMeters: level,
              isMajor: isMajor,
              points: poly,
            ),
          );
        }
      }
    }

    return contours;
  }

  static List<List<Vec2>> _stitchSegments(List<(Vec2, Vec2)> segments) {
    if (segments.isEmpty) return const [];
    const eps = 1e-4;
    final used = List<bool>.filled(segments.length, false);
    final result = <List<Vec2>>[];

    bool same(Vec2 a, Vec2 b) =>
        (a.x - b.x).abs() < eps && (a.y - b.y).abs() < eps;

    for (var i = 0; i < segments.length; i++) {
      if (used[i]) continue;
      used[i] = true;
      final chain = <Vec2>[segments[i].$1, segments[i].$2];

      var extended = true;
      while (extended) {
        extended = false;
        for (var j = 0; j < segments.length; j++) {
          if (used[j]) continue;
          final (a, b) = segments[j];
          if (same(chain.last, a)) {
            chain.add(b);
            used[j] = true;
            extended = true;
          } else if (same(chain.last, b)) {
            chain.add(a);
            used[j] = true;
            extended = true;
          } else if (same(chain.first, b)) {
            chain.insert(0, a);
            used[j] = true;
            extended = true;
          } else if (same(chain.first, a)) {
            chain.insert(0, b);
            used[j] = true;
            extended = true;
          }
        }
      }
      result.add(chain);
    }

    return result;
  }
}
