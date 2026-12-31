import 'live_mesh_3d.dart';
import 'material_density.dart';
import 'scan_mode.dart';
import 'volume_result.dart';

/// Tek bir tarama kaydı (100% yerel depolamada saklanır).
class ScanRecord {
  final String id;
  final String title;
  final String? projectId;
  final String? stockpileGroupId; // Aynı yığının tekrar taramalarını bağlar
  final DateTime capturedAt;
  final ScanMode mode;
  final DepthSensorType sensorType;
  final ScanProcessingStatus status;
  final MaterialDensity material;

  /// İşleme tamamlandığında dolu olur; "Sonra İşle" kuyruğunda null olabilir.
  final VolumeResult? result;

  /// Canlı 3B Tarama modundan üretilen kapalı RGB renkli 3B üçgen ağı.
  final LiveMesh3D? liveMesh;

  /// Cihaz içi dosya yolları (ham paket, referans fotoğraf).
  final String? rawCaptureBundlePath;
  final String? referencePhotoPath;

  /// Saha notları ve imza bilgileri.
  final String notes;
  final String? scannedBy;
  final String? checkedBy;

  /// Opsiyonel yerel GPS koordinatı (yalnızca cihazda kaydedilir).
  final double? latitude;
  final double? longitude;

  const ScanRecord({
    required this.id,
    required this.title,
    this.projectId,
    this.stockpileGroupId,
    required this.capturedAt,
    required this.mode,
    required this.sensorType,
    required this.status,
    required this.material,
    this.result,
    this.liveMesh,
    this.rawCaptureBundlePath,
    this.referencePhotoPath,
    this.notes = '',
    this.scannedBy,
    this.checkedBy,
    this.latitude,
    this.longitude,
  });

  double get primaryVolumeM3 => result?.primaryVolumeM3 ?? 0.0;
  double get estimatedMetricTons =>
      result?.estimatedMetricTons(material.densityTonPerM3) ?? 0.0;

  ScanRecord copyWith({
    String? title,
    String? projectId,
    bool clearProjectId = false,
    String? stockpileGroupId,
    ScanProcessingStatus? status,
    MaterialDensity? material,
    VolumeResult? result,
    LiveMesh3D? liveMesh,
    String? referencePhotoPath,
    String? notes,
    String? scannedBy,
    String? checkedBy,
  }) {
    return ScanRecord(
      id: id,
      title: title ?? this.title,
      projectId: clearProjectId ? null : (projectId ?? this.projectId),
      stockpileGroupId: stockpileGroupId ?? this.stockpileGroupId,
      capturedAt: capturedAt,
      mode: mode,
      sensorType: sensorType,
      status: status ?? this.status,
      material: material ?? this.material,
      result: result ?? this.result,
      liveMesh: liveMesh ?? this.liveMesh,
      rawCaptureBundlePath: rawCaptureBundlePath,
      referencePhotoPath: referencePhotoPath ?? this.referencePhotoPath,
      notes: notes ?? this.notes,
      scannedBy: scannedBy ?? this.scannedBy,
      checkedBy: checkedBy ?? this.checkedBy,
      latitude: latitude,
      longitude: longitude,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'projectId': projectId,
        'stockpileGroupId': stockpileGroupId,
        'capturedAt': capturedAt.toIso8601String(),
        'mode': mode.name,
        'sensorType': sensorType.name,
        'status': status.name,
        'material': material.toJson(),
        'result': result?.toJson(),
        if (liveMesh != null) 'liveMesh': liveMesh!.toJson(),
        'rawCaptureBundlePath': rawCaptureBundlePath,
        'referencePhotoPath': referencePhotoPath,
        'notes': notes,
        'scannedBy': scannedBy,
        'checkedBy': checkedBy,
        'latitude': latitude,
        'longitude': longitude,
      };

  factory ScanRecord.fromJson(Map<String, dynamic> json) => ScanRecord(
        id: json['id'] as String,
        title: json['title'] as String,
        projectId: json['projectId'] as String?,
        stockpileGroupId: json['stockpileGroupId'] as String?,
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        mode: ScanMode.values.byName(json['mode'] as String),
        sensorType: DepthSensorType.values.byName(json['sensorType'] as String),
        status: ScanProcessingStatus.values.byName(json['status'] as String),
        material: MaterialDensity.fromJson(
          Map<String, dynamic>.from(json['material'] as Map),
        ),
        result: json['result'] == null
            ? null
            : VolumeResult.fromJson(
                Map<String, dynamic>.from(json['result'] as Map),
              ),
        liveMesh: json['liveMesh'] == null
            ? null
            : LiveMesh3D.fromJson(
                Map<String, dynamic>.from(json['liveMesh'] as Map),
              ),
        rawCaptureBundlePath: json['rawCaptureBundlePath'] as String?,
        referencePhotoPath: json['referencePhotoPath'] as String?,
        notes: json['notes'] as String? ?? '',
        scannedBy: json['scannedBy'] as String?,
        checkedBy: json['checkedBy'] as String?,
        latitude: (json['latitude'] as num?)?.toDouble(),
        longitude: (json['longitude'] as num?)?.toDouble(),
      );
}

/// Müşteri / Şantiye / Proje iş grubu.
class ProjectJob {
  final String id;
  final String name;
  final String clientName;
  final String siteLocation;
  final DateTime createdAt;
  final String notes;
  final List<String> scanIds;
  final String? lastPdfPath;
  final DateTime? lastPdfGeneratedAt;

  const ProjectJob({
    required this.id,
    required this.name,
    required this.clientName,
    required this.siteLocation,
    required this.createdAt,
    this.notes = '',
    this.scanIds = const [],
    this.lastPdfPath,
    this.lastPdfGeneratedAt,
  });

  ProjectJob copyWith({
    String? name,
    String? clientName,
    String? siteLocation,
    String? notes,
    List<String>? scanIds,
    String? lastPdfPath,
    DateTime? lastPdfGeneratedAt,
    bool clearLastPdf = false,
  }) {
    return ProjectJob(
      id: id,
      name: name ?? this.name,
      clientName: clientName ?? this.clientName,
      siteLocation: siteLocation ?? this.siteLocation,
      createdAt: createdAt,
      notes: notes ?? this.notes,
      scanIds: scanIds ?? this.scanIds,
      lastPdfPath: clearLastPdf ? null : (lastPdfPath ?? this.lastPdfPath),
      lastPdfGeneratedAt: clearLastPdf
          ? null
          : (lastPdfGeneratedAt ?? this.lastPdfGeneratedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'clientName': clientName,
        'siteLocation': siteLocation,
        'createdAt': createdAt.toIso8601String(),
        'notes': notes,
        'scanIds': scanIds,
        'lastPdfPath': lastPdfPath,
        'lastPdfGeneratedAt': lastPdfGeneratedAt?.toIso8601String(),
      };

  factory ProjectJob.fromJson(Map<String, dynamic> json) => ProjectJob(
        id: json['id'] as String,
        name: json['name'] as String,
        clientName: json['clientName'] as String,
        siteLocation: json['siteLocation'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        notes: json['notes'] as String? ?? '',
        scanIds: (json['scanIds'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        lastPdfPath: json['lastPdfPath'] as String?,
        lastPdfGeneratedAt: json['lastPdfGeneratedAt'] == null
            ? null
            : DateTime.tryParse(json['lastPdfGeneratedAt'] as String),
      );
}
