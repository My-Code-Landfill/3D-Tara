import 'dart:math' as math;

/// Canlı 3B tarama modeli için stüdyo görüntüleme stilleri.
enum LiveRenderStyle {
  textured,
  clay,
  sideBySide,
  wireframe;

  String labelTr() => switch (this) {
        LiveRenderStyle.textured => 'Dokulu',
        LiveRenderStyle.clay => 'Kil',
        LiveRenderStyle.sideBySide => 'Yan Yana',
        LiveRenderStyle.wireframe => 'Kafes',
      };

  String labelEn() => switch (this) {
        LiveRenderStyle.textured => 'Textured',
        LiveRenderStyle.clay => 'Clay',
        LiveRenderStyle.sideBySide => 'Split',
        LiveRenderStyle.wireframe => 'Wireframe',
      };
}

/// 3B canlı tarama sınır kutusu (metre, Z = yukarı).
class MeshBounds3D {
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double minZ;
  final double maxZ;

  const MeshBounds3D({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.minZ,
    required this.maxZ,
  });

  double get sizeX => math.max(0.0, maxX - minX);
  double get sizeY => math.max(0.0, maxY - minY);
  double get sizeZ => math.max(0.0, maxZ - minZ);

  double get centerX => (minX + maxX) * 0.5;
  double get centerY => (minY + maxY) * 0.5;
  double get centerZ => (minZ + maxZ) * 0.5;

  double get maxSpan => math.max(sizeX, math.max(sizeY, sizeZ));
}

/// Gerçek zamanlı canlı taramadan üretilen kapalı, RGB köşe renkli tam 3B üçgen ağı.
///
/// Koordinat sistemi: Sağ el, metre cinsinden, `Z` yukarı (taban `z ≈ 0`).
/// - `positions`: `[x0, y0, z0, x1, y1, z1, ...]` (uzunluk = `3 * vertexCount`)
/// - `colorsArgb`: `[0xFFRRGGBB, ...]` (uzunluk = `vertexCount`)
/// - `indices`: Dışa dönük saat yönünün tersi üçgen köşe indeksleri (`3 * triangleCount`)
class LiveMesh3D {
  final List<double> positions;
  final List<int> colorsArgb;
  final List<int> indices;
  final double coveragePercent;
  final int capturedFrames;
  final double estimatedDistanceMeters;

  const LiveMesh3D({
    required this.positions,
    required this.colorsArgb,
    required this.indices,
    required this.coveragePercent,
    required this.capturedFrames,
    this.estimatedDistanceMeters = 0.45,
  });

  static final Expando<MeshBounds3D> _boundsCache = Expando<MeshBounds3D>();
  static final Expando<List<double>> _normalsCache = Expando<List<double>>();

  int get vertexCount => positions.length ~/ 3;
  int get triangleCount => indices.length ~/ 3;
  bool get isEmpty => vertexCount < 3 || triangleCount < 1;

  /// Sınır kutusunu hesaplar (metre). Aynı ağ örneği için sonucu önbellekler.
  MeshBounds3D computeBounds() {
    final cached = _boundsCache[this];
    if (cached != null) return cached;

    if (vertexCount == 0) {
      const empty = MeshBounds3D(
        minX: 0,
        maxX: 0,
        minY: 0,
        maxY: 0,
        minZ: 0,
        maxZ: 0,
      );
      _boundsCache[this] = empty;
      return empty;
    }
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    double minZ = double.infinity, maxZ = -double.infinity;

    for (var i = 0; i + 2 < positions.length; i += 3) {
      final x = positions[i];
      final y = positions[i + 1];
      final z = positions[i + 2];
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      if (z < minZ) minZ = z;
      if (z > maxZ) maxZ = z;
    }

    final bounds = MeshBounds3D(
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      minZ: minZ,
      maxZ: maxZ,
    );
    _boundsCache[this] = bounds;
    return bounds;
  }

  /// Kapalı üçgen ağının kesin hacmini Diverjans Teoremi (işaretli dörtyüzlü toplamı)
  /// ile hesaplar (m³):
  /// $$V = \frac{1}{6} \left| \sum_{(a,b,c)} \mathbf{v}_a \cdot (\mathbf{v}_b \times \mathbf{v}_c) \right|$$
  double computeVolumeM3() {
    if (isEmpty) return 0.0;
    final b = computeBounds();
    final cx = b.centerX;
    final cy = b.centerY;
    final cz = b.centerZ;

    double signedSixVolume = 0.0;
    final vCount = vertexCount;
    for (var t = 0; t + 2 < indices.length; t += 3) {
      final ia = indices[t];
      final ib = indices[t + 1];
      final ic = indices[t + 2];
      if (ia < 0 || ib < 0 || ic < 0 || ia >= vCount || ib >= vCount || ic >= vCount) {
        continue;
      }

      final ax = positions[ia * 3] - cx;
      final ay = positions[ia * 3 + 1] - cy;
      final az = positions[ia * 3 + 2] - cz;

      final bx = positions[ib * 3] - cx;
      final by = positions[ib * 3 + 1] - cy;
      final bz = positions[ib * 3 + 2] - cz;

      final dx = positions[ic * 3] - cx;
      final dy = positions[ic * 3 + 1] - cy;
      final dz = positions[ic * 3 + 2] - cz;

      // b × c
      final crossX = by * dz - bz * dy;
      final crossY = bz * dx - bx * dz;
      final crossZ = bx * dy - by * dx;

      signedSixVolume += ax * crossX + ay * crossY + az * crossZ;
    }
    return signedSixVolume.abs() / 6.0;
  }

  /// Üçgen ağının toplam dış yüzey alanını hesaplar (m²).
  double computeSurfaceAreaM2() {
    if (isEmpty) return 0.0;
    double area = 0.0;
    final vCount = vertexCount;
    for (var t = 0; t + 2 < indices.length; t += 3) {
      final ia = indices[t];
      final ib = indices[t + 1];
      final ic = indices[t + 2];
      if (ia < 0 || ib < 0 || ic < 0 || ia >= vCount || ib >= vCount || ic >= vCount) {
        continue;
      }

      final ax = positions[ia * 3];
      final ay = positions[ia * 3 + 1];
      final az = positions[ia * 3 + 2];

      final ux = positions[ib * 3] - ax;
      final uy = positions[ib * 3 + 1] - ay;
      final uz = positions[ib * 3 + 2] - az;

      final vx = positions[ic * 3] - ax;
      final vy = positions[ic * 3 + 1] - ay;
      final vz = positions[ic * 3 + 2] - az;

      final nx = uy * vz - uz * vy;
      final ny = uz * vx - ux * vz;
      final nz = ux * vy - uy * vx;

      area += 0.5 * math.sqrt(nx * nx + ny * ny + nz * nz);
    }
    return area;
  }

  /// Pürüzsüz Gouraud/Phong gölgelendirme için alan-ağırlıklı köşe normallerini hesaplar.
  List<double> computeVertexNormals() {
    final cached = _normalsCache[this];
    if (cached != null) return cached;

    final vCount = vertexCount;
    final normals = List<double>.filled(vCount * 3, 0.0);

    for (var t = 0; t + 2 < indices.length; t += 3) {
      final ia = indices[t];
      final ib = indices[t + 1];
      final ic = indices[t + 2];
      if (ia < 0 || ib < 0 || ic < 0 || ia >= vCount || ib >= vCount || ic >= vCount) {
        continue;
      }

      final ax = positions[ia * 3];
      final ay = positions[ia * 3 + 1];
      final az = positions[ia * 3 + 2];

      final ux = positions[ib * 3] - ax;
      final uy = positions[ib * 3 + 1] - ay;
      final uz = positions[ib * 3 + 2] - az;

      final vx = positions[ic * 3] - ax;
      final vy = positions[ic * 3 + 1] - ay;
      final vz = positions[ic * 3 + 2] - az;

      final nx = uy * vz - uz * vy;
      final ny = uz * vx - ux * vz;
      final nz = ux * vy - uy * vx;

      normals[ia * 3] += nx;
      normals[ia * 3 + 1] += ny;
      normals[ia * 3 + 2] += nz;

      normals[ib * 3] += nx;
      normals[ib * 3 + 1] += ny;
      normals[ib * 3 + 2] += nz;

      normals[ic * 3] += nx;
      normals[ic * 3 + 1] += ny;
      normals[ic * 3 + 2] += nz;
    }

    for (var i = 0; i < vCount; i++) {
      final nx = normals[i * 3];
      final ny = normals[i * 3 + 1];
      final nz = normals[i * 3 + 2];
      final len = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (len > 1e-12) {
        normals[i * 3] = nx / len;
        normals[i * 3 + 1] = ny / len;
        normals[i * 3 + 2] = nz / len;
      } else {
        normals[i * 3 + 2] = 1.0;
      }
    }
    _normalsCache[this] = normals;
    return normals;
  }

  Map<String, dynamic> toJson() => {
        'positions': positions
            .map((v) => (v * 10000.0).round() / 10000.0)
            .toList(growable: false),
        'colorsArgb': colorsArgb,
        'indices': indices,
        'coveragePercent': coveragePercent,
        'capturedFrames': capturedFrames,
        'estimatedDistanceMeters': estimatedDistanceMeters,
      };

  factory LiveMesh3D.fromJson(Map<String, dynamic> json) => LiveMesh3D(
        positions: (json['positions'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(growable: false),
        colorsArgb: (json['colorsArgb'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(growable: false),
        indices: (json['indices'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(growable: false),
        coveragePercent: (json['coveragePercent'] as num?)?.toDouble() ?? 0.0,
        capturedFrames: (json['capturedFrames'] as num?)?.toInt() ?? 0,
        estimatedDistanceMeters:
            (json['estimatedDistanceMeters'] as num?)?.toDouble() ?? 0.45,
      );
}
