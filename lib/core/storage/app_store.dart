import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_settings.dart';
import '../math/material_catalog.dart';
import '../models/geometry_types.dart';
import '../models/material_density.dart';
import '../models/scan_mode.dart';
import '../models/scan_record.dart';
import '../theme/eg_tema.dart';

class WeeklyDashboardStats {
  final int scanCountThisWeek;
  final double totalVolumeM3ThisWeek;
  final double totalEstimatedTonsThisWeek;

  const WeeklyDashboardStats({
    required this.scanCountThisWeek,
    required this.totalVolumeM3ThisWeek,
    required this.totalEstimatedTonsThisWeek,
  });
}

/// 3DTARA Merkezi %100 Çevrimdışı Durum ve Kalıcı Depolama Deposu.
///
/// - Varsayılan hazır/demo veri yüklemez; uygulama tamamen temiz başlar.
/// - Tüm taramalar, nokta bulutları (Manuel Etek Düzenleyici için), projeler,
///   özel malzemeler ve uygulama ayarları cihazın yerel depolamasına kalıcı kaydedilir.
class AppStore extends ChangeNotifier {
  final bool persistToDisk;

  AppStore({this.persistToDisk = true});

  final Map<String, ScanRecord> _scans = {};
  final Map<String, ProjectJob> _projects = {};
  final Map<String, List<MeasuredPoint3D>> _pointClouds = {};
  final List<MaterialDensity> _customMaterials = [];
  AppSettings _settings = const AppSettings();
  bool _loaded = false;
  bool _disposed = false;
  Future<void>? _loadFuture;
  Future<void> _persistChain = Future<void>.value();
  Future<void> _settingsPersistChain = Future<void>.value();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  AppSettings get settings => _settings;
  bool get isLoaded => _loaded;

  List<MaterialDensity> get allMaterials => [
        ...MaterialCatalogService.builtInMaterials,
        ..._customMaterials,
      ];

  MaterialDensity findMaterialById(String id) {
    return allMaterials.firstWhere(
      (m) => m.id == id,
      orElse: () => MaterialCatalogService.builtInMaterials.first,
    );
  }

  List<MeasuredPoint3D>? pointCloudFor(String scanId) => _pointClouds[scanId];

  /// Cihazdaki kalıcı ayarları ve kayıtlı tarama/proje verilerini yükler.
  Future<void> loadFromDisk() {
    _loadFuture ??= _loadFromDiskImpl();
    return _loadFuture!;
  }

  Future<void> _loadFromDiskImpl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _settings = _readSettings(prefs);

      final file = await _storeFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        final data = jsonDecode(raw) as Map<String, dynamic>;

        for (final item in (data['projects'] as List<dynamic>? ?? [])) {
          try {
            final proj = ProjectJob.fromJson(
              Map<String, dynamic>.from(item as Map),
            );
            _projects.putIfAbsent(proj.id, () => proj);
          } catch (_) {}
        }

        final existingMatIds = _customMaterials.map((m) => m.id).toSet();
        for (final item in (data['customMaterials'] as List<dynamic>? ?? [])) {
          try {
            final mat = MaterialDensity.fromJson(
              Map<String, dynamic>.from(item as Map),
            );
            if (existingMatIds.add(mat.id)) {
              _customMaterials.add(mat);
            }
          } catch (_) {}
        }

        for (final item in (data['scans'] as List<dynamic>? ?? [])) {
          try {
            final rec = ScanRecord.fromJson(
              Map<String, dynamic>.from(item as Map),
            );
            _scans.putIfAbsent(rec.id, () => rec);
          } catch (_) {}
        }

        final cloudsMap =
            data['pointClouds'] as Map<String, dynamic>? ?? const {};
        for (final entry in cloudsMap.entries) {
          try {
            final pts = (entry.value as List<dynamic>)
                .map((e) => MeasuredPoint3D.fromJson(
                      Map<String, dynamic>.from(e as Map),
                    ))
                .toList();
            _pointClouds.putIfAbsent(entry.key, () => pts);
          } catch (_) {}
        }
      }
    } catch (_) {
      // İlk kurulumda veya test ortamında platform kanalı yoksa temiz başla.
    } finally {
      _loaded = true;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<File> _storeFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'tara3d_local_store.json'));
  }

  Future<void> _persistData() {
    if (!persistToDisk) return Future<void>.value();
    _persistChain = _persistChain.then((_) async {
      if (_loadFuture != null) {
        try {
          await _loadFuture;
        } catch (_) {}
      }
      try {
        final payload = {
          'projects': _projects.values.map((e) => e.toJson()).toList(),
          'customMaterials': _customMaterials.map((e) => e.toJson()).toList(),
          'scans': _scans.values.map((e) => e.toJson()).toList(),
          'pointClouds': _pointClouds.map(
            (k, v) => MapEntry(k, v.map((pt) => pt.toJson()).toList()),
          ),
        };
        final encoded = jsonEncode(payload);
        final file = await _storeFile();
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(encoded, flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        // Widget test ortamında disk yazma sessizce atlanır.
      }
    });
    return _persistChain;
  }

  Future<void> _deleteFileIfExists(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  void _cleanupScanFiles(ScanRecord? rec) {
    if (rec == null) return;
    _deleteFileIfExists(rec.referencePhotoPath);
    _deleteFileIfExists(rec.rawCaptureBundlePath);
  }

  Future<void> updateSettings(AppSettings next) {
    _settings = next;
    notifyListeners();
    if (!persistToDisk) return Future<void>.value();
    _settingsPersistChain = _settingsPersistChain.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('themeMode', next.themeMode.name);
        await prefs.setString('paletteId', next.paletteId.name);
        await prefs.setString('language', next.language.name);
        await prefs.setString('volumeUnit', next.volumeUnit.name);
        await prefs.setString('weightUnit', next.weightUnit.name);
        await prefs.setDouble('dsmResolution', next.dsmResolutionMeters);
        if (next.defaultContourIntervalMeters == null) {
          await prefs.remove('contourInterval');
        } else {
          await prefs.setDouble(
            'contourInterval',
            next.defaultContourIntervalMeters!,
          );
        }
        await prefs.setString('defaultMaterialId', next.defaultMaterialId);
        await prefs.setBool('keepScreenAwake', next.keepScreenAwake);
        await prefs.setString('defaultScannedBy', next.defaultScannedBy);
        await prefs.setString('defaultCheckedBy', next.defaultCheckedBy);
      } catch (_) {}
    });
    return _settingsPersistChain;
  }

  AppSettings _readSettings(SharedPreferences prefs) {
    ThemeMode parseTheme(String? v) => ThemeMode.values.firstWhere(
          (e) => e.name == v,
          orElse: () => ThemeMode.dark,
        );
    EgPaletteId parsePalette(String? v) => EgPaletteId.values.firstWhere(
          (e) => e.name == v,
          orElse: () => EgPaletteId.obsidyenKehribar,
        );
    AppLanguage parseLang(String? v) => AppLanguage.values.firstWhere(
          (e) => e.name == v,
          orElse: () => AppLanguage.tr,
        );
    VolumeUnit parseVol(String? v) => VolumeUnit.values.firstWhere(
          (e) => e.name == v,
          orElse: () => VolumeUnit.cubicMeters,
        );
    WeightUnit parseWeight(String? v) => WeightUnit.values.firstWhere(
          (e) => e.name == v,
          orElse: () => WeightUnit.metricTons,
        );

    return AppSettings(
      themeMode: parseTheme(prefs.getString('themeMode')),
      paletteId: parsePalette(prefs.getString('paletteId')),
      language: parseLang(prefs.getString('language')),
      volumeUnit: parseVol(prefs.getString('volumeUnit')),
      weightUnit: parseWeight(prefs.getString('weightUnit')),
      dsmResolutionMeters: prefs.getDouble('dsmResolution') ?? 0.10,
      defaultContourIntervalMeters: prefs.getDouble('contourInterval'),
      defaultMaterialId: prefs.getString('defaultMaterialId') ?? 'road_base',
      keepScreenAwake: prefs.getBool('keepScreenAwake') ?? true,
      defaultScannedBy: prefs.getString('defaultScannedBy') ?? '',
      defaultCheckedBy: prefs.getString('defaultCheckedBy') ?? '',
    );
  }

  // ==================== TARAMA CRUD ====================

  List<ScanRecord> getAllScans() {
    final list = _scans.values.toList()
      ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return list;
  }

  List<ScanRecord> getPendingQueueScans() => getAllScans()
      .where((s) => s.status == ScanProcessingStatus.queuedForLater)
      .toList();

  List<ScanRecord> getScansByProject(String projectId) =>
      getAllScans().where((s) => s.projectId == projectId).toList();

  void saveScanWithPointCloud(
    ScanRecord record, {
    List<MeasuredPoint3D>? pointCloud,
  }) {
    if (pointCloud != null) {
      // Depolama hızını ve JSON boyutunu korumak için çok yoğun bulutları dengeli seyrelt
      const maxStoredPts = 3200;
      if (pointCloud.length > maxStoredPts) {
        final stride = (pointCloud.length / maxStoredPts).ceil();
        _pointClouds[record.id] = [
          for (var i = 0; i < pointCloud.length; i += stride) pointCloud[i],
        ];
      } else {
        _pointClouds[record.id] = pointCloud;
      }
    }
    saveScan(record);
  }

  void saveScan(ScanRecord record) {
    final prev = _scans[record.id];
    // Eski projeden bağ kopar (proje değiştirildiyse)
    if (prev?.projectId != null &&
        prev!.projectId != record.projectId &&
        _projects.containsKey(prev.projectId)) {
      final oldProj = _projects[prev.projectId]!;
      _projects[oldProj.id] = oldProj.copyWith(
        scanIds: oldProj.scanIds.where((id) => id != record.id).toList(),
      );
    }

    if (prev != null) {
      if (prev.rawCaptureBundlePath != record.rawCaptureBundlePath) {
        _deleteFileIfExists(prev.rawCaptureBundlePath);
      }
      if (prev.referencePhotoPath != record.referencePhotoPath) {
        _deleteFileIfExists(prev.referencePhotoPath);
      }
    }

    _scans[record.id] = record;

    // Yeni projeye ekle
    if (record.projectId != null && _projects.containsKey(record.projectId)) {
      final proj = _projects[record.projectId]!;
      if (!proj.scanIds.contains(record.id)) {
        _projects[proj.id] = proj.copyWith(
          scanIds: [...proj.scanIds, record.id],
        );
      }
    }

    notifyListeners();
    _persistData();
  }

  void deleteScan(String scanId) {
    final existing = _scans.remove(scanId);
    _pointClouds.remove(scanId);
    _cleanupScanFiles(existing);
    if (existing?.projectId != null &&
        _projects.containsKey(existing!.projectId)) {
      final proj = _projects[existing.projectId]!;
      _projects[proj.id] = proj.copyWith(
        scanIds: proj.scanIds.where((id) => id != scanId).toList(),
      );
    }
    notifyListeners();
    _persistData();
  }

  // ==================== PROJE CRUD ====================

  List<ProjectJob> getAllProjects() {
    final list = _projects.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  void saveProject(ProjectJob project) {
    _projects[project.id] = project;
    notifyListeners();
    _persistData();
  }

  /// Projeyi siler; [deleteAssociatedScans] true ise bağlı taramaları da siler,
  /// false ise taramaların proje bağlantısını kaldırıp saklar.
  void deleteProject(String projectId, {bool deleteAssociatedScans = false}) {
    final removedProj = _projects.remove(projectId);
    _deleteFileIfExists(removedProj?.lastPdfPath);
    final affectedIds = _scans.values
        .where((s) => s.projectId == projectId)
        .map((s) => s.id)
        .toList();

    for (final sid in affectedIds) {
      if (deleteAssociatedScans) {
        final removed = _scans.remove(sid);
        _pointClouds.remove(sid);
        _cleanupScanFiles(removed);
      } else {
        final rec = _scans[sid]!;
        _scans[sid] = rec.copyWith(clearProjectId: true);
      }
    }

    notifyListeners();
    _persistData();
  }

  // ==================== ÖZEL MALZEME CRUD ====================

  List<MaterialDensity> getCustomMaterials() =>
      List.unmodifiable(_customMaterials);

  void saveCustomMaterial(MaterialDensity material) {
    _customMaterials.add(material);
    notifyListeners();
    _persistData();
  }

  void deleteCustomMaterial(String materialId) {
    _customMaterials.removeWhere((m) => m.id == materialId);
    notifyListeners();
    _persistData();
  }

  // ==================== ANALİTİK & TEMİZLİK ====================

  WeeklyDashboardStats getWeeklyStats(DateTime now) {
    final cutoff = now.subtract(const Duration(days: 7));
    int count = 0;
    double vol = 0.0;
    double tons = 0.0;

    for (final s in _scans.values) {
      if (s.capturedAt.isAfter(cutoff) &&
          s.status == ScanProcessingStatus.completed &&
          (s.result?.confidence.verdict.isValidMeasurement ?? false)) {
        count++;
        vol += s.primaryVolumeM3;
        tons += s.estimatedMetricTons;
      }
    }
    return WeeklyDashboardStats(
      scanCountThisWeek: count,
      totalVolumeM3ThisWeek: vol,
      totalEstimatedTonsThisWeek: tons,
    );
  }

  Future<void> clearAllData() async {
    for (final rec in _scans.values) {
      _cleanupScanFiles(rec);
    }
    for (final proj in _projects.values) {
      _deleteFileIfExists(proj.lastPdfPath);
    }
    _scans.clear();
    _projects.clear();
    _pointClouds.clear();
    notifyListeners();
    await _persistData();
  }
}
