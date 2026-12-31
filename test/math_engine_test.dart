import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tara3d/core/math/best_fit_plane.dart';
import 'package:tara3d/core/math/dsm_volume_engine.dart';
import 'package:tara3d/core/math/geometry_utils.dart';
import 'package:tara3d/core/math/live_3d_reconstruction_engine.dart';
import 'package:tara3d/core/math/object_segmentation_engine.dart';
import 'package:tara3d/core/math/marching_squares.dart';
import 'package:tara3d/core/math/material_catalog.dart';
import 'package:tara3d/core/models/confidence_stats.dart';
import 'package:tara3d/core/models/geometry_types.dart';
import 'package:tara3d/core/models/grid_cell.dart';
import 'package:tara3d/core/models/live_mesh_3d.dart';
import 'package:tara3d/core/models/scan_mode.dart';
import 'package:tara3d/core/models/scan_record.dart';
import 'package:tara3d/core/models/volume_result.dart';
import 'package:tara3d/core/models/processing_progress.dart';
import 'package:tara3d/features/reporting/model_3d_exporter.dart';
import 'package:tara3d/features/reporting/pdf_report_generator.dart';
import 'package:tara3d/features/scan/scan_capture_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sentetik haritacılık nokta bulutu üreteci (5 cm örneklem adımıyla
/// DSM 10 cm hücre merkezlerini tam dolduracak yoğunlukta).
List<MeasuredPoint3D> _sampleSurface({
  required double minX,
  required double maxX,
  required double minY,
  required double maxY,
  required double step,
  required double Function(double x, double y) zFn,
  bool Function(double x, double y)? skipFn,
}) {
  final pts = <MeasuredPoint3D>[];
  for (var y = minY; y <= maxY + 1e-9; y += step) {
    for (var x = minX; x <= maxX + 1e-9; x += step) {
      if (skipFn != null && skipFn(x, y)) continue;
      pts.add(
        MeasuredPoint3D(
          x: x,
          y: y,
          z: zFn(x, y),
          observationCount: 6,
          triangulationAngleDeg: 25.0,
          depthStdDevMeters: 0.008,
          cameraDistanceMeters: 2.0,
        ),
      );
    }
  }
  return pts;
}

/// Dairesel çokgen (N köşe) yardımcı üreteci.
List<Vec2> _circlePolygon(double radius, {int sides = 64}) {
  return List.generate(sides, (i) {
    final a = (2.0 * math.pi * i) / sides;
    return Vec2(radius * math.cos(a), radius * math.sin(a));
  });
}

void main() {
  group('3DTARA Çekirdek Haritacılık & Hacim Motoru Doğrulama Paketi (<%1 Hata)',
      () {
    test('1. Dairesel Koni (Açık Yığın) — Hacim ve Boyutlar <%1 Hata', () {
      const r = 3.0;
      const h = 2.0;
      const exactVolume = (1.0 / 3.0) * math.pi * r * r * h; // 18.849556 m³

      final points = _sampleSurface(
        minX: -4.6,
        maxX: 4.6,
        minY: -4.6,
        maxY: 4.6,
        step: 0.05,
        zFn: (x, y) {
          final d = math.sqrt(x * x + y * y);
          return d <= r ? h * (1.0 - d / r) : 0.0;
        },
      );

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.10,
        manualToePolygon: _circlePolygon(r),
      );

      final relError =
          ((result.fillVolumeM3 - exactVolume).abs() / exactVolume) * 100.0;
      expect(relError, lessThan(1.0),
          reason:
              'Koni hacim hatası %${relError.toStringAsFixed(3)} (ölçülen=${result.fillVolumeM3.toStringAsFixed(3)}, gerçek=${exactVolume.toStringAsFixed(3)})');
      expect(result.cutVolumeM3, closeTo(0.0, 1e-6));
      expect(result.maxHeightMeters, closeTo(h, 0.06));
      expect(result.lengthMeters, closeTo(2 * r, 0.08));
      expect(result.widthMeters, closeTo(2 * r, 0.08));
      expect(result.oneCmGroundErrorM3,
          closeTo(result.footprintAreaM2 * 0.01, 1e-9));
      expect(result.confidence.verdict, ScanVerdict.goodScan);
      expect(result.confidence.measuredPercent, greaterThan(95.0));
    });

    test('2. Kesik Kare Piramit (Frustum) — Hacim <%1 Hata', () {
      const a = 4.0; // Alt kenar
      const b = 2.0; // Üst kenar
      const h = 1.8;
      const exactVolume = (h / 3.0) * (a * a + a * b + b * b); // 16.80 m³

      const halfA = a / 2.0;
      const halfB = b / 2.0;

      final points = _sampleSurface(
        minX: -3.5,
        maxX: 3.5,
        minY: -3.5,
        maxY: 3.5,
        step: 0.05,
        zFn: (x, y) {
          final m = math.max(x.abs(), y.abs());
          if (m <= halfB) return h;
          if (m <= halfA) {
            return h * (halfA - m) / (halfA - halfB);
          }
          return 0.0;
        },
      );

      const toe = [
        Vec2(-halfA, -halfA),
        Vec2(halfA, -halfA),
        Vec2(halfA, halfA),
        Vec2(-halfA, halfA),
      ];

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.10,
        manualToePolygon: toe,
      );

      final relError =
          ((result.fillVolumeM3 - exactVolume).abs() / exactVolume) * 100.0;
      expect(relError, lessThan(1.0),
          reason:
              'Kesik piramit hatası %${relError.toStringAsFixed(3)} (ölçülen=${result.fillVolumeM3.toStringAsFixed(3)}, gerçek=$exactVolume)');
      expect(result.footprintAreaM2, closeTo(a * a, 0.2));
      expect(result.maxHeightMeters, closeTo(h, 0.02));
      expect(result.confidence.verdict, ScanVerdict.goodScan);
    });

    test(
        '3. Eğimli Zeminde Yığın + Aykırı Değerler (RANSAC+OLS) — Düzlem & Hacim <%1 Hata',
        () {
      // Eğimli arazi: z_base(x, y) = 0.12*x - 0.08*y + 0.50
      const trueA = 0.12;
      const trueB = -0.08;
      const trueC = 0.50;
      const r = 3.0;
      const h = 2.0;
      const exactVolume = (1.0 / 3.0) * math.pi * r * r * h; // 18.849556 m³

      final rng = math.Random(101);
      final points = _sampleSurface(
        minX: -4.6,
        maxX: 4.6,
        minY: -4.6,
        maxY: 4.6,
        step: 0.05,
        zFn: (x, y) {
          final baseZ = trueA * x + trueB * y + trueC;
          final d = math.sqrt(x * x + y * y);
          if (d <= r) {
            return baseZ + h * (1.0 - d / r);
          }
          // Zemin halkasına %8 oranında taş/ot/ekipman aykırı değeri enjekte et
          if (rng.nextDouble() < 0.08) {
            return baseZ + (rng.nextBool() ? 0.35 : -0.25);
          }
          return baseZ;
        },
      );

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.10,
        manualToePolygon: _circlePolygon(r),
      );

      expect(result.groundPlane.a, closeTo(trueA, 0.002));
      expect(result.groundPlane.b, closeTo(trueB, 0.002));
      expect(result.groundPlane.c, closeTo(trueC, 0.005));
      expect(result.groundPlane.rmseCm, lessThan(0.5));

      final relError =
          ((result.fillVolumeM3 - exactVolume).abs() / exactVolume) * 100.0;
      expect(relError, lessThan(1.0),
          reason:
              'Eğimli zeminde hacim hatası %${relError.toStringAsFixed(3)}');
    });

    test('4. Duvara Yaslı Yarım Koni (Against a Wall) — Kırpma & Hacim <%1 Hata',
        () {
      const r = 3.0;
      const h = 2.0;
      const exactHalfConeVolume =
          (1.0 / 6.0) * math.pi * r * r * h; // 9.424778 m³

      // Duvar düzlemi: x = 0, normal (+1, 0, 0), d = 0 -> yığın tarafı x >= 0
      const wall = WallPlaneConstraint(
        id: 'wall_back',
        label: 'Arka Duvar',
        normal: Vec3(1, 0, 0),
        d: 0.0,
        lockConfidence: 0.95,
      );

      final points = _sampleSurface(
        minX: -1.5, // Duvar arkasında kasıtlı gürültü noktaları (kırpılmalı!)
        maxX: 4.6,
        minY: -4.6,
        maxY: 4.6,
        step: 0.05,
        zFn: (x, y) {
          final d = math.sqrt(x * x + y * y);
          if (x < 0) return 1.5; // Duvar arkası istenmeyen kütle
          return d <= r ? h * (1.0 - d / r) : 0.0;
        },
      );

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.againstWall,
        sensorType: DepthSensorType.lidar,
        walls: const [wall],
        gridResolutionMeters: 0.10,
        manualToePolygon: _circlePolygon(r),
      );

      final relError =
          ((result.fillVolumeM3 - exactHalfConeVolume).abs() /
                  exactHalfConeVolume) *
              100.0;
      expect(relError, lessThan(1.0),
          reason:
              'Duvara yaslı yarım koni hatası %${relError.toStringAsFixed(3)} '
              '(ölçülen=${result.fillVolumeM3.toStringAsFixed(3)}, gerçek=${exactHalfConeVolume.toStringAsFixed(3)})');
      expect(result.confidence.verdict, ScanVerdict.goodScan);
    });

    test('5. Dikdörtgen Hendek / Çukur (Trench or Hole) — Kazı Hacmi <%1 Hata',
        () {
      const length = 4.0;
      const width = 2.0;
      const depth = 1.5;
      const exactCutVolume = length * width * depth; // 12.00 m³

      const halfL = length / 2.0;
      const halfW = width / 2.0;

      // Hendek tabanının küçük bir bölgesini (0.3 m x 0.3 m) kameradan gizle ->
      // enterpole edilmeli ve "unmeasured" olarak işaretlenmeli!
      final points = _sampleSurface(
        minX: -3.5,
        maxX: 3.5,
        minY: -2.5,
        maxY: 2.5,
        step: 0.05,
        skipFn: (x, y) => x.abs() < 0.15 && y.abs() < 0.15,
        zFn: (x, y) {
          final inside = x.abs() <= halfL && y.abs() <= halfW;
          return inside ? -depth : 0.0;
        },
      );

      const toe = [
        Vec2(-halfL, -halfW),
        Vec2(halfL, -halfW),
        Vec2(halfL, halfW),
        Vec2(-halfL, halfW),
      ];

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.trenchOrHole,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.10,
        manualToePolygon: toe,
      );

      final relError =
          ((result.primaryVolumeM3 - exactCutVolume).abs() / exactCutVolume) *
              100.0;
      expect(relError, lessThan(1.0),
          reason:
              'Hendek kazı hacmi hatası %${relError.toStringAsFixed(3)} '
              '(ölçülen=${result.primaryVolumeM3.toStringAsFixed(3)}, gerçek=$exactCutVolume)');
      expect(result.fillVolumeM3, closeTo(0.0, 1e-6));
      expect(result.cutVolumeM3, equals(result.primaryVolumeM3));
      expect(result.confidence.unmeasuredPercent, greaterThan(0.0),
          reason: 'Görünmeyen taban bölgesi "Taranmadı/Tahmini" işaretlenmeli');
      expect(
        result.cells.any((c) =>
            c.insideToePolygon &&
            c.isInterpolated &&
            c.confidenceClass == CellConfidenceClass.unmeasured),
        isTrue,
      );
    });

    test('6. Rotating Calipers OBB — 35° Döndürülmüş Dikdörtgen Boyut Doğruluğu',
        () {
      const trueL = 5.0;
      const trueW = 2.5;
      const theta = 35.0 * math.pi / 180.0;
      final cosT = math.cos(theta);
      final sinT = math.sin(theta);

      Vec2 rot(double x, double y) =>
          Vec2(x * cosT - y * sinT + 1.2, x * sinT + y * cosT - 0.7);

      final rect = [
        rot(-trueL / 2, -trueW / 2),
        rot(trueL / 2, -trueW / 2),
        rot(trueL / 2, trueW / 2),
        rot(-trueL / 2, trueW / 2),
      ];

      final obb = GeometryUtils.computeOrientedBoundingBox(rect);
      expect(obb.lengthMeters, closeTo(trueL, 1e-6));
      expect(obb.widthMeters, closeTo(trueW, 1e-6));
    });

    test('7. Marching Squares Eşyükselti Eğrileri (0.25 m aralık, 1 m kalın)',
        () {
      const r = 2.5;
      const h = 2.0;
      final points = _sampleSurface(
        minX: -4.0,
        maxX: 4.0,
        minY: -4.0,
        maxY: 4.0,
        step: 0.05,
        zFn: (x, y) {
          final d = math.sqrt(x * x + y * y);
          return d <= r ? h * (1.0 - d / r) : 0.0;
        },
      );

      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        manualToePolygon: _circlePolygon(r),
      );

      final contours = MarchingSquaresContourGenerator.generate(
        result,
        intervalMeters: 0.25,
      );
      expect(contours, isNotEmpty);
      expect(
        contours.any((c) => c.isMajor && (c.elevationMeters - 1.0).abs() < 1e-6),
        isTrue,
        reason: '1.0 m ana (kalın) eşyükselti eğrisi üretilmelidir.',
      );
    });

    test('8. 16 Yerleşik Malzeme, Özel Yoğunluk ve Birim Dönüşümleri', () {
      final catalog = MaterialCatalogService();
      expect(MaterialCatalogService.builtInMaterials.length, equals(16));

      final wetSand = catalog.findById('wet_sand');
      expect(wetSand.densityTonPerM3, equals(1.80));

      final custom = catalog.addCustomMaterial(
        nameTr: 'Özel Bazalt Mıcır 11-22',
        densityTonPerM3: 1.72,
        supplierNote: 'Tedarikçi Kantar Testi',
      );
      expect(catalog.allMaterials.length, equals(17));
      expect(custom.isCustom, isTrue);

      // 10 m³ dönüşümleri
      expect(
        MaterialCatalogService.convertVolumeFromM3(10.0, VolumeUnit.cubicYards),
        closeTo(13.0795, 1e-4),
      );
      expect(
        MaterialCatalogService.convertVolumeFromM3(10.0, VolumeUnit.cubicFeet),
        closeTo(353.147, 1e-3),
      );

      // Tonaj hesabı: 10 m³ * 1.60 t/m³ = 16.0 metric ton
      final metricTons = MaterialCatalogService.calculateWeight(
        volumeM3: 10.0,
        densityTonPerM3: 1.60,
        targetUnit: WeightUnit.metricTons,
      );
      final usTons = MaterialCatalogService.calculateWeight(
        volumeM3: 10.0,
        densityTonPerM3: 1.60,
        targetUnit: WeightUnit.usShortTons,
      );
      final kg = MaterialCatalogService.calculateWeight(
        volumeM3: 10.0,
        densityTonPerM3: 1.60,
        targetUnit: WeightUnit.kilograms,
      );
      expect(metricTons, closeTo(16.0, 1e-9));
      expect(usTons, closeTo(16.0 * 1.10231, 1e-4));
      expect(kg, closeTo(16000.0, 1e-9));
    });

    test('9. "Tahmin Yapmama" Koruması — Bölme (3 Duvar) Eksikse Reddeder', () {
      final points = _sampleSurface(
        minX: -2.0,
        maxX: 2.0,
        minY: -2.0,
        maxY: 2.0,
        step: 0.10,
        zFn: (x, y) => math.max(0.0, 1.0 - 0.5 * math.sqrt(x * x + y * y)),
      );

      // Bölme (In a Bay) 3 duvar gerektirir; yalnızca 1 duvar verildi
      final result = DsmVolumeEngine.compute(
        points: points,
        mode: ScanMode.inBay,
        sensorType: DepthSensorType.lidar,
        walls: const [
          WallPlaneConstraint(
            id: 'w1',
            label: 'Arka Duvar',
            normal: Vec3(1, 0, 0),
            d: 2.0,
          ),
        ],
        manualToePolygon: _circlePolygon(1.5),
      );

      expect(result.confidence.verdict, ScanVerdict.insufficientData);
      expect(result.confidence.verdict.isValidMeasurement, isFalse);
      expect(result.confidence.warningsTr, isNotEmpty);
    });

    test('10. RANSAC Düzlem Fit — Doğrudan Birim Testi', () {
      final pts = <Vec3>[];
      for (var x = -3.0; x <= 3.0; x += 0.5) {
        for (var y = -3.0; y <= 3.0; y += 0.5) {
          pts.add(Vec3(x, y, 0.05 * x - 0.10 * y + 1.25));
        }
      }
      // 10 adet ağır aykırı değer ekle
      for (var k = 0; k < 10; k++) {
        pts.add(Vec3(k * 0.2 - 1.0, 0.5, 4.5));
      }

      final plane = BestFitPlaneCalculator.fitRansacOls(pts);
      expect(plane.a, closeTo(0.05, 1e-6));
      expect(plane.b, closeTo(-0.10, 1e-6));
      expect(plane.c, closeTo(1.25, 1e-6));
      expect(plane.rmseCm, closeTo(0.0, 1e-4));
    });

    test('11. Küçük Nesne Tarama Modu (20×16×12 cm Prizma) — <%1 Hata', () {
      // Gerçek hacim: 0.20 * 0.16 * 0.12 = 0.00384 m³ (3.84 L)
      const halfX = 0.10;
      const halfY = 0.08;
      const height = 0.12;
      const expectedVol = (2 * halfX) * (2 * halfY) * height;

      final pts = <MeasuredPoint3D>[];
      for (var y = -0.32; y <= 0.32 + 1e-9; y += 0.005) {
        for (var x = -0.34; x <= 0.34 + 1e-9; x += 0.005) {
          final inside = x.abs() <= halfX && y.abs() <= halfY;
          pts.add(
            MeasuredPoint3D(
              x: x,
              y: y,
              z: inside ? height : 0.0,
              observationCount: 8,
              triangulationAngleDeg: 28.0,
              depthStdDevMeters: 0.002,
              cameraDistanceMeters: 0.45,
              colorArgb: inside ? 0xFFD97724 : 0xFF555555,
            ),
          );
        }
      }

      final result = DsmVolumeEngine.compute(
        points: pts,
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.01,
        manualToePolygon: const [
          Vec2(-halfX, -halfY),
          Vec2(halfX, -halfY),
          Vec2(halfX, halfY),
          Vec2(-halfX, halfY),
        ],
      );

      final relErr =
          ((result.primaryVolumeM3 - expectedVol).abs() / expectedVol) * 100.0;
      expect(
        relErr,
        lessThan(1.0),
        reason:
            'Küçük nesne hacim hatası %${relErr.toStringAsFixed(3)} (<%1 olmalı).',
      );
      expect(result.lengthMeters, closeTo(0.20, 0.01));
      expect(result.widthMeters, closeTo(0.16, 0.01));
      expect(result.maxHeightMeters, closeTo(0.12, 0.005));
      expect(result.confidence.verdict, ScanVerdict.goodScan);
    });

    test('12. 5 Yaygın 3D Veri Formatı Dışa Aktarımı (OBJ, STL, PLY, GLB, XYZ)',
        () {
      const r = 1.5;
      const h = 1.2;
      final pts = _sampleSurface(
        minX: -2.6,
        maxX: 2.6,
        minY: -2.6,
        maxY: 2.6,
        step: 0.10,
        zFn: (x, y) {
          final d = math.sqrt(x * x + y * y);
          return d <= r ? h * (1.0 - d / r) : 0.0;
        },
      );

      final result = DsmVolumeEngine.compute(
        points: pts,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        manualToePolygon: _circlePolygon(r),
      );

      final record = ScanRecord(
        id: 'exp_test_1',
        title: 'Test Yığını',
        capturedAt: DateTime(2026, 12, 8),
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        status: ScanProcessingStatus.completed,
        material: MaterialCatalogService.builtInMaterials.first,
        result: result,
      );

      expect(Export3DFormat.values.length, equals(5));

      // 1. OBJ
      final obj = Model3DExporter.exportObj(result, title: record.title);
      expect(obj, contains('v '));
      expect(obj, contains('f '));

      // 2. Binary STL
      final stl = Model3DExporter.exportBinaryStl(result, title: record.title);
      expect(stl.length, greaterThan(84));
      final stlTriCount = ByteData.sublistView(stl).getUint32(80, Endian.little);
      expect(stlTriCount, greaterThan(0));
      expect(stl.length, equals(84 + stlTriCount * 50));

      // 3. PLY
      final ply = Model3DExporter.exportPly(result);
      expect(ply, startsWith('ply'));
      expect(ply, contains('format ascii 1.0'));
      expect(ply, contains('end_header'));

      // 4. Binary GLB (glTF 2.0)
      final glb = Model3DExporter.exportGlb(result);
      final glbHdr = ByteData.sublistView(glb);
      expect(glbHdr.getUint32(0, Endian.little), equals(0x46546C67)); // "glTF"
      expect(glbHdr.getUint32(4, Endian.little), equals(2)); // version 2
      expect(glbHdr.getUint32(8, Endian.little), equals(glb.length));

      // 5. XYZ Point Cloud
      final xyz = Model3DExporter.exportXyz(result, sourcePoints: pts);
      final xyzLines =
          xyz.split('\n').where((l) => l.isNotEmpty && !l.startsWith('#')).toList();
      expect(xyzLines.length, equals(pts.length));
      expect(xyzLines.first.split(' ').length, equals(6));

      // exportBytes dispatcher check
      for (final fmt in Export3DFormat.values) {
        final bytes = Model3DExporter.exportBytes(
          record: record,
          format: fmt,
          sourcePoints: pts,
        );
        expect(bytes, isNotEmpty, reason: '${fmt.name} boş dönmemeli');
      }
    });

    test('13. Türkçe Karakterli PDF Raporu Unicode Roboto TTF Gömülü Üretilir',
        () async {
      const halfX = 0.12;
      const halfY = 0.09;
      const height = 0.14;
      final pts = <MeasuredPoint3D>[];
      for (var y = -0.28; y <= 0.28 + 1e-9; y += 0.01) {
        for (var x = -0.30; x <= 0.30 + 1e-9; x += 0.01) {
          final inside = x.abs() <= halfX && y.abs() <= halfY;
          pts.add(
            MeasuredPoint3D(
              x: x,
              y: y,
              z: inside ? height : 0.0,
              observationCount: 8,
              triangulationAngleDeg: 28.0,
              depthStdDevMeters: 0.002,
              cameraDistanceMeters: 0.45,
            ),
          );
        }
      }

      final result = DsmVolumeEngine.compute(
        points: pts,
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.005,
        manualToePolygon: const [
          Vec2(-halfX, -halfY),
          Vec2(halfX, -halfY),
          Vec2(halfX, halfY),
          Vec2(-halfX, halfY),
        ],
      );

      final record = ScanRecord(
        id: 'pdf_tr_test',
        title: 'Şantiye Ölçümü — Iğdır Çakıl & Küçük Parça',
        capturedAt: DateTime(2026, 12, 8, 15, 45),
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.lidar,
        status: ScanProcessingStatus.completed,
        material: MaterialCatalogService.builtInMaterials.first,
        result: result,
      );

      final pdfBytes = await PdfReportGenerator.generateSingleScanReport(
        record: record,
      );
      expect(pdfBytes.length, greaterThan(15000),
          reason: 'Gömülü Unicode Roboto TTF fontuyla PDF üretilmelidir.');
      // PDF başlık doğrulaması (%PDF-)
      expect(String.fromCharCodes(pdfBytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('14. LiveMesh3D Kapalı Silindir Hacim & Yüzey Alanı (<%1 Hata) + JSON',
        () {
      const r = 0.08;
      const h = 0.24;
      const segs = 72;
      const exactVol = math.pi * r * r * h; // 0.004825486 m³ (4.825 L)
      const exactArea = 2 * math.pi * r * h + 2 * math.pi * r * r;

      final positions = <double>[];
      final colors = <int>[];
      final indices = <int>[];

      // Alt halka [0..segs-1], üst halka [segs..2*segs-1], alt merkez, üst merkez
      for (var j = 0; j < segs; j++) {
        final a = (2.0 * math.pi * j) / segs;
        positions.addAll([r * math.cos(a), r * math.sin(a), 0.0]);
        colors.add(0xFFB86B43);
      }
      for (var j = 0; j < segs; j++) {
        final a = (2.0 * math.pi * j) / segs;
        positions.addAll([r * math.cos(a), r * math.sin(a), h]);
        colors.add(0xFFC9784E);
      }
      const botCenter = 2 * segs;
      const topCenter = 2 * segs + 1;
      positions.addAll([0.0, 0.0, 0.0, 0.0, 0.0, h]);
      colors.addAll([0xFF888888, 0xFFC9784E]);

      for (var j = 0; j < segs; j++) {
        final jn = (j + 1) % segs;
        // Yan kabuk
        indices.addAll([j, jn, segs + jn, j, segs + jn, segs + j]);
        // Üst kapak
        indices.addAll([segs + j, segs + jn, topCenter]);
        // Alt kapak
        indices.addAll([botCenter, jn, j]);
      }

      final mesh = LiveMesh3D(
        positions: positions,
        colorsArgb: colors,
        indices: indices,
        coveragePercent: 100.0,
        capturedFrames: 24,
      );

      final volErr =
          ((mesh.computeVolumeM3() - exactVol).abs() / exactVol) * 100.0;
      final areaErr =
          ((mesh.computeSurfaceAreaM2() - exactArea).abs() / exactArea) * 100.0;
      expect(volErr, lessThan(1.0),
          reason: 'LiveMesh3D hacim hatası %${volErr.toStringAsFixed(3)}');
      expect(areaErr, lessThan(1.0),
          reason: 'LiveMesh3D alan hatası %${areaErr.toStringAsFixed(3)}');

      final normals = mesh.computeVertexNormals();
      expect(normals.length, equals(positions.length));
      final n0Len = math.sqrt(
        normals[0] * normals[0] +
            normals[1] * normals[1] +
            normals[2] * normals[2],
      );
      expect(n0Len, closeTo(1.0, 1e-6));

      // JSON gidiş-dönüş doğrulaması
      final restored = LiveMesh3D.fromJson(mesh.toJson());
      expect(restored.vertexCount, equals(mesh.vertexCount));
      expect(restored.triangleCount, equals(mesh.triangleCount));
      expect(restored.computeVolumeM3(), closeTo(mesh.computeVolumeM3(), 1e-5));
    });

    test(
        '15. Canlı 3B Rekonstrüksiyon Motoru — Gerçek RGB Füzyonu, Tahmin Yapmama ve 5 Format 3D İhracat',
        () {
      // Açık gri arka plan üzerinde terakota büst silueti sentetik RGB kamera karesi
      LiveRgbFrame makeBustFrame(double azimuth) {
        const w = 44;
        const h = 52;
        final px = Uint32List(w * h);
        final luma = Uint8List(w * h);
        final widthMod = 1.0 + 0.12 * math.cos(azimuth * 2.0);

        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final nx = ((x / (w - 1)) - 0.5) * 2.0; // -1..1
            final ny = y / (h - 1); // 0=üst .. 1=alt

            // Kafa (ny 0.18..0.48), boyun (0.48..0.58), omuz (0.58..0.82)
            double halfW = 0.0;
            if (ny >= 0.18 && ny < 0.48) {
              final t = (ny - 0.33) / 0.15;
              halfW = 0.32 * math.sqrt(math.max(0.0, 1.0 - t * t)) * widthMod;
            } else if (ny >= 0.48 && ny < 0.58) {
              halfW = 0.18 * widthMod;
            } else if (ny >= 0.58 && ny <= 0.84) {
              halfW = 0.42 * widthMod;
            }

            final inside = halfW > 0.05 && nx.abs() <= halfW;
            final idx = y * w + x;
            if (inside) {
              // Terakota tonları (R yüksek, B düşük) + hafif gölgeleme
              final shade = 1.0 - 0.25 * (nx / math.max(0.1, halfW)).abs();
              final r = (196 * shade).round().clamp(40, 240);
              final g = (108 * shade).round().clamp(30, 210);
              final b = (72 * shade).round().clamp(20, 190);
              px[idx] = (0xFF << 24) | (r << 16) | (g << 8) | b;
              luma[idx] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
            } else {
              // Temiz açık gri arka plan
              px[idx] = 0xFFE6E8EC;
              luma[idx] = 232;
            }
          }
        }
        return LiveRgbFrame(width: w, height: h, argbPixels: px, luma: luma);
      }

      final engine = Live3DReconstructionEngine();

      // 1) Tek kare -> "Tahmin Yapmama" gereği insufficientData dönmeli
      final snap1 = engine.processFrame(
        makeBustFrame(0.0),
        explicitAzimuthRadians: 0.0,
      );
      expect(snap1.silhouette.hasObject, isTrue);
      expect(snap1.metrics.verdict, equals(ScanVerdict.insufficientData));

      // 2) 360° boyunca 18 açıdan canlı tarama -> goodScan + gerçek RGB aktarımı
      for (var i = 1; i < 18; i++) {
        final az = (2.0 * math.pi * i) / 18;
        engine.processFrame(makeBustFrame(az), explicitAzimuthRadians: az);
      }

      final finalized = engine.finalizeResult(
        sensorType: DepthSensorType.arCoreDepth,
      );
      expect(finalized.mesh.isEmpty, isFalse);
      expect(finalized.mesh.coveragePercent, greaterThanOrEqualTo(95.0));
      expect(finalized.result.confidence.verdict, equals(ScanVerdict.goodScan));
      expect(finalized.result.primaryVolumeM3, greaterThan(0.0005));

      // Terakota kırmızı tonlarının gerçekten 3B köşe renklerine aktarıldığını doğrula
      double avgR = 0, avgB = 0;
      for (final c in finalized.mesh.colorsArgb) {
        avgR += (c >> 16) & 0xFF;
        avgB += c & 0xFF;
      }
      avgR /= finalized.mesh.vertexCount;
      avgB /= finalized.mesh.vertexCount;
      expect(avgR, greaterThan(avgB + 40.0),
          reason: 'Kameradaki terakota RGB renkleri 3B modele aktarılmalıdır.');

      // 3) LiveMesh3D üzerinden 5 3D format ihracatını doğrula
      final record = ScanRecord(
        id: 'live_test_1',
        title: 'Canlı Büst Modeli',
        capturedAt: DateTime(2026, 12, 8),
        mode: ScanMode.liveScan,
        sensorType: DepthSensorType.arCoreDepth,
        status: ScanProcessingStatus.completed,
        material: MaterialCatalogService.builtInMaterials.first,
        result: finalized.result,
        liveMesh: finalized.mesh,
      );

      for (final fmt in Export3DFormat.values) {
        final bytes = Model3DExporter.exportBytes(record: record, format: fmt);
        expect(bytes, isNotEmpty,
            reason: 'Canlı 3B model ${fmt.name} ihracatı boş olmamalı.');
      }
    });

    test(
        '16. Sabit Kamera Koruması, İki Tonlu Oda Arka Plan Ayrımı ve Gerçek Gözlem İşleme Doğrulaması',
        () async {
      // Gerçek oda sahnesi: üst yarı beyaz duvar + alt yarı koyu kahve masa + ortada kırmızı/turuncu nesne
      LiveRgbFrame makeRoomFrame() {
        const w = 44;
        const h = 52;
        final px = Uint32List(w * h);
        final luma = Uint8List(w * h);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final idx = y * w + x;
            final nx = ((x / (w - 1)) - 0.5) * 2.0;
            final ny = y / (h - 1);
            final insideObj = ny >= 0.25 && ny <= 0.78 && nx.abs() <= 0.26;
            int r, g, b;
            if (insideObj) {
              r = 200;
              g = 95;
              b = 55;
            } else if (ny < 0.62) {
              // Beyaz duvar
              r = 236;
              g = 238;
              b = 240;
            } else {
              // Koyu kahverengi masa
              r = 68;
              g = 50;
              b = 38;
            }
            px[idx] = (0xFF << 24) | (r << 16) | (g << 8) | b;
            luma[idx] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
          }
        }
        return LiveRgbFrame(width: w, height: h, argbPixels: px, luma: luma);
      }

      // 1. İki tonlu oda arka planında yalnızca ortadaki nesne ayrıştırılmalı (tüm kare değil!)
      final roomFrame = makeRoomFrame();
      final sil = Live3DReconstructionEngine.extractSilhouette(roomFrame);
      expect(sil.hasObject, isTrue);
      expect(sil.foregroundRatio, lessThan(0.35),
          reason:
              'Duvar+masa iki tonlu arka plan ön plan sayılmamalı (oran=${sil.foregroundRatio.toStringAsFixed(2)})');

      // 2. Sabit kamerada sahte 360° dönme OLMAMALI
      final liveEngine = Live3DReconstructionEngine();
      LiveReconstructionSnapshot? lastSnap;
      for (var i = 0; i < 8; i++) {
        lastSnap = liveEngine.processFrame(roomFrame);
      }
      expect(lastSnap!.metrics.cameraStationary, isTrue);
      expect(lastSnap.metrics.capturedFrames, equals(1));
      expect(lastSnap.metrics.verdict, equals(ScanVerdict.insufficientData));

      // 3. ScanReconstructionPipeline gerçek gözlemleri işlemeli ve JSON gidiş-dönüşü korumalı
      final fullObs = List<CapturedFrameObservation>.generate(
        24,
        (i) => CapturedFrameObservation.fromRgbFrame(
          frame: roomFrame,
          azimuthRadians: (2.0 * math.pi * i) / 24,
          hasGroundFeatures: true,
        ),
      );
      final bundle = CapturedScanBundle(
        id: 'real_obs_test',
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.arCoreDepth,
        capturedKeyframes: 24,
        coveragePercent: 100.0,
        motionEnergy: 0.72,
        sampledAverageColorArgb: 0xFFC85F37,
        lockedWalls: const [],
        observations: fullObs,
        capturedAt: DateTime(2026, 12, 8, 16, 30),
      );
      final restoredBundle = CapturedScanBundle.fromJson(bundle.toJson());
      expect(restoredBundle.observations.length, equals(24));

      final ctrl = StreamController<ProcessingProgressEvent>.broadcast();
      final processed = await ScanReconstructionPipeline.processBundle(
        bundle: restoredBundle,
        gridResolutionMeters: 0.01,
        progressController: ctrl,
      );
      await ctrl.close();

      expect(processed, isNotNull);
      expect(processed!.result.confidence.verdict, equals(ScanVerdict.goodScan));
      expect(processed.result.primaryVolumeM3, greaterThan(0.0002));

      // Düşük kapsamlı (yalnızca 2 açı) pakette "Tahmin Yapmama" dürüstçe insufficientData dönmeli
      final partialBundle = CapturedScanBundle(
        id: 'partial_obs_test',
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.arCoreDepth,
        capturedKeyframes: 2,
        coveragePercent: 12.0,
        motionEnergy: 0.08,
        sampledAverageColorArgb: 0xFFC85F37,
        lockedWalls: const [],
        observations: fullObs.sublist(0, 2),
        capturedAt: DateTime(2026, 12, 8, 16, 31),
      );
      final ctrl2 = StreamController<ProcessingProgressEvent>.broadcast();
      final partialProcessed = await ScanReconstructionPipeline.processBundle(
        bundle: partialBundle,
        gridResolutionMeters: 0.01,
        progressController: ctrl2,
      );
      await ctrl2.close();
      expect(partialProcessed, isNotNull);
      expect(
        partialProcessed!.result.confidence.verdict,
        equals(ScanVerdict.insufficientData),
      );
    });

    test(
        '17. Yeni Algısal CIE-Lab Nesne Algılama — Boş Masa Reddi, Gölge Eleme, Dağınık Oda ve Delik Doldurma',
        () {
      LiveRgbFrame buildFrame(
        int w,
        int h,
        (int, int, int) Function(double nx, double ny) pixelFn,
      ) {
        final px = Uint32List(w * h);
        final luma = Uint8List(w * h);
        for (var y = 0; y < h; y++) {
          final ny = y / (h - 1);
          for (var x = 0; x < w; x++) {
            final nx = x / (w - 1);
            final (r, g, b) = pixelFn(nx, ny);
            final idx = y * w + x;
            px[idx] = (0xFF << 24) |
                (r.clamp(0, 255) << 16) |
                (g.clamp(0, 255) << 8) |
                b.clamp(0, 255);
            luma[idx] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
          }
        }
        return LiveRgbFrame(width: w, height: h, argbPixels: px, luma: luma);
      }

      // 1. Boş duvar + boş masa (nesne YOK) -> asla sahte oval uydurmamalı!
      final emptyDesk = buildFrame(64, 80, (nx, ny) {
        if (ny < 0.55) return (232, 234, 236); // Düz beyaz duvar
        return (165, 132, 98); // Düz ahşap masa
      });
      final emptySeg = ObjectSegmentationEngine.segmentFrame(emptyDesk);
      expect(emptySeg.silhouette.hasObject, isFalse,
          reason: 'Boş masada asla sahte nesne üretilmemelidir.');
      expect(emptySeg.boundingBox, isNull);

      // 2. Masa gölgesi bastırma: Kırmızı kutu (nx: 0.38..0.60, ny: 0.30..0.72) +
      //    sağına düşen koyu masa gölgesi (nx: 0.60..0.76, ny: 0.60..0.72 — kroma aynı, L düşük!)
      final shadowedScene = buildFrame(64, 80, (nx, ny) {
        final inBox = nx >= 0.38 && nx <= 0.60 && ny >= 0.30 && ny <= 0.72;
        if (inBox) {
          // Kutu üzerinde küçük parlak beyaz etiket/parlama deliği (doldurulmalı!)
          if (nx >= 0.46 && nx <= 0.52 && ny >= 0.45 && ny <= 0.53) {
            return (235, 235, 235);
          }
          return (205, 58, 48);
        }
        if (ny < 0.56) return (236, 238, 240); // Duvar
        final inShadow = nx > 0.60 && nx <= 0.76 && ny >= 0.58 && ny <= 0.74;
        if (inShadow) {
          // Aynı ahşap kromasının %58 parlaklıkta gölgesi
          return (102, 82, 62);
        }
        return (176, 142, 108); // Aydınlık ahşap masa
      });

      final shadowSeg = ObjectSegmentationEngine.segmentFrame(shadowedScene);
      expect(shadowSeg.silhouette.hasObject, isTrue);
      expect(shadowSeg.boundingBox, isNotNull);
      // Gölge sağ sınırı 0.76'ya çekmemeli; kutunun gerçek sağ kenarı 0.60 civarında kalmalı
      expect(shadowSeg.boundingBox!.right, lessThan(0.66),
          reason:
              'Masa gölgesi nesneye eklenmemeli (right=${shadowSeg.boundingBox!.right.toStringAsFixed(2)})');
      expect(shadowSeg.boundingBox!.left, greaterThan(0.32));
      // İçteki parlama deliği doldurulmuş olmalı
      final centerIdx = (0.49 * 79).round() * 64 + (0.49 * 63).round();
      expect(shadowSeg.mask[centerIdx], equals(1),
          reason: 'Nesne içindeki parlama/etiket deliği doldurulmalıdır.');

      // 3. Dağınık oda: Üstte koyu raf (ny: 0.04..0.14) + altta klavye (ny: 0.86..0.95) +
      //    ortada mavi silindir (nx: 0.40..0.60, ny: 0.34..0.68) -> yalnızca ortadaki nesne seçilmeli!
      final clutteredRoom = buildFrame(64, 80, (nx, ny) {
        if (ny >= 0.04 && ny <= 0.14 && nx >= 0.18 && nx <= 0.82) {
          return (45, 42, 40); // Üstteki raf
        }
        if (ny >= 0.86 && ny <= 0.95 && nx >= 0.20 && nx <= 0.80) {
          return (38, 40, 44); // Alttaki klavye
        }
        if (nx >= 0.40 && nx <= 0.60 && ny >= 0.34 && ny <= 0.68) {
          return (35, 118, 210); // Hedef mavi nesne
        }
        return ny < 0.60 ? (230, 232, 235) : (180, 165, 145);
      });
      final clutterSeg = ObjectSegmentationEngine.segmentFrame(clutteredRoom);
      expect(clutterSeg.silhouette.hasObject, isTrue);
      expect(clutterSeg.boundingBox!.top, greaterThan(0.24),
          reason: 'Üstteki raf hedef nesneye karışmamalı.');
      expect(clutterSeg.boundingBox!.bottom, lessThan(0.78),
          reason: 'Alttaki klavye hedef nesneye karışmamalı.');

      // 4. Dokunarak nesne seçme (iki ayrı nesne: solda yeşil, sağda kırmızı)
      final twoObjects = buildFrame(64, 80, (nx, ny) {
        if (nx >= 0.16 && nx <= 0.36 && ny >= 0.32 && ny <= 0.68) {
          return (45, 175, 78); // Sol nesne
        }
        if (nx >= 0.64 && nx <= 0.84 && ny >= 0.32 && ny <= 0.68) {
          return (215, 62, 52); // Sağ nesne
        }
        return (235, 235, 235);
      });
      final rightSelected = ObjectSegmentationEngine.segmentFrame(
        twoObjects,
        focusPoint: const Vec2(0.74, 0.50),
      );
      expect(rightSelected.silhouette.hasObject, isTrue);
      expect(rightSelected.centroid.x, greaterThan(0.60),
          reason: 'Dokunulan sağdaki nesne seçilmelidir.');
    });

    test(
        '18. İki Aşamalı Önce-Algıla-Kilitle Akışı, Pozlama Titreşimi Bağışıklığı ve BoxFit.cover Hizalama',
        () {
      LiveRgbFrame makeObjectFrame({int brightnessDelta = 0, bool empty = false}) {
        const w = 64;
        const h = 80;
        final px = Uint32List(w * h);
        final luma = Uint8List(w * h);
        for (var y = 0; y < h; y++) {
          final ny = y / (h - 1);
          for (var x = 0; x < w; x++) {
            final nx = x / (w - 1);
            int r, g, b;
            if (!empty &&
                nx >= 0.34 &&
                nx <= 0.66 &&
                ny >= 0.24 &&
                ny <= 0.74) {
              r = (195 + brightnessDelta).clamp(0, 255);
              g = (88 + brightnessDelta).clamp(0, 255);
              b = (52 + brightnessDelta).clamp(0, 255);
            } else {
              r = (225 + brightnessDelta).clamp(0, 255);
              g = (227 + brightnessDelta).clamp(0, 255);
              b = (230 + brightnessDelta).clamp(0, 255);
            }
            final idx = y * w + x;
            px[idx] = (0xFF << 24) | (r << 16) | (g << 8) | b;
            luma[idx] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
          }
        }
        return LiveRgbFrame(width: w, height: h, argbPixels: px, luma: luma);
      }

      // 1. İki aşamalı kilit koruması: 4 kararlı kare dolmadan 3B füzyon başlamamalı!
      final engine = Live3DReconstructionEngine(requiredLockFrames: 4);
      final objFrame = makeObjectFrame();

      for (var i = 0; i < 3; i++) {
        final s = engine.processFrame(objFrame, requireObjectLock: true);
        expect(s.metrics.detectionState, equals(ObjectDetectionState.stabilizing));
        expect(s.metrics.capturedFrames, equals(0),
            reason: 'Nesne kilitlenmeden 3B işleme başlamamalı.');
      }

      // 4. kararlı karede kilitlenir ve ilk 3B kareyi kaynaştırır!
      final lockedSnap = engine.processFrame(objFrame, requireObjectLock: true);
      expect(lockedSnap.metrics.detectionState, equals(ObjectDetectionState.locked));
      expect(lockedSnap.metrics.capturedFrames, equals(1));

      // 2. Sabit kamerada otomatik pozlama (+22 parlaklık zıplaması) sahte hareket üretmemeli!
      final brightShiftFrame = makeObjectFrame(brightnessDelta: 22);
      final aeSnap = engine.processFrame(brightShiftFrame, requireObjectLock: true);
      expect(aeSnap.metrics.cameraStationary, isTrue,
          reason: 'Otomatik pozlama parlaklık değişimi kamera hareketi sanılmamalı.');
      expect(aeSnap.metrics.capturedFrames, equals(1));

      // 3. Nesne kadrajdan çıkınca (boş kareler) trackingLost olmalı ve 3B ağ kirlenmemeli!
      final emptyFrame = makeObjectFrame(empty: true);
      engine.processFrame(emptyFrame, requireObjectLock: true);
      final lostSnap = engine.processFrame(emptyFrame, requireObjectLock: true);
      expect(lostSnap.metrics.trackingLost, isTrue);
      expect(lostSnap.metrics.capturedFrames, equals(1));

      // 4. BoxFit.cover görünür kırpma doğruluğu (3:4 kamera -> 9:20 portre ekran)
      final portraitCrop = LiveRgbFrame.computeCoverCrop(
        camWidth: 480,
        camHeight: 640,
        viewWidth: 360,
        viewHeight: 800,
      );
      expect(portraitCrop.minY, closeTo(0.0, 1e-6));
      expect(portraitCrop.maxY, closeTo(1.0, 1e-6));
      expect(portraitCrop.minX, closeTo(0.20, 1e-3));
      expect(portraitCrop.maxX, closeTo(0.80, 1e-3));
    });

    test('19. Sınır Durumu ve Tahmin Yapmama Regresyon Doğrulamaları', () async {
      // 1. WallPlaneConstraint.signedDistance birim olmayan normalde d'yi doğru ölçekler
      const wall = WallPlaneConstraint(
        id: 'w_non_unit',
        label: 'Test Duvar',
        normal: Vec3(2, 0, 0),
        d: -4.0, // x = 2 düzlemi
      );
      expect(wall.signedDistance(const Vec3(3, 0, 0)), closeTo(1.0, 1e-9));
      expect(wall.signedDistance2D(3, 0), closeTo(1.0, 1e-9));
      const zeroWall = WallPlaneConstraint(
        id: 'w_zero',
        label: 'Sıfır',
        normal: Vec3(0, 0, 0),
        d: 5.0,
      );
      expect(zeroWall.signedDistance(const Vec3(1, 2, 3)), equals(0.0));

      // 2. OBB çakışık noktalar (sıfır alanlı küme) merkez koordinatını korur
      final degenObb = GeometryUtils.computeOrientedBoundingBox(
        const [Vec2(5, 5), Vec2(5, 5), Vec2(5, 5)],
      );
      expect(degenObb.center.x, closeTo(5.0, 1e-9));
      expect(degenObb.center.y, closeTo(5.0, 1e-9));

      // 3. MaterialCatalog NaN yoğunluğu reddeder
      final catalog = MaterialCatalogService();
      expect(
        () => catalog.addCustomMaterial(
          nameTr: 'Hatalı',
          densityTonPerM3: double.nan,
        ),
        throwsArgumentError,
      );

      // 4. LiveMesh3D eksik JSON ve 3'ün katı olmayan positions dizisinde çökmez
      final parsedMesh = LiveMesh3D.fromJson(const {
        'capturedFrames': 4.0,
        'positions': [0.0, 0.0, 0.0, 0.1, 0.2],
        'colorsArgb': [0xFFFFFFFF],
        'indices': [],
      });
      expect(parsedMesh.capturedFrames, equals(4));
      final bounds = parsedMesh.computeBounds();
      expect(bounds.minX, closeTo(0.0, 1e-9));

      // 5. MarchingSquares 0 veya NaN aralıkta çökmeden boş liste döner
      const emptyVol = VolumeResult(
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        gridResolutionMeters: 0.1,
        rows: 2,
        cols: 2,
        originX: 0,
        originY: 0,
        fillVolumeM3: 0,
        cutVolumeM3: 0,
        netVolumeM3: 0,
        footprintAreaM2: 0,
        lengthMeters: 0,
        widthMeters: 0,
        maxHeightMeters: 1.0,
        averageHeightMeters: 0,
        oneCmGroundErrorM3: 0,
        groundPlane: GroundPlane(
          a: 0,
          b: 0,
          c: 0,
          rmseMeters: 0,
          inlierCount: 0,
          totalSampleCount: 0,
        ),
        walls: [],
        toePolygon: [],
        orientedBoundingBox: OrientedBoundingBox2D(
          center: Vec2(0, 0),
          lengthMeters: 0,
          widthMeters: 0,
          angleRadians: 0,
          corners: [],
        ),
        confidence: ConfidenceStats(
          measuredPercent: 0,
          lessCertainPercent: 0,
          poorlySeenPercent: 0,
          unmeasuredPercent: 100,
          groundRingCoveragePercent: 0,
          groundFitRmseCm: 0,
          volumeUncertaintyM3: 0,
          verdict: ScanVerdict.insufficientData,
        ),
        totalPointCount: 0,
        cells: [],
      );
      expect(
        MarchingSquaresContourGenerator.generate(emptyVol, intervalMeters: 0.0),
        isEmpty,
      );
      expect(
        MarchingSquaresContourGenerator.generate(
          emptyVol,
          intervalMeters: double.nan,
        ),
        isEmpty,
      );

      // 6. DsmVolumeEngine explicitGroundPlane ile boş zemin halkasını %100 saymaz
      final noRingPts = <MeasuredPoint3D>[];
      for (var y = -0.3; y <= 0.3 + 1e-9; y += 0.1) {
        for (var x = -0.3; x <= 0.3 + 1e-9; x += 0.1) {
          noRingPts.add(
            MeasuredPoint3D(
              x: x,
              y: y,
              z: 0.5,
              observationCount: 6,
              triangulationAngleDeg: 25,
              depthStdDevMeters: 0.01,
              cameraDistanceMeters: 1.5,
            ),
          );
        }
      }
      final noRingRes = DsmVolumeEngine.compute(
        points: noRingPts,
        mode: ScanMode.openPile,
        sensorType: DepthSensorType.lidar,
        explicitGroundPlane: const GroundPlane(
          a: 0,
          b: 0,
          c: 0,
          rmseMeters: 0,
          inlierCount: 0,
          totalSampleCount: 0,
        ),
        manualToePolygon: const [
          Vec2(-1.0, -1.0),
          Vec2(1.0, -1.0),
          Vec2(1.0, 1.0),
          Vec2(-1.0, 1.0),
        ],
      );
      expect(noRingRes.confidence.groundRingCoveragePercent, equals(0.0));
      expect(noRingRes.confidence.verdict, equals(ScanVerdict.insufficientData));
    });
  });
}
