import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/config/app_settings.dart';
import '../../core/config/app_version.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/math/material_catalog.dart';
import '../../core/models/geometry_types.dart';
import '../../core/models/live_mesh_3d.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/scan_record.dart';
import '../../core/models/volume_result.dart';
import '../../core/models/processing_progress.dart';
import '../../core/storage/app_store.dart';
import '../../core/theme/eg_tema.dart';
import '../about/about_screen.dart';
import '../inspector/scan_result_screen.dart';
import '../inspector/widgets/dsm_viewer_painter.dart';
import '../live_scan/live_scan_screen.dart';
import '../live_scan/widgets/live_3d_mesh_painter.dart';
import '../projects/projects_screen.dart';
import '../reporting/model_3d_exporter.dart';
import '../scan/processing_modal.dart';
import '../scan/scan_capture_service.dart';
import '../scan/scan_screen.dart';
import '../settings/settings_screen.dart';

/// 3DTARA Ana Ekran (EG Tasarım Sistemi: 4 Resmi Renk Paleti × Koyu & Açık Tema).
class DashboardScreen extends StatefulWidget {
  final AppStore store;

  const DashboardScreen({super.key, required this.store});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _tabIndex = 0;

  /// "Sonra işle" kuyruğundaki ham paketlerin bellekteki yakalama meta verisi.
  final Map<String, CapturedScanBundle> _pendingBundles = {};
  bool _isProcessingQueued = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final eg = EgRenkler.of(context);
        final cfg = widget.store.settings;
        final s = AppStrings(cfg.language);

        final stats = widget.store.getWeeklyStats(DateTime.now());
        final allScans = widget.store.getAllScans();
        final completedScans = allScans
            .where((e) => e.status == ScanProcessingStatus.completed)
            .toList();
        final pendingQueue = widget.store.getPendingQueueScans();

        final weeklyVol = MaterialCatalogService.convertVolumeFromM3(
          stats.totalVolumeM3ThisWeek,
          cfg.volumeUnit,
        );
        final weeklyWeight = MaterialCatalogService.convertWeightFromMetricTons(
          stats.totalEstimatedTonsThisWeek,
          cfg.weightUnit,
        );
        final useSmallWeeklyUnits = stats.scanCountThisWeek > 0 &&
            stats.totalVolumeM3ThisWeek > 0 &&
            stats.totalVolumeM3ThisWeek < 0.1 &&
            cfg.volumeUnit == VolumeUnit.cubicMeters;
        final weeklyVolText = useSmallWeeklyUnits
            ? '${(stats.totalVolumeM3ThisWeek * 1000).toStringAsFixed(2)} L'
            : '${weeklyVol.toStringAsFixed(1)} ${cfg.volumeUnit.symbol}';
        final weeklyWeightText = useSmallWeeklyUnits
            ? '${(stats.totalEstimatedTonsThisWeek * 1000).toStringAsFixed(1)} kg'
            : '${weeklyWeight.toStringAsFixed(0)} ${cfg.weightUnit.symbol}';

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 26,
                    height: 26,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(
                      Icons.view_in_ar_outlined,
                      color: eg.accent,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: EgBosluk.x2),
                const Text('3DTARA'),
                const SizedBox(width: EgBosluk.x2),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: EgBosluk.x2,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: eg.ok.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                      border: Border.all(color: eg.ok.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      '${s.offlineTag} · ${AppVersion.displayTag}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: eg.ok,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              // Sekme 0: Taramalar
              ListView(
                padding: const EdgeInsets.fromLTRB(
                  EgBosluk.x4,
                  EgBosluk.x4,
                  EgBosluk.x4,
                  EgBosluk.x12 + EgBosluk.x8,
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(EgBosluk.x4),
                    decoration: BoxDecoration(
                      color: eg.surface,
                      borderRadius: BorderRadius.circular(EgYaricap.orta),
                      border: Border.all(color: eg.border, width: 1),
                    ),
                    child: Row(
                      children: [
                        _summaryMetric(
                          label: s.weeklyScans,
                          value: '${stats.scanCountThisWeek}',
                          valueColor: eg.text,
                          eg: eg,
                        ),
                        Container(width: 1, height: 34, color: eg.border),
                        _summaryMetric(
                          label: s.weeklyVolume,
                          value: weeklyVolText,
                          valueColor: eg.accentText,
                          eg: eg,
                        ),
                        Container(width: 1, height: 34, color: eg.border),
                        _summaryMetric(
                          label: s.weeklyTonnage,
                          value: weeklyWeightText,
                          valueColor: eg.ok,
                          eg: eg,
                        ),
                      ],
                    ),
                  ),

                  // İşlenmeyi bekleyen taramalar kuyruğu
                  if (pendingQueue.isNotEmpty) ...[
                    const SizedBox(height: EgBosluk.x6),
                    Text(
                      s.pendingQueueTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: eg.text2,
                      ),
                    ),
                    const SizedBox(height: EgBosluk.x2),
                    ...pendingQueue.map(
                      (q) => Padding(
                        padding: const EdgeInsets.only(bottom: EgBosluk.x2),
                        child: _pendingCard(q, eg, s),
                      ),
                    ),
                  ],

                  const SizedBox(height: EgBosluk.x6),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        s.recentScans,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: eg.text2,
                        ),
                      ),
                      if (completedScans.isNotEmpty)
                        Text(
                          '${completedScans.length} kayıt',
                          style: TextStyle(color: eg.muted, fontSize: 12),
                        ),
                    ],
                  ),
                  const SizedBox(height: EgBosluk.x2),

                  if (completedScans.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: EgBosluk.x6,
                        vertical: EgBosluk.x8,
                      ),
                      decoration: BoxDecoration(
                        color: eg.surface,
                        borderRadius: BorderRadius.circular(EgYaricap.orta),
                        border: Border.all(color: eg.border, width: 1),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.view_in_ar_outlined,
                            size: 38,
                            color: eg.muted,
                          ),
                          const SizedBox(height: EgBosluk.x3),
                          Text(
                            s.emptyScansTitle,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: eg.text,
                            ),
                          ),
                          const SizedBox(height: EgBosluk.x2),
                          Text(
                            s.emptyScansDesc,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: eg.text2, fontSize: 13),
                          ),
                          const SizedBox(height: EgBosluk.x4),
                          ElevatedButton.icon(
                            onPressed: _showScanModeSelector,
                            icon: const Icon(Icons.videocam_outlined, size: 18),
                            label: Text(s.newScan),
                          ),
                        ],
                      ),
                    )
                  else
                    ...completedScans.map(
                      (scan) => Padding(
                        padding: const EdgeInsets.only(bottom: EgBosluk.x2),
                        child: _scanRowCard(scan, eg, s),
                      ),
                    ),
                ],
              ),

              // Sekme 1: Projeler
              ProjectsScreen(store: widget.store),

              // Sekme 2: Ayarlar
              SettingsScreen(store: widget.store),

              // Sekme 3: Hakkında
              AboutScreen(s: s),
            ],
          ),
          floatingActionButton: _tabIndex == 0
              ? FloatingActionButton.extended(
                  backgroundColor: eg.accent,
                  foregroundColor: eg.onAccent,
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                  ),
                  onPressed: _showScanModeSelector,
                  icon: const Icon(Icons.videocam_outlined, size: 20),
                  label: Text(
                    s.newScan,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                )
              : null,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: eg.border, width: 1)),
            ),
            child: NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (i) => setState(() => _tabIndex = i),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.layers_outlined),
                  selectedIcon: const Icon(Icons.layers),
                  label: s.navScans,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.folder_outlined),
                  selectedIcon: const Icon(Icons.folder),
                  label: s.navProjects,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.tune_outlined),
                  selectedIcon: const Icon(Icons.tune),
                  label: s.navSettings,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.info_outline),
                  selectedIcon: const Icon(Icons.info),
                  label: s.navAbout,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _summaryMetric({
    required String label,
    required String value,
    required Color valueColor,
    required EgRenkler eg,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: EgBosluk.x2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: eg.muted),
            ),
            const SizedBox(height: EgBosluk.x1),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: valueColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForMode(ScanMode mode) {
    if (mode.isLiveScan) return Icons.threed_rotation;
    if (mode.isSmallObject) return Icons.view_in_ar_outlined;
    if (mode.isExcavation) return Icons.south_east;
    return Icons.landscape_outlined;
  }

  Widget _pendingCard(ScanRecord scan, EgRenkler eg, AppStrings s) {
    return Container(
      padding: const EdgeInsets.all(EgBosluk.x3),
      decoration: BoxDecoration(
        color: eg.surface,
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: eg.warn.withValues(alpha: 0.65), width: 1),
      ),
      child: Row(
        children: [
          Icon(Icons.schedule_outlined, color: eg.warn, size: 20),
          const SizedBox(width: EgBosluk.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  scan.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: eg.text,
                  ),
                ),
                Text(
                  '${scan.mode.displayNameTr} · ${DateFormat('dd.MM.yyyy HH:mm').format(scan.capturedAt)}',
                  style: TextStyle(fontSize: 12, color: eg.text2),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed:
                _isProcessingQueued ? null : () => _processQueuedScan(scan),
            child: Text(s.processNow),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, size: 18, color: eg.muted),
            onPressed: () {
              _pendingBundles.remove(scan.id);
              widget.store.deleteScan(scan.id);
            },
          ),
        ],
      ),
    );
  }

  Widget _scanRowCard(ScanRecord scan, EgRenkler eg, AppStrings s) {
    final cfg = widget.store.settings;
    final isSmallObj = scan.mode.isObjectScale;
    final vol = MaterialCatalogService.convertVolumeFromM3(
      scan.primaryVolumeM3,
      cfg.volumeUnit,
    );
    final weight = MaterialCatalogService.convertWeightFromMetricTons(
      scan.estimatedMetricTons,
      cfg.weightUnit,
    );
    final primaryVolumeLabel = isSmallObj
        ? '${(scan.primaryVolumeM3 * 1000.0).toStringAsFixed(2)} L'
        : '${vol.toStringAsFixed(2)} ${cfg.volumeUnit.symbol}';
    final secondaryMetricLabel = isSmallObj && scan.result != null
        ? '${(scan.result!.lengthMeters * 100).toStringAsFixed(1)}×${(scan.result!.widthMeters * 100).toStringAsFixed(1)} cm'
        : '${weight.toStringAsFixed(1)} ${cfg.weightUnit.symbol}';

    final hasPhoto = scan.referencePhotoPath != null &&
        File(scan.referencePhotoPath!).existsSync();

    return InkWell(
      onTap: scan.result == null
          ? null
          : () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ScanResultScreen(
                    record: scan,
                    store: widget.store,
                  ),
                ),
              );
            },
      borderRadius: BorderRadius.circular(EgYaricap.orta),
      child: Container(
        padding: const EdgeInsets.all(EgBosluk.x3),
        decoration: BoxDecoration(
          color: eg.surface,
          borderRadius: BorderRadius.circular(EgYaricap.orta),
          border: Border.all(color: eg.border, width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: eg.raised,
                borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                border: Border.all(color: eg.border),
              ),
              child: hasPhoto
                  ? Image.file(
                      File(scan.referencePhotoPath!),
                      fit: BoxFit.cover,
                    )
                  : (scan.liveMesh != null && !scan.liveMesh!.isEmpty)
                      ? CustomPaint(
                          painter: Live3DMeshPainter(
                            mesh: scan.liveMesh!,
                            style: LiveRenderStyle.textured,
                            lightStudioBackground: true,
                            showTurntableRing: false,
                            showDimensionLabels: false,
                            colors: eg,
                          ),
                          child: const SizedBox.expand(),
                        )
                      : (scan.result != null)
                          ? CustomPaint(
                              painter: DsmViewerPainter(
                                result: scan.result!,
                                contours: const [],
                                cameraMode: InspectorCameraMode.view3d,
                                overlayLayer: InspectorOverlayLayer.height,
                                showScaleBar: false,
                                showAxisGizmo: false,
                                colors: eg,
                              ),
                              child: const SizedBox.expand(),
                            )
                          : Icon(
                              _iconForMode(scan.mode),
                              color: eg.accentText,
                              size: 22,
                            ),
            ),
            const SizedBox(width: EgBosluk.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scan.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: eg.text,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${scan.mode.displayNameTr} · ${scan.material.nameTr}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: eg.text2),
                  ),
                  Text(
                    DateFormat('dd.MM.yyyy HH:mm').format(scan.capturedAt),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: eg.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: EgBosluk.x2),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  primaryVolumeLabel,
                  style: TextStyle(
                    color: eg.accentText,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  secondaryMetricLabel,
                  style: TextStyle(
                    color: eg.text2,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, size: 18, color: eg.muted),
              onSelected: (action) {
                if (action == 'share') {
                  _quickShareScan(scan);
                } else if (action == 'rename') {
                  _renameScanDialog(scan, s);
                } else if (action == 'project') {
                  _assignProjectDialog(scan, s);
                } else if (action == 'delete') {
                  _confirmDeleteScan(scan, s, eg);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'share', child: Text(s.shareScanData)),
                PopupMenuItem(value: 'rename', child: Text(s.rename)),
                PopupMenuItem(
                  value: 'project',
                  child: Text(s.selectProjectOptional),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(s.delete, style: TextStyle(color: eg.danger)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _quickShareScan(ScanRecord scan) async {
    try {
      final jsonFile = await Model3DExporter.exportScanSummaryJsonFile(
        record: scan,
      );
      await Share.shareXFiles(
        [XFile(jsonFile.path, mimeType: 'application/json')],
        subject: '3DTARA · ${scan.title}',
        text:
            '${scan.title} (${scan.mode.displayNameTr}) — Hacim: ${scan.primaryVolumeM3.toStringAsFixed(4)} m³',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tarama paylaşılamadı: $e')),
      );
    }
  }

  void _showScanModeSelector() {
    final eg = EgRenkler.of(context);
    final s = AppStrings(widget.store.settings.language);
    final projects = widget.store.getAllProjects();
    String? selectedProjectId;

    showModalBottomSheet<ScanMode>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.82,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(EgBosluk.x4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s.selectScanMode,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: eg.text,
                    ),
                  ),
                  if (projects.isNotEmpty) ...[
                    const SizedBox(height: EgBosluk.x3),
                    DropdownButtonFormField<String?>(
                      value: selectedProjectId,
                      decoration: InputDecoration(
                        labelText: s.selectProjectOptional,
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(s.noProject),
                        ),
                        ...projects.map(
                          (p) => DropdownMenuItem<String?>(
                            value: p.id,
                            child: Text(p.name),
                          ),
                        ),
                      ],
                      onChanged: (val) =>
                          setSheetState(() => selectedProjectId = val),
                    ),
                  ],
                  const SizedBox(height: EgBosluk.x3),
                  ...ScanMode.values.map(
                    (mode) => ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: EgBosluk.x2,
                      ),
                      leading: Icon(
                        _iconForMode(mode),
                        color: mode.isLiveScan
                            ? eg.info
                            : (mode.isSmallObject ? eg.ok : eg.accentText),
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              s.isTr ? mode.displayNameTr : mode.displayNameEn,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (mode.isLiveScan) ...[
                            const SizedBox(width: EgBosluk.x2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: eg.info.withValues(alpha: 0.16),
                                borderRadius:
                                    BorderRadius.circular(EgYaricap.kucuk),
                                border: Border.all(
                                  color: eg.info.withValues(alpha: 0.65),
                                ),
                              ),
                              child: Text(
                                'CANLI 3B',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: eg.info,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        s.isTr ? mode.descriptionTr : mode.descriptionEn,
                      ),
                      trailing: Icon(Icons.chevron_right, color: eg.muted),
                      onTap: () => Navigator.of(ctx).pop(mode),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).then((selectedMode) {
      if (selectedMode == null || !mounted) return;
      if (selectedMode.isLiveScan) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LiveScanScreen(
              sensorType: DepthSensorType.photogrammetryOnly,
              strings: s,
              keepScreenAwake: widget.store.settings.keepScreenAwake,
              onComplete: (completed) {
                Navigator.of(context).pop();
                _saveAndOpenCompletedLiveScan(
                  completed,
                  projectId: selectedProjectId,
                );
              },
            ),
          ),
        );
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ScanScreen(
            mode: selectedMode,
            sensorType: DepthSensorType.photogrammetryOnly,
            strings: s,
            keepScreenAwake: widget.store.settings.keepScreenAwake,
            onFinishCapture: (bundle, {required bool processNow}) {
              Navigator.of(context).pop();
              if (processNow) {
                _runProcessingAndOpenResult(
                  bundle,
                  projectId: selectedProjectId,
                  isFromQueue: false,
                );
              } else {
                _saveQueuedBundle(bundle, projectId: selectedProjectId);
              }
            },
          ),
        ),
      );
    });
  }

  void _saveAndOpenCompletedLiveScan(
    CompletedLiveScan completed, {
    String? projectId,
  }) {
    final cfg = widget.store.settings;
    final defaultMat = widget.store.findMaterialById(cfg.defaultMaterialId);
    final scanNumber = widget.store.getAllScans().length + 1;

    final record = ScanRecord(
      id: completed.id,
      title: '${ScanMode.liveScan.displayNameTr} #$scanNumber',
      projectId: projectId,
      capturedAt: completed.capturedAt,
      mode: ScanMode.liveScan,
      sensorType: completed.sensorType,
      status: ScanProcessingStatus.completed,
      material: defaultMat,
      result: completed.result,
      liveMesh: completed.mesh,
      referencePhotoPath: completed.referencePhotoPath,
      scannedBy: cfg.defaultScannedBy,
      checkedBy: cfg.defaultCheckedBy,
    );

    widget.store.saveScanWithPointCloud(
      record,
      pointCloud: completed.pointCloud,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScanResultScreen(
          record: record,
          store: widget.store,
        ),
      ),
    );
  }

  Future<void> _saveQueuedBundle(
    CapturedScanBundle bundle, {
    String? projectId,
  }) async {
    final cfg = widget.store.settings;
    final defaultMat = widget.store.findMaterialById(cfg.defaultMaterialId);
    final scanNumber = widget.store.getAllScans().length + 1;

    String? bundlePath;
    try {
      final docs = await getApplicationDocumentsDirectory();
      bundlePath = p.join(docs.path, 'raw_bundles', '${bundle.id}.json');
      await bundle.saveToFile(bundlePath);
    } catch (_) {
      bundlePath = null;
    }

    _pendingBundles[bundle.id] = bundle;
    widget.store.saveScan(
      ScanRecord(
        id: bundle.id,
        title: '${bundle.mode.displayNameTr} #$scanNumber',
        projectId: projectId,
        capturedAt: bundle.capturedAt,
        mode: bundle.mode,
        sensorType: bundle.sensorType,
        status: ScanProcessingStatus.queuedForLater,
        material: defaultMat,
        rawCaptureBundlePath: bundlePath,
        referencePhotoPath: bundle.referencePhotoPath,
        scannedBy: cfg.defaultScannedBy,
        checkedBy: cfg.defaultCheckedBy,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Ham tarama paketi "Sonra işle" kuyruğuna kaydedildi.'),
      ),
    );
  }

  Future<void> _processQueuedScan(ScanRecord queued) async {
    if (_isProcessingQueued) return;
    setState(() => _isProcessingQueued = true);
    try {
      final loadedFromDisk = _pendingBundles[queued.id] ??
          await CapturedScanBundle.loadFromFile(queued.rawCaptureBundlePath);
      if (!mounted) return;

      if (loadedFromDisk == null) {
        final isEn = widget.store.settings.language == AppLanguage.en;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Raw capture bundle could not be loaded; cannot estimate volume.'
                  : 'Ham tarama paketi diskten yüklenemedi; tahmin yapılamaz.',
            ),
          ),
        );
        return;
      }

      await _runProcessingAndOpenResult(
        loadedFromDisk,
        projectId: queued.projectId,
        existingTitle: queued.title,
        isFromQueue: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessingQueued = false);
      } else {
        _isProcessingQueued = false;
      }
    }
  }

  Future<void> _runProcessingAndOpenResult(
    CapturedScanBundle bundle, {
    String? projectId,
    String? existingTitle,
    bool isFromQueue = false,
  }) async {
    final cfg = widget.store.settings;
    final s = AppStrings(cfg.language);
    final progressController =
        StreamController<ProcessingProgressEvent>.broadcast();
    var deferredToLater = false;
    var cancelled = false;
    var dialogOpen = false;
    BuildContext? modalContext;

    void closeModalSafely() {
      if (dialogOpen && modalContext != null && modalContext!.mounted) {
        dialogOpen = false;
        Navigator.of(modalContext!).pop();
      }
    }

    if (!mounted) return;
    dialogOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) {
          modalContext = dialogCtx;
          return ProcessingModal(
            progressStream: progressController.stream,
            keepScreenAwake: cfg.keepScreenAwake,
            isFromQueue: isFromQueue,
            strings: s,
            onProcessLater: isFromQueue
                ? null
                : () {
                    deferredToLater = true;
                    closeModalSafely();
                    _saveQueuedBundle(bundle, projectId: projectId);
                  },
            onCancel: () {
              cancelled = true;
              closeModalSafely();
            },
          );
        },
      ).whenComplete(() {
        dialogOpen = false;
      }),
    );

    // Dialog ilk karede bağlansın diye bir olay döngüsü bekle
    await Future<void>.delayed(Duration.zero);

    ({VolumeResult result, List<MeasuredPoint3D> pointCloud})? processed;
    Object? pipelineError;

    try {
      processed = await ScanReconstructionPipeline.processBundle(
        bundle: bundle,
        gridResolutionMeters: cfg.dsmResolutionMeters,
        progressController: progressController,
        isCancelled: () => cancelled || deferredToLater,
      );
    } catch (e) {
      pipelineError = e;
    } finally {
      await progressController.close();
      closeModalSafely();
    }

    if (!mounted) return;

    if (pipelineError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tarama işlenirken hata oluştu: $pipelineError'),
        ),
      );
      return;
    }

    if (cancelled || deferredToLater || processed == null) return;

    final defaultMat = widget.store.findMaterialById(cfg.defaultMaterialId);
    final scanNumber = widget.store.getAllScans().length + 1;
    final record = ScanRecord(
      id: bundle.id,
      title: existingTitle ?? '${bundle.mode.displayNameTr} #$scanNumber',
      projectId: projectId,
      capturedAt: bundle.capturedAt,
      mode: bundle.mode,
      sensorType: bundle.sensorType,
      status: ScanProcessingStatus.completed,
      material: defaultMat,
      result: processed.result,
      referencePhotoPath: bundle.referencePhotoPath,
      scannedBy: cfg.defaultScannedBy,
      checkedBy: cfg.defaultCheckedBy,
    );

    _pendingBundles.remove(bundle.id);
    widget.store.saveScanWithPointCloud(
      record,
      pointCloud: processed.pointCloud,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScanResultScreen(
          record: record,
          store: widget.store,
        ),
      ),
    );
  }

  void _renameScanDialog(ScanRecord scan, AppStrings s) {
    showDialog<void>(
      context: context,
      builder: (_) => _RenameScanDialog(
        title: s.rename,
        labelText: s.scanName,
        initialValue: scan.title,
        cancelLabel: s.cancel,
        saveLabel: s.save,
        onSave: (nextTitle) {
          widget.store.saveScan(scan.copyWith(title: nextTitle));
        },
      ),
    );
  }

  void _assignProjectDialog(ScanRecord scan, AppStrings s) {
    final projects = widget.store.getAllProjects();
    showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.selectProjectOptional),
        children: [
          SimpleDialogOption(
            onPressed: () {
              widget.store.saveScan(scan.copyWith(clearProjectId: true));
              Navigator.of(ctx).pop();
            },
            child: Text(s.noProject),
          ),
          ...projects.map(
            (p) => SimpleDialogOption(
              onPressed: () {
                widget.store.saveScan(scan.copyWith(projectId: p.id));
                Navigator.of(ctx).pop();
              },
              child: Text(p.name),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteScan(ScanRecord scan, AppStrings s, EgRenkler eg) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteScanTitle),
        content: Text(s.deleteScanConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: eg.dangerFill,
              foregroundColor: eg.onDanger,
            ),
            onPressed: () {
              widget.store.deleteScan(scan.id);
              Navigator.of(ctx).pop();
            },
            child: Text(s.delete),
          ),
        ],
      ),
    );
  }
}

class _RenameScanDialog extends StatefulWidget {
  final String title;
  final String labelText;
  final String initialValue;
  final String cancelLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;

  const _RenameScanDialog({
    required this.title,
    required this.labelText,
    required this.initialValue,
    required this.cancelLabel,
    required this.saveLabel,
    required this.onSave,
  });

  @override
  State<_RenameScanDialog> createState() => _RenameScanDialogState();
}

class _RenameScanDialogState extends State<_RenameScanDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        decoration: InputDecoration(labelText: widget.labelText),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        ElevatedButton(
          onPressed: () {
            final nextTitle = _ctrl.text.trim();
            if (nextTitle.isEmpty) return;
            widget.onSave(nextTitle);
            Navigator.of(context).pop();
          },
          child: Text(widget.saveLabel),
        ),
      ],
    );
  }
}
