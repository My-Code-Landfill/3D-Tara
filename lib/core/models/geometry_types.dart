import 'dart:math' as math;

/// 2D noktası (metre cinsinden yer düzlemi koordinatı).
class Vec2 {
  final double x;
  final double y;

  const Vec2(this.x, this.y);

  Vec2 operator +(Vec2 other) => Vec2(x + other.x, y + other.y);
  Vec2 operator -(Vec2 other) => Vec2(x - other.x, y - other.y);
  Vec2 operator *(double s) => Vec2(x * s, y * s);

  double dot(Vec2 other) => x * other.x + y * other.y;
  double cross(Vec2 other) => x * other.y - y * other.x;
  double get length => math.sqrt(x * x + y * y);
  double distanceTo(Vec2 other) => (this - other).length;

  Map<String, dynamic> toJson() => {'x': x, 'y': y};
  factory Vec2.fromJson(Map<String, dynamic> json) =>
      Vec2((json['x'] as num).toDouble(), (json['y'] as num).toDouble());

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Vec2 &&
          (x - other.x).abs() < 1e-9 &&
          (y - other.y).abs() < 1e-9;

  @override
  int get hashCode => Object.hash(x.toStringAsFixed(6), y.toStringAsFixed(6));

  @override
  String toString() => 'Vec2(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})';
}

/// 3D nokta / vektör (metre, sağ el koordinat sistemi; Z = yukarı).
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) => Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 normalized() {
    final len = length;
    if (len < 1e-12) return const Vec3(0, 0, 0);
    return Vec3(x / len, y / len, z / len);
  }

  Vec2 get xy => Vec2(x, y);

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z};
  factory Vec3.fromJson(Map<String, dynamic> json) => Vec3(
        (json['x'] as num).toDouble(),
        (json['y'] as num).toDouble(),
        (json['z'] as num).toDouble(),
      );

  @override
  String toString() =>
      'Vec3(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})';
}

/// Zemin referans düzlemi: z_base(x, y) = a*x + b*y + c
class GroundPlane {
  final double a;
  final double b;
  final double c;

  /// Düzlem uyum hatası (Root Mean Square Error, metre cinsinden).
  final double rmseMeters;

  /// RANSAC iç nokta (inlier) sayısı.
  final int inlierCount;

  /// Toplam aday zemin noktası sayısı.
  final int totalSampleCount;

  const GroundPlane({
    required this.a,
    required this.b,
    required this.c,
    required this.rmseMeters,
    required this.inlierCount,
    required this.totalSampleCount,
  });

  double evaluateZ(double x, double y) => a * x + b * y + c;

  /// Düzlem uyum hatası (cm).
  double get rmseCm => rmseMeters * 100.0;

  /// Düzlem eğim açısı (derece).
  double get slopeDegrees {
    final gradNorm = math.sqrt(a * a + b * b);
    return math.atan(gradNorm) * 180.0 / math.pi;
  }

  /// İç nokta oranı [0, 1].
  double get inlierRatio =>
      totalSampleCount == 0 ? 0.0 : inlierCount / totalSampleCount;

  /// Birim normal vektörü (yukarı bakan).
  Vec3 get normal => Vec3(-a, -b, 1.0).normalized();

  Map<String, dynamic> toJson() => {
        'a': a,
        'b': b,
        'c': c,
        'rmseMeters': rmseMeters,
        'inlierCount': inlierCount,
        'totalSampleCount': totalSampleCount,
      };

  factory GroundPlane.fromJson(Map<String, dynamic> json) => GroundPlane(
        a: (json['a'] as num).toDouble(),
        b: (json['b'] as num).toDouble(),
        c: (json['c'] as num).toDouble(),
        rmseMeters: (json['rmseMeters'] as num).toDouble(),
        inlierCount: json['inlierCount'] as int,
        totalSampleCount: json['totalSampleCount'] as int,
      );
}

/// Duvar / Köşe / Bölme modlarında kilitlenen dikey düzlem kısıtı:
/// n_x * x + n_y * y + n_z * z + d = 0
/// Yığın tarafı: signedDistance(p) >= 0 olacak şekilde yönlendirilir.
class WallPlaneConstraint {
  final String id;
  final String label;
  final Vec3 normal;
  final double d;
  final double lockConfidence; // 0..1

  const WallPlaneConstraint({
    required this.id,
    required this.label,
    required this.normal,
    required this.d,
    this.lockConfidence = 1.0,
  });

  /// Noktanın duvar düzlemine işaretli mesafesi (metre).
  /// >= 0 ise yığının geçerli tarafındadır; < 0 ise duvarın arkasındadır (kırpılır).
  double signedDistance(Vec3 p) {
    final len = normal.length;
    if (len < 1e-12) return 0.0;
    return (normal.x * p.x + normal.y * p.y + normal.z * p.z + d) / len;
  }

  /// 2D planda dikey duvar için işaretli mesafe (n_z ≈ 0 varsayımı).
  double signedDistance2D(double x, double y) {
    final len2D = math.sqrt(normal.x * normal.x + normal.y * normal.y);
    if (len2D < 1e-9) return 0.0;
    return (normal.x * x + normal.y * y + d) / len2D;
  }

  /// Noktanın yığın tarafında (geçerli bölgede) olup olmadığı.
  bool isOnPileSide2D(double x, double y, {double toleranceMeters = 0.0}) =>
      signedDistance2D(x, y) >= -toleranceMeters;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'normal': normal.toJson(),
        'd': d,
        'lockConfidence': lockConfidence,
      };

  factory WallPlaneConstraint.fromJson(Map<String, dynamic> json) =>
      WallPlaneConstraint(
        id: json['id'] as String,
        label: json['label'] as String,
        normal: Vec3.fromJson(json['normal'] as Map<String, dynamic>),
        d: (json['d'] as num).toDouble(),
        lockConfidence: (json['lockConfidence'] as num?)?.toDouble() ?? 1.0,
      );
}

/// Etek çokgeninin Minimum Alanlı Çevreleyen Dikdörtgeni (OBB).
class OrientedBoundingBox2D {
  final Vec2 center;
  final double lengthMeters; // Uzun kenar
  final double widthMeters; // Kısa kenar
  final double angleRadians; // Uzun eksen açısı
  final List<Vec2> corners; // 4 köşe noktası

  const OrientedBoundingBox2D({
    required this.center,
    required this.lengthMeters,
    required this.widthMeters,
    required this.angleRadians,
    required this.corners,
  });

  Map<String, dynamic> toJson() => {
        'center': center.toJson(),
        'lengthMeters': lengthMeters,
        'widthMeters': widthMeters,
        'angleRadians': angleRadians,
        'corners': corners.map((c) => c.toJson()).toList(),
      };

  factory OrientedBoundingBox2D.fromJson(Map<String, dynamic> json) =>
      OrientedBoundingBox2D(
        center: Vec2.fromJson(json['center'] as Map<String, dynamic>),
        lengthMeters: (json['lengthMeters'] as num).toDouble(),
        widthMeters: (json['widthMeters'] as num).toDouble(),
        angleRadians: (json['angleRadians'] as num).toDouble(),
        corners: (json['corners'] as List<dynamic>)
            .map((e) => Vec2.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Marching Squares ile üretilen tek bir eşyükselti eğrisi parçası/polilini.
class ContourLine {
  final double elevationMeters;
  final bool isMajor;
  final List<Vec2> points;

  const ContourLine({
    required this.elevationMeters,
    required this.isMajor,
    required this.points,
  });
}

/// Ham 3D gözlem noktası (LiDAR / Depth / Photogrammetry füzyonundan gelen).
class MeasuredPoint3D {
  final double x;
  final double y;
  final double z;

  /// Bu noktanın kaç farklı anahtar kareden gözlendiği.
  final int observationCount;

  /// En iyi üçgenleme açısı (derece).
  final double triangulationAngleDeg;

  /// Sensör / derinlik belirsizliği standart sapması (metre).
  final double depthStdDevMeters;

  /// Kameraya ortalama mesafe (metre).
  final double cameraDistanceMeters;

  /// RGB renk (0xAARRGGBB), fotoğraf dokulama / önizleme için.
  final int? colorArgb;

  const MeasuredPoint3D({
    required this.x,
    required this.y,
    required this.z,
    this.observationCount = 4,
    this.triangulationAngleDeg = 22.0,
    this.depthStdDevMeters = 0.01,
    this.cameraDistanceMeters = 2.2,
    this.colorArgb,
  });

  Vec3 get position => Vec3(x, y, z);

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'z': z,
        'obs': observationCount,
        'ang': triangulationAngleDeg,
        'std': depthStdDevMeters,
        'dist': cameraDistanceMeters,
        if (colorArgb != null) 'c': colorArgb,
      };

  factory MeasuredPoint3D.fromJson(Map<String, dynamic> json) =>
      MeasuredPoint3D(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        z: (json['z'] as num).toDouble(),
        observationCount: json['obs'] as int? ?? 4,
        triangulationAngleDeg: (json['ang'] as num?)?.toDouble() ?? 22.0,
        depthStdDevMeters: (json['std'] as num?)?.toDouble() ?? 0.01,
        cameraDistanceMeters: (json['dist'] as num?)?.toDouble() ?? 2.2,
        colorArgb: json['c'] as int?,
      );
}
