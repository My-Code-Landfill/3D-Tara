import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tara3d/core/config/app_settings.dart';
import 'package:tara3d/core/config/app_version.dart';
import 'package:tara3d/core/math/material_catalog.dart';
import 'package:tara3d/core/models/confidence_stats.dart';
import 'package:tara3d/core/models/geometry_types.dart';
import 'package:tara3d/core/models/grid_cell.dart';
import 'package:tara3d/core/models/live_mesh_3d.dart';
import 'package:tara3d/core/models/scan_mode.dart';
import 'package:tara3d/core/models/scan_record.dart';
import 'package:tara3d/core/models/volume_result.dart';
import 'package:tara3d/core/storage/app_store.dart';
import 'package:tara3d/core/theme/eg_tema.dart';
import 'package:tara3d/features/inspector/scan_result_screen.dart';
import 'package:tara3d/features/inspector/widgets/dsm_viewer_painter.dart';
import 'package:tara3d/features/live_scan/live_model_viewer_screen.dart';
import 'package:tara3d/features/live_scan/widgets/live_3d_mesh_painter.dart';
import 'package:tara3d/features/scan/scan_capture_service.dart';
import 'package:tara3d/main.dart';

void main() {
  testWidgets(
      '3DTARA temiz açılır, Nesne Tarama, 4 EG renk paleti ve Proje CRUD çalışır',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(persistToDisk: false);
    await tester.pumpWidget(
      Tara3DApp(store: store, loadFromDiskOnStart: false),
    );
    await tester.pumpAndSettle();

    // Hazır demo tarama olmamalı
    expect(store.getAllScans(), isEmpty);
    expect(find.text('3DTARA'), findsOneWidget);
    expect(find.text('Çevrimdışı · ${AppVersion.displayTag}'), findsOneWidget);
    expect(find.text('Henüz kayıtlı tarama yok'), findsOneWidget);

    // Yeni tarama alt sayfasında Nesne Tarama ve hemen altında Canlı Tarama görünmeli
    await tester.tap(find.text('Yeni tarama').first);
    await tester.pumpAndSettle();
    expect(find.text('Nesne Tarama'), findsOneWidget);
    expect(find.text('Canlı Tarama'), findsOneWidget);
    final nesneRect = tester.getRect(find.text('Nesne Tarama'));
    final canliRect = tester.getRect(find.text('Canlı Tarama'));
    expect(canliRect.top, greaterThan(nesneRect.top),
        reason: 'Canlı Tarama, Nesne Tarama seçeneğinin hemen altında yer almalıdır.');

    // Alt sayfayı kapat
    Navigator.of(tester.element(find.text('Nesne Tarama'))).pop();
    await tester.pumpAndSettle();

    // Projeler sekmesine geç ve proje ekle / sil
    await tester.tap(find.text('Projeler'));
    await tester.pumpAndSettle();
    expect(find.text('Henüz proje oluşturulmadı'), findsOneWidget);

    store.saveProject(
      ProjectJob(
        id: 'p1',
        name: 'Test Şantiyesi',
        clientName: 'EG Mühendislik',
        siteLocation: 'Saha 1',
        createdAt: DateTime(2026, 12, 8),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test Şantiyesi'), findsOneWidget);

    store.deleteProject('p1');
    await tester.pumpAndSettle();
    expect(find.text('Test Şantiyesi'), findsNothing);

    // Ayarlar sekmesine geç ve EG renk paletlerini + dil/tema değiştir
    await tester.tap(find.text('Ayarlar'));
    await tester.pumpAndSettle();
    expect(find.text('Görünüm ve dil'), findsOneWidget);
    expect(find.text('Renk paleti'), findsOneWidget);
    expect(find.text('Obsidyen & Kehribar'), findsOneWidget);
    expect(find.text('Orman Topo & Kum'), findsOneWidget);

    await tester.tap(find.text('Orman Topo & Kum'));
    await tester.pumpAndSettle();
    expect(store.settings.paletteId, equals(EgPaletteId.ormanTopo));

    await store.updateSettings(
      store.settings.copyWith(
        themeMode: ThemeMode.light,
        language: AppLanguage.en,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Appearance & language'), findsOneWidget);
  });

  testWidgets(
      'Bekleyen tarama kuyruğundan Şimdi işle açılır, çıkılabilir ve tamamlanınca sonuç ekranına geçer',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(persistToDisk: false);

    // Gerçek gözlem içeren geçici ham tarama paketi oluştur (tahmin yapmama koruması)
    final tmpDir = Directory.systemTemp.createTempSync('tara3d_queue_test_');
    addTearDown(() {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    });
    final bundleFile = File('${tmpDir.path}${Platform.pathSeparator}queued_1.json');
    final observations = List.generate(
      12,
      (i) => CapturedFrameObservation(
        azimuthRadians: (2.0 * math.pi * i) / 12,
        widthFraction: 0.44,
        heightFraction: 0.42,
        profileRadiiNorm: const [1.0, 0.96, 0.90, 0.82, 0.72, 0.58, 0.40, 0.20],
        profileColorsArgb: List<int>.filled(8, 0xFF9C7B5C),
        groundColorArgb: 0xFF706C66,
        hasGroundFeatures: true,
      ),
    );
    final bundle = CapturedScanBundle(
      id: 'queued_1',
      mode: ScanMode.smallObject,
      sensorType: DepthSensorType.arCoreDepth,
      capturedKeyframes: 18,
      coveragePercent: 92.0,
      motionEnergy: 0.42,
      sampledAverageColorArgb: 0xFF9C7B5C,
      lockedWalls: const [],
      capturedAt: DateTime(2026, 12, 8, 12, 0),
      observations: observations,
    );
    bundleFile.writeAsStringSync(jsonEncode(bundle.toJson()), flush: true);

    store.saveScan(
      ScanRecord(
        id: 'queued_1',
        title: 'Kuyruk Nesne #1',
        capturedAt: DateTime(2026, 12, 8, 12, 0),
        mode: ScanMode.smallObject,
        sensorType: DepthSensorType.arCoreDepth,
        status: ScanProcessingStatus.queuedForLater,
        material: MaterialCatalogService.builtInMaterials.first,
        rawCaptureBundlePath: bundleFile.path,
      ),
    );

    await tester.pumpWidget(
      Tara3DApp(store: store, loadFromDiskOnStart: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('İşlenmeyi bekleyen taramalar'), findsOneWidget);
    expect(find.text('Şimdi işle'), findsOneWidget);

    // 1. Şimdi işle -> modal açılır, "Kuyrukta bırak ve çık" ile güvenle çıkılabilir
    await tester.tap(find.text('Şimdi işle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Kuyrukta bırak ve çık'), findsOneWidget);
    expect(find.text('Sonra işle (ham paketi kaydet)'), findsNothing);

    await tester.tap(find.text('Kuyrukta bırak ve çık'));
    await tester.pumpAndSettle();
    expect(find.text('Kuyrukta bırak ve çık'), findsNothing);
    expect(store.getPendingQueueScans().length, equals(1));

    // 2. Tekrar Şimdi işle -> işlemin tamamlanmasını bekle -> modal kapanır ve sonuç ekranı açılır
    await tester.tap(find.text('Şimdi işle'));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    expect(find.text('Kuyrukta bırak ve çık'), findsNothing);
    await tester.scrollUntilVisible(find.text('3D dışa aktar'), 200);
    expect(find.text('3D dışa aktar'), findsOneWidget);
    expect(find.text('Veriyi paylaş'), findsOneWidget);
    expect(store.getPendingQueueScans(), isEmpty);
  });

  testWidgets(
      'LiveModelViewerScreen Yan Yana, Dokulu, Kil ve Kafes 3B stillerini sorunsuz çizer',
      (WidgetTester tester) async {
    const mesh = LiveMesh3D(
      positions: [
        -0.06, -0.06, 0.0,
        0.06, -0.06, 0.0,
        0.06, 0.06, 0.0,
        -0.06, 0.06, 0.0,
        0.0, 0.0, 0.18,
      ],
      colorsArgb: [
        0xFFBF6E48,
        0xFFC6764F,
        0xFFB56440,
        0xFFA85C3A,
        0xFFD2845C,
      ],
      indices: [
        0, 1, 4,
        1, 2, 4,
        2, 3, 4,
        3, 0, 4,
        0, 3, 2,
        0, 2, 1,
      ],
      coveragePercent: 92.0,
      capturedFrames: 18,
    );

    final record = ScanRecord(
      id: 'live_ui_1',
      title: 'Canlı Tarama #1',
      capturedAt: DateTime(2026, 12, 8, 16, 15),
      mode: ScanMode.liveScan,
      sensorType: DepthSensorType.arCoreDepth,
      status: ScanProcessingStatus.completed,
      material: MaterialCatalogService.builtInMaterials.first,
      liveMesh: mesh,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EgTema.build(
          Brightness.dark,
          palette: EgPaletteId.obsidyenKehribar,
        ),
        home: LiveModelViewerScreen(record: record),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Yan Yana'), findsOneWidget);
    expect(find.text('Kil Model'), findsOneWidget);
    expect(find.text('Dokulu 3B'), findsOneWidget);

    await tester.tap(find.text('Kil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dokulu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kafes'));
    await tester.pumpAndSettle();
    expect(find.text('Canlı Tarama #1'), findsOneWidget);
  });

  testWidgets(
      'ScanResultScreen hem Canlı 3B hem DSM önizleme alanını sıfır olmayan boyutta ve etiketli çizer',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(persistToDisk: false);

    const mesh = LiveMesh3D(
      positions: [
        -0.06, -0.06, 0.0,
        0.06, -0.06, 0.0,
        0.06, 0.06, 0.0,
        -0.06, 0.06, 0.0,
        0.0, 0.0, 0.14,
      ],
      colorsArgb: [
        0xFFBF6E48,
        0xFFC6764F,
        0xFFB56440,
        0xFFA85C3A,
        0xFFD2845C,
      ],
      indices: [
        0, 1, 4,
        1, 2, 4,
        2, 3, 4,
        3, 0, 4,
        0, 3, 2,
        0, 2, 1,
      ],
      coveragePercent: 88.0,
      capturedFrames: 14,
    );

    const sampleResult = VolumeResult(
      mode: ScanMode.liveScan,
      sensorType: DepthSensorType.photogrammetryOnly,
      gridResolutionMeters: 0.01,
      rows: 2,
      cols: 2,
      originX: -0.06,
      originY: -0.06,
      fillVolumeM3: 0.00115,
      cutVolumeM3: 0.0,
      netVolumeM3: 0.00115,
      footprintAreaM2: 0.014,
      lengthMeters: 0.13,
      widthMeters: 0.127,
      maxHeightMeters: 0.138,
      averageHeightMeters: 0.082,
      oneCmGroundErrorM3: 0.00014,
      groundPlane: GroundPlane(
        a: 0,
        b: 0,
        c: 0,
        rmseMeters: 0.004,
        inlierCount: 24,
        totalSampleCount: 24,
      ),
      walls: [],
      toePolygon: [
        Vec2(-0.06, -0.06),
        Vec2(0.06, -0.06),
        Vec2(0.06, 0.06),
        Vec2(-0.06, 0.06),
      ],
      orientedBoundingBox: OrientedBoundingBox2D(
        center: Vec2(0, 0),
        lengthMeters: 0.13,
        widthMeters: 0.127,
        angleRadians: 0,
        corners: [
          Vec2(-0.065, -0.063),
          Vec2(0.065, -0.063),
          Vec2(0.065, 0.063),
          Vec2(-0.065, 0.063),
        ],
      ),
      confidence: ConfidenceStats(
        measuredPercent: 88.0,
        lessCertainPercent: 6.0,
        poorlySeenPercent: 0.0,
        unmeasuredPercent: 6.0,
        groundRingCoveragePercent: 88.0,
        groundFitRmseCm: 0.4,
        volumeUncertaintyM3: 0.00008,
        verdict: ScanVerdict.goodScan,
        warningsTr: [],
      ),
      totalPointCount: 20,
      cells: [
        GridCell(
          row: 0,
          col: 0,
          centerX: -0.03,
          centerY: -0.03,
          surfaceZ: 0.08,
          baseZ: 0.0,
          deltaH: 0.08,
          heightUncertaintyMeters: 0.004,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 0,
          col: 1,
          centerX: 0.03,
          centerY: -0.03,
          surfaceZ: 0.09,
          baseZ: 0.0,
          deltaH: 0.09,
          heightUncertaintyMeters: 0.004,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 1,
          col: 0,
          centerX: -0.03,
          centerY: 0.03,
          surfaceZ: 0.09,
          baseZ: 0.0,
          deltaH: 0.09,
          heightUncertaintyMeters: 0.004,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 1,
          col: 1,
          centerX: 0.03,
          centerY: 0.03,
          surfaceZ: 0.138,
          baseZ: 0.0,
          deltaH: 0.138,
          heightUncertaintyMeters: 0.004,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
      ],
    );

    final liveRecord = ScanRecord(
      id: 'live_res_1',
      title: 'Canlı Tarama #1',
      capturedAt: DateTime(2026, 12, 17, 11, 8),
      mode: ScanMode.liveScan,
      sensorType: DepthSensorType.photogrammetryOnly,
      status: ScanProcessingStatus.completed,
      material: MaterialCatalogService.builtInMaterials.first,
      result: sampleResult,
      liveMesh: mesh,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EgTema.build(
          Brightness.dark,
          palette: EgPaletteId.obsidyenKehribar,
        ),
        home: ScanResultScreen(record: liveRecord, store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kil Model'), findsOneWidget);
    expect(find.text('Dokulu 3B'), findsOneWidget);
    expect(find.text('3B Stüdyoda İncele'), findsOneWidget);

    final livePainters = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is Live3DMeshPainter,
    );
    expect(livePainters, findsNWidgets(2));
    for (final element in livePainters.evaluate()) {
      final size = element.size!;
      expect(size.width, greaterThan(100));
      expect(size.height, greaterThan(150));
    }

    // Yatay sürükleme ile önizleme döndürme hatasız çalışmalı
    await tester.drag(livePainters.first, const Offset(60, 0));
    await tester.pumpAndSettle();

    // DSM-only tarama sonucu da sıfır olmayan boyutta 3D önizleme çizmeli
    final dsmRecord = ScanRecord(
      id: 'dsm_res_1',
      title: 'Açık Yığın #2',
      capturedAt: DateTime(2026, 12, 17, 11, 15),
      mode: ScanMode.openPile,
      sensorType: DepthSensorType.photogrammetryOnly,
      status: ScanProcessingStatus.completed,
      material: MaterialCatalogService.builtInMaterials.first,
      result: sampleResult,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EgTema.build(
          Brightness.dark,
          palette: EgPaletteId.obsidyenKehribar,
        ),
        home: ScanResultScreen(record: dsmRecord, store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3D DSM'), findsOneWidget);
    expect(find.text('3D İncele'), findsOneWidget);
    final dsmPainter = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is DsmViewerPainter,
    );
    expect(dsmPainter, findsOneWidget);
    final dsmSize = tester.getSize(dsmPainter);
    expect(dsmSize.width, greaterThan(200));
    expect(dsmSize.height, greaterThan(150));
  });

  testWidgets(
      '320px dar ekranda İngilizce ScanResultScreen taşma olmadan çalışır ve AppStore CRUD tutarlıdır',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(persistToDisk: false);
    await store.updateSettings(
      store.settings.copyWith(language: AppLanguage.en),
    );

    const mesh = LiveMesh3D(
      positions: [
        -0.05, -0.05, 0.0,
        0.05, -0.05, 0.0,
        0.05, 0.05, 0.0,
        -0.05, 0.05, 0.0,
        0.0, 0.0, 0.12,
      ],
      colorsArgb: [
        0xFFBF6E48,
        0xFFC6764F,
        0xFFB56440,
        0xFFA85C3A,
        0xFFD2845C,
      ],
      indices: [
        0, 1, 4,
        1, 2, 4,
        2, 3, 4,
        3, 0, 4,
        0, 3, 2,
        0, 2, 1,
      ],
      coveragePercent: 90.0,
      capturedFrames: 12,
    );

    const enResult = VolumeResult(
      mode: ScanMode.liveScan,
      sensorType: DepthSensorType.photogrammetryOnly,
      gridResolutionMeters: 0.01,
      rows: 2,
      cols: 2,
      originX: -0.05,
      originY: -0.05,
      fillVolumeM3: 0.00085,
      cutVolumeM3: 0.0,
      netVolumeM3: 0.00085,
      footprintAreaM2: 0.01,
      lengthMeters: 0.10,
      widthMeters: 0.10,
      maxHeightMeters: 0.12,
      averageHeightMeters: 0.085,
      oneCmGroundErrorM3: 0.0001,
      groundPlane: GroundPlane(
        a: 0,
        b: 0,
        c: 0,
        rmseMeters: 0.003,
        inlierCount: 20,
        totalSampleCount: 20,
      ),
      walls: [],
      toePolygon: [
        Vec2(-0.05, -0.05),
        Vec2(0.05, -0.05),
        Vec2(0.05, 0.05),
        Vec2(-0.05, 0.05),
      ],
      orientedBoundingBox: OrientedBoundingBox2D(
        center: Vec2(0, 0),
        lengthMeters: 0.10,
        widthMeters: 0.10,
        angleRadians: 0,
        corners: [
          Vec2(-0.05, -0.05),
          Vec2(0.05, -0.05),
          Vec2(0.05, 0.05),
          Vec2(-0.05, 0.05),
        ],
      ),
      confidence: ConfidenceStats(
        measuredPercent: 90.0,
        lessCertainPercent: 5.0,
        poorlySeenPercent: 0.0,
        unmeasuredPercent: 5.0,
        groundRingCoveragePercent: 90.0,
        groundFitRmseCm: 0.3,
        volumeUncertaintyM3: 0.00005,
        verdict: ScanVerdict.goodScan,
        warningsTr: [],
      ),
      totalPointCount: 15,
      cells: [
        GridCell(
          row: 0,
          col: 0,
          centerX: -0.02,
          centerY: -0.02,
          surfaceZ: 0.09,
          baseZ: 0.0,
          deltaH: 0.09,
          heightUncertaintyMeters: 0.003,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 0,
          col: 1,
          centerX: 0.02,
          centerY: -0.02,
          surfaceZ: 0.09,
          baseZ: 0.0,
          deltaH: 0.09,
          heightUncertaintyMeters: 0.003,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 1,
          col: 0,
          centerX: -0.02,
          centerY: 0.02,
          surfaceZ: 0.09,
          baseZ: 0.0,
          deltaH: 0.09,
          heightUncertaintyMeters: 0.003,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
        GridCell(
          row: 1,
          col: 1,
          centerX: 0.02,
          centerY: 0.02,
          surfaceZ: 0.12,
          baseZ: 0.0,
          deltaH: 0.12,
          heightUncertaintyMeters: 0.003,
          confidenceClass: CellConfidenceClass.measured,
          insideToePolygon: true,
          sampleCount: 4,
          isInterpolated: false,
        ),
      ],
    );

    final proj = ProjectJob(
      id: 'proj_en_1',
      name: 'Narrow Viewport Site',
      clientName: 'EG',
      siteLocation: 'Zone A',
      createdAt: DateTime(2026, 12, 17),
    );
    store.saveProject(proj);

    final rec = ScanRecord(
      id: 'en_live_1',
      title: 'Live Scan #1',
      projectId: proj.id,
      capturedAt: DateTime(2026, 12, 17, 14, 0),
      mode: ScanMode.liveScan,
      sensorType: DepthSensorType.photogrammetryOnly,
      status: ScanProcessingStatus.completed,
      material: MaterialCatalogService.builtInMaterials.first,
      result: enResult,
      liveMesh: mesh,
    );
    store.saveScanWithPointCloud(
      rec,
      pointCloud: const [
        MeasuredPoint3D(
          x: 0,
          y: 0,
          z: 0.12,
          observationCount: 4,
          triangulationAngleDeg: 25,
          depthStdDevMeters: 0.005,
          cameraDistanceMeters: 0.45,
        ),
      ],
    );

    expect(store.getScansByProject(proj.id).length, equals(1));
    expect(store.pointCloudFor(rec.id)?.length, equals(1));

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: EgTema.build(
          Brightness.dark,
          palette: EgPaletteId.obsidyenKehribar,
        ),
        home: ScanResultScreen(record: rec, store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Clay'), findsOneWidget);
    expect(find.text('Textured'), findsOneWidget);
    expect(find.text('Open 3D Studio'), findsOneWidget);

    final livePainters = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is Live3DMeshPainter,
    );
    expect(livePainters, findsNWidgets(2));
    for (final element in livePainters.evaluate()) {
      final size = element.size!;
      expect(size.width, greaterThan(80));
      expect(size.height, greaterThan(150));
    }

    store.deleteScan(rec.id);
    expect(store.getAllScans(), isEmpty);
    expect(store.pointCloudFor(rec.id), isNull);
    expect(store.getAllProjects().first.scanIds, isEmpty);

    await store.clearAllData();
    expect(store.getAllProjects(), isEmpty);
  });
}
