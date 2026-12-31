import 'confidence_stats.dart';
import 'geometry_types.dart';
import 'grid_cell.dart';
import 'scan_mode.dart';

/// 2.5D DSM hesaplama motorunun ürettiği tam hacim ve geometri sonucu.
class VolumeResult {
  final ScanMode mode;
  final DepthSensorType sensorType;

  /// Izgara adım boyutu (metre, varsayılan 0.10 m = 10 cm).
  final double gridResolutionMeters;

  /// Izgara boyutları.
  final int rows;
  final int cols;
  final double originX;
  final double originY;

  /// Dolgu hacmi V_fill (m³).
  final double fillVolumeM3;

  /// Kazı hacmi V_cut (m³).
  final double cutVolumeM3;

  /// Net hacim V_net = V_fill - V_cut (m³).
  final double netVolumeM3;

  /// Taban alanı A_taban (m²).
  final double footprintAreaM2;

  /// OBB uzunluk ve genişlik (m).
  final double lengthMeters;
  final double widthMeters;

  /// Maksimum yükseklik (veya hendek modunda maksimum derinlik) (m).
  final double maxHeightMeters;

  /// Ortalama yükseklik V / A_taban (m).
  final double averageHeightMeters;

  /// 1 cm zemin hatasının hacme etkisi: ΔV_1cm = A_taban * 0.01 (m³).
  final double oneCmGroundErrorM3;

  /// Referans zemin düzlemi.
  final GroundPlane groundPlane;

  /// Kilitli duvar düzlemleri (Duvar / Köşe / Bölme modlarında).
  final List<WallPlaneConstraint> walls;

  /// Etek çokgeni köşe noktaları (2D metre).
  final List<Vec2> toePolygon;

  /// Minimum alanlı çevreleyen dikdörtgen.
  final OrientedBoundingBox2D orientedBoundingBox;

  /// Güvenilirlik istatistikleri ve tarama kararı.
  final ConfidenceStats confidence;

  /// Toplam kullanılan nokta bulutu sayısı.
  final int totalPointCount;

  /// DSM hücreleri (satır öncelikli: index = row * cols + col).
  final List<GridCell> cells;

  const VolumeResult({
    required this.mode,
    required this.sensorType,
    required this.gridResolutionMeters,
    required this.rows,
    required this.cols,
    required this.originX,
    required this.originY,
    required this.fillVolumeM3,
    required this.cutVolumeM3,
    required this.netVolumeM3,
    required this.footprintAreaM2,
    required this.lengthMeters,
    required this.widthMeters,
    required this.maxHeightMeters,
    required this.averageHeightMeters,
    required this.oneCmGroundErrorM3,
    required this.groundPlane,
    required this.walls,
    required this.toePolygon,
    required this.orientedBoundingBox,
    required this.confidence,
    required this.totalPointCount,
    required this.cells,
  });

  /// Tarama moduna göre birincil gösterilecek hacim (m³).
  /// Hendek/Çukur modunda kazı hacmi, yığın modlarında dolgu hacmi.
  double get primaryVolumeM3 =>
      mode.isExcavation ? cutVolumeM3 : fillVolumeM3;

  /// Verilen yoğunluk (t/m³) için tahmini metrik tonaj.
  double estimatedMetricTons(double densityTonPerM3) =>
      primaryVolumeM3 * densityTonPerM3;

  GridCell? cellAt(int row, int col) {
    if (row < 0 || row >= rows || col < 0 || col >= cols) return null;
    return cells[row * cols + col];
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'sensorType': sensorType.name,
        'gridResolutionMeters': gridResolutionMeters,
        'rows': rows,
        'cols': cols,
        'originX': originX,
        'originY': originY,
        'fillVolumeM3': fillVolumeM3,
        'cutVolumeM3': cutVolumeM3,
        'netVolumeM3': netVolumeM3,
        'footprintAreaM2': footprintAreaM2,
        'lengthMeters': lengthMeters,
        'widthMeters': widthMeters,
        'maxHeightMeters': maxHeightMeters,
        'averageHeightMeters': averageHeightMeters,
        'oneCmGroundErrorM3': oneCmGroundErrorM3,
        'groundPlane': groundPlane.toJson(),
        'walls': walls.map((w) => w.toJson()).toList(),
        'toePolygon': toePolygon.map((v) => v.toJson()).toList(),
        'orientedBoundingBox': orientedBoundingBox.toJson(),
        'confidence': confidence.toJson(),
        'totalPointCount': totalPointCount,
        'cells': cells.map((c) => c.toJson()).toList(),
      };

  factory VolumeResult.fromJson(Map<String, dynamic> json) => VolumeResult(
        mode: ScanMode.values.byName(json['mode'] as String),
        sensorType: DepthSensorType.values.byName(json['sensorType'] as String),
        gridResolutionMeters: (json['gridResolutionMeters'] as num).toDouble(),
        rows: json['rows'] as int,
        cols: json['cols'] as int,
        originX: (json['originX'] as num).toDouble(),
        originY: (json['originY'] as num).toDouble(),
        fillVolumeM3: (json['fillVolumeM3'] as num).toDouble(),
        cutVolumeM3: (json['cutVolumeM3'] as num).toDouble(),
        netVolumeM3: (json['netVolumeM3'] as num).toDouble(),
        footprintAreaM2: (json['footprintAreaM2'] as num).toDouble(),
        lengthMeters: (json['lengthMeters'] as num).toDouble(),
        widthMeters: (json['widthMeters'] as num).toDouble(),
        maxHeightMeters: (json['maxHeightMeters'] as num).toDouble(),
        averageHeightMeters: (json['averageHeightMeters'] as num).toDouble(),
        oneCmGroundErrorM3: (json['oneCmGroundErrorM3'] as num).toDouble(),
        groundPlane: GroundPlane.fromJson(
          Map<String, dynamic>.from(json['groundPlane'] as Map),
        ),
        walls: (json['walls'] as List<dynamic>)
            .map((w) => WallPlaneConstraint.fromJson(
                  Map<String, dynamic>.from(w as Map),
                ))
            .toList(),
        toePolygon: (json['toePolygon'] as List<dynamic>)
            .map((v) => Vec2.fromJson(Map<String, dynamic>.from(v as Map)))
            .toList(),
        orientedBoundingBox: OrientedBoundingBox2D.fromJson(
          Map<String, dynamic>.from(json['orientedBoundingBox'] as Map),
        ),
        confidence: ConfidenceStats.fromJson(
          Map<String, dynamic>.from(json['confidence'] as Map),
        ),
        totalPointCount: json['totalPointCount'] as int,
        cells: (json['cells'] as List<dynamic>)
            .map((c) => GridCell.fromJson(Map<String, dynamic>.from(c as Map)))
            .toList(),
      );
}
