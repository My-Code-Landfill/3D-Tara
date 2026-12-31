import 'dart:math' as math;

import '../models/confidence_stats.dart';
import '../models/geometry_types.dart';
import '../models/grid_cell.dart';
import '../models/scan_mode.dart';
import '../models/volume_result.dart';
import 'best_fit_plane.dart';
import 'geometry_utils.dart';

/// 2.5D Dijital Yüzey Modeli (DSM) tabanlı Hacim, Boyut ve Güvenilirlik Motoru.
///
/// Varsayılan ızgara çözünürlüğü: 10 cm x 10 cm (ΔA = 0.01 m²), 5–10 cm aralığında ayarlanabilir.
/// Tüm 5 tarama modunu, duvar kırpma/kapatma kısıtlarını, hendek enterpolasyonunu,
/// hata yayılımıyla belirsizlik hesabını ve "Tahmin Yapmama" korumasını uygular.
class DsmVolumeEngine {
  /// Ana hesaplama giriş noktası.
  ///
  /// [points]: Cihaz içi fotogrametri + LiDAR/Depth füzyonundan gelen 3D nokta bulutu.
  /// [mode]: 5 tarama modundan biri.
  /// [sensorType]: LiDAR / ARCore Depth / Yalnızca Fotoğraf.
  /// [walls]: Kilitlenen dikey duvar düzlemleri (Duvar: 1, Köşe: 2, Bölme: 3).
  /// [gridResolutionMeters]: DSM ızgara adımı (0.05 m – 0.10 m arası önerilir).
  /// [manualToePolygon]: Kullanıcı etek çokgenini manuel düzenlediyse doğrudan kullanılır.
  /// [explicitGroundPlane]: Önceden hesaplanan düzlem (manuel etek düzenlemesinde hız için).
  static VolumeResult compute({
    required List<MeasuredPoint3D> points,
    required ScanMode mode,
    required DepthSensorType sensorType,
    List<WallPlaneConstraint> walls = const [],
    double gridResolutionMeters = 0.10,
    List<Vec2>? manualToePolygon,
    GroundPlane? explicitGroundPlane,
    double autoToeHeightThresholdMeters = 0.05,
  }) {
    if (gridResolutionMeters < 0.005 || gridResolutionMeters > 0.50) {
      throw ArgumentError(
        'DSM ızgara çözünürlüğü 0.005 m ile 0.50 m arasında olmalıdır.',
      );
    }

    final isSmallObj = mode.isObjectScale;
    final effectiveAutoToeThreshold = isSmallObj
        ? math.min(autoToeHeightThresholdMeters, 0.008)
        : autoToeHeightThresholdMeters;
    final ringMinMargin = isSmallObj ? 0.04 : 0.5;
    final ringMaxMargin = isSmallObj ? 0.35 : 1.5;
    final wideRingMinMargin = isSmallObj ? 0.015 : 0.2;
    final wideRingMaxMargin = isSmallObj ? 0.60 : 2.0;
    final roughInlierThreshold = isSmallObj ? 0.008 : 0.04;
    final finalInlierThreshold = isSmallObj
        ? (sensorType.hasHardwareDepth ? 0.005 : 0.008)
        : (sensorType.hasHardwareDepth ? 0.025 : 0.04);

    final warnings = <String>[];
    var insufficientData = false;

    // 1. Duvar / Köşe / Bölme modlarında gerekli duvar kilitlerini doğrula ("Tahmin Yapmama")
    final requiredWalls = mode.requiredWallCount;
    if (walls.length < requiredWalls) {
      insufficientData = true;
      warnings.add(
        '${mode.displayNameTr} modu için $requiredWalls dikey duvar kilidi gereklidir; '
        'yalnızca ${walls.length} duvar güvenle algılandı. Uygulama tahmini duvar üretmez.',
      );
    } else if (walls.any((w) => w.lockConfidence < 0.55)) {
      insufficientData = true;
      warnings.add(
        'Kilitlenen duvar düzlemlerinden biri yeterince kararlı değil. Duvarı yeniden kilitleyin.',
      );
    }

    if (points.length < 20) {
      throw ArgumentError(
        'Hacim hesabı için yetersiz nokta bulutu (${points.length} nokta).',
      );
    }

    final rawVec3 = points.map((p) => p.position).toList(growable: false);

    // 2. İlk zemin düzlemi ve etek çokgeni kestirimi
    GroundPlane groundPlane;
    List<Vec2> toePolygon;
    double groundRingCoveragePercent = 100.0;

    if (explicitGroundPlane != null) {
      groundPlane = explicitGroundPlane;
      toePolygon = manualToePolygon != null
          ? GeometryUtils.clipPolygonByWalls(manualToePolygon, walls)
          : GeometryUtils.extractAutoToePolygon(
              points: rawVec3,
              groundPlane: groundPlane,
              isExcavation: mode.isExcavation,
              walls: walls,
              heightThresholdMeters: effectiveAutoToeThreshold,
            );
      var ringPts = BestFitPlaneCalculator.extractGroundRingPoints(
        allPoints: rawVec3,
        toePolygon: toePolygon,
        minMarginMeters: ringMinMargin,
        maxMarginMeters: ringMaxMargin,
        walls: walls,
      );
      if (ringPts.isEmpty) {
        ringPts = BestFitPlaneCalculator.extractGroundRingPoints(
          allPoints: rawVec3,
          toePolygon: toePolygon,
          minMarginMeters: wideRingMinMargin,
          maxMarginMeters: wideRingMaxMargin,
          walls: walls,
        );
      }
      groundRingCoveragePercent = ringPts.isEmpty
          ? 0.0
          : BestFitPlaneCalculator.computeGroundRingCoveragePercent(
              ringPoints: ringPts,
              toePolygon: toePolygon,
              walls: walls,
            );
    } else {
      // Kaba başlangıç düzlemi: Yığın modunda alt %35, hendek modunda üst %35 kot noktaları
      final sortedByZ = List<Vec3>.from(rawVec3)
        ..sort((a, b) => a.z.compareTo(b.z));
      final sliceCount = math.max(12, (sortedByZ.length * 0.35).round());
      final initialCandidates = mode.isExcavation
          ? sortedByZ.sublist(sortedByZ.length - sliceCount)
          : sortedByZ.sublist(0, sliceCount);

      final roughPlane = BestFitPlaneCalculator.fitRansacOls(
        initialCandidates,
        inlierThresholdMeters: roughInlierThreshold,
      );

      toePolygon = manualToePolygon != null
          ? GeometryUtils.clipPolygonByWalls(manualToePolygon, walls)
          : GeometryUtils.extractAutoToePolygon(
              points: rawVec3,
              groundPlane: roughPlane,
              isExcavation: mode.isExcavation,
              walls: walls,
              heightThresholdMeters: effectiveAutoToeThreshold,
            );

      // Etek dışındaki zemin halkasından (ground ring) nihai RANSAC+OLS düzlemi çöz
      final ringPoints = BestFitPlaneCalculator.extractGroundRingPoints(
        allPoints: rawVec3,
        toePolygon: toePolygon,
        minMarginMeters: ringMinMargin,
        maxMarginMeters: ringMaxMargin,
        walls: walls,
      );

      if (ringPoints.length >= 12) {
        groundPlane = BestFitPlaneCalculator.fitRansacOls(
          ringPoints,
          inlierThresholdMeters: finalInlierThreshold,
        );
        groundRingCoveragePercent =
            BestFitPlaneCalculator.computeGroundRingCoveragePercent(
          ringPoints: ringPoints,
          toePolygon: toePolygon,
          walls: walls,
        );
      } else {
        // Dar zemin halkası yedeklemesi
        final widerRing = BestFitPlaneCalculator.extractGroundRingPoints(
          allPoints: rawVec3,
          toePolygon: toePolygon,
          minMarginMeters: wideRingMinMargin,
          maxMarginMeters: wideRingMaxMargin,
          walls: walls,
        );
        if (widerRing.length >= 6) {
          groundPlane = BestFitPlaneCalculator.fitRansacOls(
            widerRing,
            inlierThresholdMeters: roughInlierThreshold,
          );
          groundRingCoveragePercent =
              BestFitPlaneCalculator.computeGroundRingCoveragePercent(
            ringPoints: widerRing,
            toePolygon: toePolygon,
            walls: walls,
          );
        } else {
          groundPlane = roughPlane;
          groundRingCoveragePercent = 0.0;
          insufficientData = true;
          warnings.add(
            isSmallObj
                ? 'Nesne çevresinde yeterli masa/zemin yüzeyi ölçülemedi. Nesnenin etrafındaki düz zemini en az 10–15 cm daha tarayın.'
                : 'Yığın eteği çevresinde (0.5–1.5 m) yeterli zemin halkası ölçülemedi. '
                    'Etek çevresinde en az ~1 m boş zemin görünecek şekilde yeniden tarayın.',
          );
        }
      }

      // Nihai zemin düzlemiyle etek çokgenini rafine et (manuel verilmediyse)
      if (manualToePolygon == null && toePolygon.length >= 3) {
        final refinedToe = GeometryUtils.extractAutoToePolygon(
          points: rawVec3,
          groundPlane: groundPlane,
          isExcavation: mode.isExcavation,
          walls: walls,
          heightThresholdMeters: effectiveAutoToeThreshold,
        );
        if (refinedToe.length >= 3) {
          toePolygon = refinedToe;
        }
      }
    }

    if (toePolygon.length < 3) {
      // Yeterli yükseklik farkı yoksa çökmek yerine tüm noktaların dış kabuğuyla
      // güvenli yedek oluştur ve "Tahmin Yapmama" gereği Yetersiz Veri işaretle.
      final fallbackHull = GeometryUtils.convexHull(
        rawVec3.map((p) => p.xy).toList(growable: false),
      );
      if (fallbackHull.length >= 3) {
        toePolygon = walls.isEmpty
            ? fallbackHull
            : GeometryUtils.clipPolygonByWalls(fallbackHull, walls);
      }
      if (toePolygon.length < 3) {
        throw StateError(
          'Geçerli bir etek çokgeni (toe polygon) çıkarılamadı.',
        );
      }
      insufficientData = true;
      warnings.add(
        'Belirgin etek sınırı çıkarılamadı; lütfen hedefin etrafında daha geniş açılardan yeniden tarayın.',
      );
    }

    // 3. DSM ızgara sınırlarını belirle
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (final v in toePolygon) {
      if (v.x < minX) minX = v.x;
      if (v.x > maxX) maxX = v.x;
      if (v.y < minY) minY = v.y;
      if (v.y > maxY) maxY = v.y;
    }

    // Izgara kenarlarına 1 hücre güvenlik payı ekle
    final originX = minX - gridResolutionMeters;
    final originY = minY - gridResolutionMeters;
    final cols =
        ((maxX - minX) / gridResolutionMeters).ceil() + 2;
    final rows =
        ((maxY - minY) / gridResolutionMeters).ceil() + 2;
    final cellArea = gridResolutionMeters * gridResolutionMeters;

    // 4. 3D noktaları hücre kovalarına (buckets) yerleştir
    final totalCells = rows * cols;
    final buckets = List<List<MeasuredPoint3D>>.generate(
      totalCells,
      (_) => <MeasuredPoint3D>[],
    );

    for (final pt in points) {
      // Duvar arkasındaki noktalar yığın hacmine dahil edilmez
      var clippedByWall = false;
      for (final w in walls) {
        if (!w.isOnPileSide2D(pt.x, pt.y, toleranceMeters: 0.005)) {
          clippedByWall = true;
          break;
        }
      }
      if (clippedByWall) continue;

      final col = ((pt.x - originX) / gridResolutionMeters).floor();
      final row = ((pt.y - originY) / gridResolutionMeters).floor();
      if (row >= 0 && row < rows && col >= 0 && col < cols) {
        buckets[row * cols + col].add(pt);
      }
    }

    // 5. Her hücre için ilk geçiş: doğrudan ölçülen hücreleri doldur
    final measuredFlags = List<bool>.filled(totalCells, false);
    final insideFlags = List<bool>.filled(totalCells, false);
    final surfaceZArr = List<double>.filled(totalCells, 0.0);
    final baseZArr = List<double>.filled(totalCells, 0.0);
    final uncertaintyArr = List<double>.filled(totalCells, 0.0);
    final confidenceArr = List<CellConfidenceClass>.filled(
      totalCells,
      CellConfidenceClass.unmeasured,
    );
    final sampleCountArr = List<int>.filled(totalCells, 0);
    final colorArr = List<int?>.filled(totalCells, null);

    for (var r = 0; r < rows; r++) {
      final cy = originY + (r + 0.5) * gridResolutionMeters;
      for (var c = 0; c < cols; c++) {
        final cx = originX + (c + 0.5) * gridResolutionMeters;
        final idx = r * cols + c;

        final baseZ = groundPlane.evaluateZ(cx, cy);
        baseZArr[idx] = baseZ;

        // Duvar kısıtı + etek çokgeni üyeliği
        var validWallSide = true;
        for (final w in walls) {
          if (!w.isOnPileSide2D(cx, cy)) {
            validWallSide = false;
            break;
          }
        }
        final inside = validWallSide &&
            GeometryUtils.isPointInPolygon(Vec2(cx, cy), toePolygon);
        insideFlags[idx] = inside;

        final bucket = buckets[idx];
        if (bucket.isNotEmpty) {
          // Hücre merkezine (cx, cy) göre simetrik yerel pencere (3x3 komşuluk,
          // yarıçap <= 0.75 * Δx) ile yarı-açık kova kayma (bin-centering) sapmasını gider.
          final localPts = _collectCellCenterNeighborhood(
            row: r,
            col: c,
            rows: rows,
            cols: cols,
            cx: cx,
            cy: cy,
            radius: gridResolutionMeters * 0.75,
            buckets: buckets,
          );
          final evalPts = localPts.isNotEmpty ? localPts : bucket;
          final surfaceZ = _cellCenterWeightedZ(
            evalPts,
            cx,
            cy,
            outlierThresholdMeters: isSmallObj ? 0.04 : 0.25,
          );
          surfaceZArr[idx] = surfaceZ;
          measuredFlags[idx] = true;
          sampleCountArr[idx] = bucket.length;

          // Hücre belirsizliği ve güvenilirlik sınıfı
          final sigma = _estimateCellUncertaintyMeters(evalPts, sensorType);
          uncertaintyArr[idx] = sigma;
          confidenceArr[idx] = _classifyConfidence(sigma, sensorType);
          colorArr[idx] = _averageColor(evalPts);
        } else {
          surfaceZArr[idx] = baseZ;
        }
      }
    }

    // 6. Etek içindeki taranmamış (boş) hücreleri en yakın ölçülen komşulardan IDW
    // ile enterpole et, ancak açıkça "unmeasured / tahmini" olarak işaretle.
    final interpolatedFlags = List<bool>.filled(totalCells, false);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final idx = r * cols + c;
        if (!insideFlags[idx] || measuredFlags[idx]) continue;

        final interp = _interpolateFromNeighbors(
          row: r,
          col: c,
          rows: rows,
          cols: cols,
          measuredFlags: measuredFlags,
          surfaceZArr: surfaceZArr,
          baseZArr: baseZArr,
        );

        if (interp != null) {
          surfaceZArr[idx] = interp;
        } else {
          surfaceZArr[idx] = baseZArr[idx];
        }
        interpolatedFlags[idx] = true;
        confidenceArr[idx] = CellConfidenceClass.unmeasured;
        // Enterpole edilen hücrelere yüksek muhafazakar belirsizlik ata
        final localDh = (surfaceZArr[idx] - baseZArr[idx]).abs();
        uncertaintyArr[idx] = math.max(0.08, localDh * 0.25);
      }
    }

    // 7. Hacim integrasyonu (Dolgu / Kazı / Net) ve istatistik toplama
    double fillVolume = 0.0;
    double cutVolume = 0.0;
    int insideCellCount = 0;
    double maxHeight = 0.0;

    int countMeasured = 0;
    int countLessCertain = 0;
    int countPoorlySeen = 0;
    int countUnmeasured = 0;

    double independentVarianceSum = 0.0;
    double unmeasuredVolumeContribution = 0.0;

    final cells = List<GridCell>.filled(
      totalCells,
      const GridCell(
        row: 0,
        col: 0,
        centerX: 0,
        centerY: 0,
        surfaceZ: 0,
        baseZ: 0,
        deltaH: 0,
        heightUncertaintyMeters: 0,
        confidenceClass: CellConfidenceClass.unmeasured,
        insideToePolygon: false,
        sampleCount: 0,
      ),
    );

    for (var r = 0; r < rows; r++) {
      final cy = originY + (r + 0.5) * gridResolutionMeters;
      for (var c = 0; c < cols; c++) {
        final cx = originX + (c + 0.5) * gridResolutionMeters;
        final idx = r * cols + c;
        final deltaH = surfaceZArr[idx] - baseZArr[idx];

        final cell = GridCell(
          row: r,
          col: c,
          centerX: cx,
          centerY: cy,
          surfaceZ: surfaceZArr[idx],
          baseZ: baseZArr[idx],
          deltaH: deltaH,
          heightUncertaintyMeters: uncertaintyArr[idx],
          confidenceClass: confidenceArr[idx],
          insideToePolygon: insideFlags[idx],
          sampleCount: sampleCountArr[idx],
          isInterpolated: interpolatedFlags[idx],
          colorArgb: colorArr[idx],
        );
        cells[idx] = cell;

        if (!insideFlags[idx]) continue;

        insideCellCount++;

        if (deltaH > 0) {
          fillVolume += deltaH * cellArea;
        } else if (deltaH < 0) {
          cutVolume += deltaH.abs() * cellArea;
        }

        final relevantHeight = mode.isExcavation
            ? (deltaH < 0 ? deltaH.abs() : 0.0)
            : (deltaH > 0 ? deltaH : 0.0);
        if (relevantHeight > maxHeight) {
          maxHeight = relevantHeight;
        }

        switch (cell.confidenceClass) {
          case CellConfidenceClass.measured:
            countMeasured++;
            break;
          case CellConfidenceClass.lessCertain:
            countLessCertain++;
            break;
          case CellConfidenceClass.poorlySeen:
            countPoorlySeen++;
            break;
          case CellConfidenceClass.unmeasured:
            countUnmeasured++;
            unmeasuredVolumeContribution +=
                cell.heightUncertaintyMeters * cellArea;
            break;
        }

        independentVarianceSum +=
            math.pow(cell.heightUncertaintyMeters * cellArea, 2).toDouble();
      }
    }

    final footprintArea = insideCellCount * cellArea;
    final netVolume = fillVolume - cutVolume;
    final primaryVolume = mode.isExcavation ? cutVolume : fillVolume;
    final averageHeight =
        footprintArea > 1e-9 ? primaryVolume / footprintArea : 0.0;
    final oneCmError = BestFitPlaneCalculator.oneCmGroundErrorM3(footprintArea);

    // 8. Minimum Alanlı Çevreleyen Dikdörtgen (OBB - Rotating Calipers)
    final obb = GeometryUtils.computeOrientedBoundingBox(toePolygon);

    // 9. Güvenilirlik yüzdeleri, hata yayılımı (±ΔV) ve Tarama Kararı (Verdict)
    double pct(int count) =>
        insideCellCount == 0 ? 0.0 : (count / insideCellCount) * 100.0;

    final measuredPct = pct(countMeasured);
    final lessCertainPct = pct(countLessCertain);
    final poorlySeenPct = pct(countPoorlySeen);
    final unmeasuredPct = pct(countUnmeasured);

    // Zemin düzlemi sistematik belirsizliği + hücre istatistiksel belirsizliği + taranmamış alan katkısı
    final groundSystematicErr = footprintArea * groundPlane.rmseMeters;
    final volumeUncertainty = math.sqrt(
      groundSystematicErr * groundSystematicErr +
          independentVarianceSum +
          unmeasuredVolumeContribution * unmeasuredVolumeContribution,
    );

    if (unmeasuredPct > 15.0) {
      warnings.add(
        'Yüzeyin %${unmeasuredPct.toStringAsFixed(1)} bölümü kamera/sensör tarafından doğrudan görülmedi ve çevreden enterpole edildi.',
      );
    }
    if (groundRingCoveragePercent < 60.0 && groundRingCoveragePercent > 0.0) {
      warnings.add(
        'Zemin halkası kapsama oranı düşük (%${groundRingCoveragePercent.toStringAsFixed(0)}). Etek çevresindeki boş zemini daha fazla tarayın.',
      );
    }
    if (groundPlane.rmseCm > 4.0) {
      warnings.add(
        'Referans zemin düzlemi sapması yüksek (${groundPlane.rmseCm.toStringAsFixed(1)} cm RMSE).',
      );
    }

    // "Tahmin Yapmama" Koruması (Yetersiz Veri Reddi)
    final reliablePct = measuredPct + lessCertainPct;
    if (insideCellCount == 0 ||
        unmeasuredPct > 45.0 ||
        reliablePct < 35.0 ||
        groundRingCoveragePercent < 35.0) {
      insufficientData = true;
      if (unmeasuredPct > 45.0) {
        warnings.add(
          'Yüzeyin %${unmeasuredPct.toStringAsFixed(0)} kısmı hiç taranmadığı için güvenilir hacim üretilemiyor.',
        );
      }
    }

    final ScanVerdict verdict;
    if (insufficientData) {
      verdict = ScanVerdict.insufficientData;
    } else if (measuredPct >= 75.0 &&
        unmeasuredPct <= 10.0 &&
        groundRingCoveragePercent >= 75.0 &&
        groundPlane.rmseCm <= 3.0) {
      verdict = ScanVerdict.goodScan;
    } else {
      verdict = ScanVerdict.usableScan;
    }

    final confidence = ConfidenceStats(
      measuredPercent: measuredPct,
      lessCertainPercent: lessCertainPct,
      poorlySeenPercent: poorlySeenPct,
      unmeasuredPercent: unmeasuredPct,
      groundRingCoveragePercent: groundRingCoveragePercent,
      groundFitRmseCm: groundPlane.rmseCm,
      volumeUncertaintyM3: volumeUncertainty,
      verdict: verdict,
      warningsTr: warnings,
    );

    return VolumeResult(
      mode: mode,
      sensorType: sensorType,
      gridResolutionMeters: gridResolutionMeters,
      rows: rows,
      cols: cols,
      originX: originX,
      originY: originY,
      fillVolumeM3: fillVolume,
      cutVolumeM3: cutVolume,
      netVolumeM3: netVolume,
      footprintAreaM2: footprintArea,
      lengthMeters: obb.lengthMeters,
      widthMeters: obb.widthMeters,
      maxHeightMeters: maxHeight,
      averageHeightMeters: averageHeight,
      oneCmGroundErrorM3: oneCmError,
      groundPlane: groundPlane,
      walls: walls,
      toePolygon: toePolygon,
      orientedBoundingBox: obb,
      confidence: confidence,
      totalPointCount: points.length,
      cells: cells,
    );
  }

  /// Manuel Etek Düzenleyicide (Toe Editor) kullanıcı köşe noktasını sürüklediğinde
  /// mevcut zemin düzlemini ve nokta bulutunu kullanarak hacmi anında yeniden hesaplar.
  static VolumeResult recalculateWithEditedToePolygon({
    required VolumeResult previous,
    required List<MeasuredPoint3D> points,
    required List<Vec2> editedToePolygon,
  }) {
    return compute(
      points: points,
      mode: previous.mode,
      sensorType: previous.sensorType,
      walls: previous.walls,
      gridResolutionMeters: previous.gridResolutionMeters,
      manualToePolygon: editedToePolygon,
      explicitGroundPlane: previous.groundPlane,
    );
  }

  static List<MeasuredPoint3D> _collectCellCenterNeighborhood({
    required int row,
    required int col,
    required int rows,
    required int cols,
    required double cx,
    required double cy,
    required double radius,
    required List<List<MeasuredPoint3D>> buckets,
  }) {
    final radiusSq = radius * radius;
    final found = <MeasuredPoint3D>[];
    final rMin = math.max(0, row - 1);
    final rMax = math.min(rows - 1, row + 1);
    final cMin = math.max(0, col - 1);
    final cMax = math.min(cols - 1, col + 1);

    for (var r = rMin; r <= rMax; r++) {
      for (var c = cMin; c <= cMax; c++) {
        final b = buckets[r * cols + c];
        if (b.isEmpty) continue;
        for (final p in b) {
          final dx = p.x - cx;
          final dy = p.y - cy;
          if (dx * dx + dy * dy <= radiusSq) {
            found.add(p);
          }
        }
      }
    }
    return found;
  }

  /// Hücre merkezine (cx, cy) göre ters mesafe ağırlıklı (IDW) + aykırı değer
  /// bastırmalı kot tahmini. Duvar kenarları gibi asimetrik sınırlarda yarı-açık
  /// kova kayma sapmasını ortadan kaldırır.
  static double _cellCenterWeightedZ(
    List<MeasuredPoint3D> pts,
    double cx,
    double cy, {
    double outlierThresholdMeters = 0.25,
  }) {
    if (pts.length == 1) return pts.first.z;

    // Medyan etrafında ağır aykırı değerleri dışla
    final zs = pts.map((p) => p.z).toList()..sort();
    final medianZ = zs[zs.length ~/ 2];

    const epsSq = 1e-6;
    double wSum = 0.0;
    double wzSum = 0.0;
    for (final p in pts) {
      if (pts.length >= 5 && (p.z - medianZ).abs() > outlierThresholdMeters) {
        continue;
      }
      final dx = p.x - cx;
      final dy = p.y - cy;
      final w = 1.0 / (dx * dx + dy * dy + epsSq);
      wSum += w;
      wzSum += w * p.z;
    }
    return wSum > 0.0 ? wzSum / wSum : medianZ;
  }

  /// Çoklu görüş açısı, gözlem sayısı, sensör varyansı ve mesafeden hücre
  /// dikey belirsizliğini (1-sigma, metre) kestirir.
  static double _estimateCellUncertaintyMeters(
    List<MeasuredPoint3D> bucket,
    DepthSensorType sensorType,
  ) {
    double avgStd = 0;
    double avgDist = 0;
    double bestAngle = 0;
    int totalObs = 0;

    for (final p in bucket) {
      avgStd += p.depthStdDevMeters;
      avgDist += p.cameraDistanceMeters;
      if (p.triangulationAngleDeg > bestAngle) {
        bestAngle = p.triangulationAngleDeg;
      }
      totalObs += p.observationCount;
    }
    final count = bucket.length;
    avgStd /= count;
    avgDist /= count;

    // Gözlem sayısı arttıkça belirsizlik 1/sqrt(N) ile iyileşir
    final obsFactor = 1.0 / math.sqrt(math.max(1, totalObs / 2.0));
    // Dar üçgenleme açısı (< 10°) fotogrametride belirsizliği artırır
    final anglePenalty = sensorType.hasHardwareDepth
        ? 1.0
        : (bestAngle < 5.0 ? 4.0 : (bestAngle < 12.0 ? 2.0 : 1.0));
    // Mesafe faktörü (3 m üzeri çözünürlük düşer)
    final distFactor = avgDist <= 2.5 ? 1.0 : (avgDist / 2.5);

    final baseScale = sensorType.hasHardwareDepth ? 1.0 : 2.5;
    return avgStd * baseScale * obsFactor * anglePenalty * distFactor;
  }

  static CellConfidenceClass _classifyConfidence(
    double sigmaMeters,
    DepthSensorType sensorType,
  ) {
    if (sensorType.hasHardwareDepth) {
      // LiDAR / Depth API eşikleri: <= 1.5 cm, 1.5–3 cm, > 3 cm
      if (sigmaMeters <= 0.015) return CellConfidenceClass.measured;
      if (sigmaMeters <= 0.030) return CellConfidenceClass.lessCertain;
      return CellConfidenceClass.poorlySeen;
    } else {
      // Yalnızca fotogrametri eşikleri: <= 5 cm, 5–30 cm, > 30 cm
      if (sigmaMeters <= 0.050) return CellConfidenceClass.measured;
      if (sigmaMeters <= 0.300) return CellConfidenceClass.lessCertain;
      return CellConfidenceClass.poorlySeen;
    }
  }

  /// Ters Mesafe Ağırlıklı (IDW) komşu enterpolasyonu (görünmeyen tepe/taban/duvar arkası).
  static double? _interpolateFromNeighbors({
    required int row,
    required int col,
    required int rows,
    required int cols,
    required List<bool> measuredFlags,
    required List<double> surfaceZArr,
    required List<double> baseZArr,
    int maxSearchRadius = 12,
  }) {
    double weightSum = 0.0;
    double valueSum = 0.0;

    for (var radius = 1; radius <= maxSearchRadius; radius++) {
      final rMin = math.max(0, row - radius);
      final rMax = math.min(rows - 1, row + radius);
      final cMin = math.max(0, col - radius);
      final cMax = math.min(cols - 1, col + radius);

      for (var r = rMin; r <= rMax; r++) {
        for (var c = cMin; c <= cMax; c++) {
          // Yalnızca mevcut Chebyshev halka kenarındaki hücrelere bak
          if ((r - row).abs() != radius && (c - col).abs() != radius) continue;
          final idx = r * cols + c;
          if (!measuredFlags[idx]) continue;

          final dr = (r - row).toDouble();
          final dc = (c - col).toDouble();
          final distSq = dr * dr + dc * dc;
          if (distSq < 1e-9) continue;

          final w = 1.0 / distSq;
          weightSum += w;
          valueSum += w * surfaceZArr[idx];
        }
      }

      if (weightSum > 0.0 && radius >= 2) {
        return valueSum / weightSum;
      }
    }

    return weightSum > 0.0 ? valueSum / weightSum : null;
  }

  static int? _averageColor(List<MeasuredPoint3D> bucket) {
    int rSum = 0, gSum = 0, bSum = 0, count = 0;
    for (final p in bucket) {
      final c = p.colorArgb;
      if (c == null) continue;
      rSum += (c >> 16) & 0xFF;
      gSum += (c >> 8) & 0xFF;
      bSum += c & 0xFF;
      count++;
    }
    if (count == 0) return null;
    final r = (rSum ~/ count).clamp(0, 255);
    final g = (gSum ~/ count).clamp(0, 255);
    final b = (bSum ~/ count).clamp(0, 255);
    return (0xFF << 24) | (r << 16) | (g << 8) | b;
  }
}
