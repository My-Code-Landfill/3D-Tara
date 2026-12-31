import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/math/material_catalog.dart';
import '../../core/models/live_mesh_3d.dart';
import '../../core/models/material_density.dart';
import '../../core/models/scan_mode.dart';
import '../../core/models/scan_record.dart';
import '../../core/models/volume_result.dart';
import '../../core/storage/app_store.dart';
import '../../core/theme/eg_tema.dart';
import '../live_scan/live_model_viewer_screen.dart';
import '../live_scan/widgets/live_3d_mesh_painter.dart';
import '../reporting/model_3d_exporter.dart';
import '../reporting/pdf_preview_screen.dart';
import '../reporting/pdf_report_generator.dart';
import 'inspector_screen.dart';
import 'widgets/dsm_viewer_painter.dart';

/// Tarama Sonuç Özeti Ekranı (PDF Önizleme, 5 Formatlı 3D Dışa Aktarım, Veri Paylaşımı).
class ScanResultScreen extends StatefulWidget {
  final ScanRecord record;
  final AppStore store;

  const ScanResultScreen({
    super.key,
    required this.record,
    required this.store,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  late ScanRecord _record;
  late VolumeUnit _volumeUnit;
  late WeightUnit _weightUnit;
  double _previewYaw = 0.52;
  bool _busyExport = false;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
    _volumeUnit = widget.store.settings.volumeUnit;
    _weightUnit = widget.store.settings.weightUnit;
  }

  @override
  void didUpdateWidget(covariant ScanResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record != widget.record) {
      _record = widget.record;
    }
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final s = AppStrings(widget.store.settings.language);
    final result = _record.result;
    if (result == null) {
      return Scaffold(
        appBar: AppBar(title: Text(_record.title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(EgBosluk.x6),
            child: Text(
              s.isTr
                  ? 'Bu tarama için henüz ölçüm sonucu bulunmuyor.'
                  : 'No measurement result is available for this scan yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: eg.text2),
            ),
          ),
        ),
      );
    }
    final isSmallObj = _record.mode.isObjectScale;
    final hasLiveMesh =
        _record.liveMesh != null && !_record.liveMesh!.isEmpty;
    final verdict = result.confidence.verdict;
    final verdictColor = switch (verdict) {
      ScanVerdict.goodScan => eg.ok,
      ScanVerdict.usableScan => eg.warn,
      ScanVerdict.insufficientData => eg.danger,
    };

    final displayVolume = MaterialCatalogService.convertVolumeFromM3(
      result.primaryVolumeM3,
      _volumeUnit,
    );
    final displayWeight = MaterialCatalogService.calculateWeight(
      volumeM3: result.primaryVolumeM3,
      densityTonPerM3: _record.material.densityTonPerM3,
      targetUnit: _weightUnit,
    );
    final volumeLiters = result.primaryVolumeM3 * 1000.0;
    final weightKg =
        result.estimatedMetricTons(_record.material.densityTonPerM3) * 1000.0;

    final hasPhoto = _record.referencePhotoPath != null &&
        File(_record.referencePhotoPath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: Text(_record.title),
        actions: [
          IconButton(
            icon: Icon(Icons.edit_outlined, color: eg.text2),
            tooltip: s.rename,
            onPressed: () => _renameScan(s),
          ),
          IconButton(
            icon: Icon(Icons.share_outlined, color: eg.accentText),
            tooltip: s.shareScanData,
            onPressed: _busyExport ? null : _showShareDataSheet,
          ),
          if (!isSmallObj)
            PopupMenuButton<VolumeUnit>(
              icon: Icon(Icons.straighten_outlined, color: eg.text2),
              onSelected: (u) => setState(() => _volumeUnit = u),
              itemBuilder: (_) => VolumeUnit.values
                  .map(
                    (u) => PopupMenuItem(
                      value: u,
                      child: Text('Hacim birimi: ${u.symbol}'),
                    ),
                  )
                  .toList(),
            ),
          IconButton(
            icon: Icon(Icons.delete_outline, color: eg.danger),
            tooltip: s.delete,
            onPressed: () => _confirmDelete(s, eg),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(EgBosluk.x4),
        children: [
          // Durum rozetleri (renk + metin + ikon birlikte: CVD uyumlu, dar ekranda taşmaz)
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: EgBosluk.x2,
                  runSpacing: EgBosluk.x1,
                  children: [
                    _badge(
                      verdict.badgeTr,
                      verdictColor,
                      icon: verdict.isValidMeasurement
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                    ),
                    _badge(
                      s.isTr
                          ? _record.mode.displayNameTr
                          : _record.mode.displayNameEn,
                      eg.info,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: EgBosluk.x2),
              Text(
                s.measuredPctText(result.confidence.measuredPercent),
                style: TextStyle(
                  color: eg.text2,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: EgBosluk.x4),

          if (!verdict.isValidMeasurement) ...[
            Container(
              padding: const EdgeInsets.all(EgBosluk.x4),
              decoration: BoxDecoration(
                color: eg.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(EgYaricap.orta),
                border: Border.all(color: eg.danger),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.insufficientDataBanner,
                    style: TextStyle(
                      color: eg.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: EgBosluk.x2),
                  ...result.confidence.warningsTr.map(
                    (w) => Padding(
                      padding: const EdgeInsets.only(bottom: EgBosluk.x1),
                      child: Text(
                        '• $w',
                        style: TextStyle(fontSize: 13, color: eg.text),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: EgBosluk.x4),
          ],

          // Ana Hacim ve Boyut / Tonaj paneli
          Container(
            padding: const EdgeInsets.all(EgBosluk.x4),
            decoration: BoxDecoration(
              color: eg.surface,
              borderRadius: BorderRadius.circular(EgYaricap.orta),
              border: Border.all(color: eg.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSmallObj
                            ? s.objectVolumeLabel
                            : (_record.mode.isExcavation
                                ? s.excavationVolumeLabel
                                : s.measuredVolumeLabel),
                        style: TextStyle(color: eg.muted, fontSize: 12),
                      ),
                      const SizedBox(height: EgBosluk.x1),
                      Text(
                        isSmallObj
                            ? '${volumeLiters.toStringAsFixed(2)} L'
                            : '${displayVolume.toStringAsFixed(2)} ${_volumeUnit.symbol}',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                          color: eg.accentText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: EgBosluk.x1),
                      Text(
                        isSmallObj
                            ? '${(volumeLiters * 1000).toStringAsFixed(0)} cm³ · ${result.primaryVolumeM3.toStringAsFixed(4)} m³'
                            : '±${result.confidence.volumeUncertaintyM3.toStringAsFixed(2)} m³ · '
                                '1 cm zemin: ±${result.oneCmGroundErrorM3.toStringAsFixed(2)} m³',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: eg.text2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: EgBosluk.x3),
                Container(width: 1, height: 60, color: eg.border),
                const SizedBox(width: EgBosluk.x3),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        isSmallObj ? s.dimensionsHeader : s.estimatedTonnageLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: eg.muted, fontSize: 12),
                      ),
                      const SizedBox(height: EgBosluk.x1),
                      Text(
                        isSmallObj
                            ? '${(result.lengthMeters * 100).toStringAsFixed(1)}×${(result.widthMeters * 100).toStringAsFixed(1)} cm'
                            : '${displayWeight.toStringAsFixed(1)} ${_weightUnit.symbol}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isSmallObj ? 18 : 22,
                          fontWeight: FontWeight.w600,
                          color: eg.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: EgBosluk.x1),
                      Text(
                        isSmallObj
                            ? 'Y: ${(result.maxHeightMeters * 100).toStringAsFixed(1)} cm · ${weightKg.toStringAsFixed(2)} kg'
                            : '${_record.material.densityTonPerM3.toStringAsFixed(2)} t/m³',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: eg.text2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: EgBosluk.x3),

          // Malzeme seçici
          Container(
            decoration: BoxDecoration(
              color: eg.surface,
              borderRadius: BorderRadius.circular(EgYaricap.orta),
              border: Border.all(color: eg.border),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: Icon(Icons.layers_outlined, color: eg.accentText),
                title: Text(
                  s.isTr ? _record.material.nameTr : _record.material.nameEn,
                  style: TextStyle(fontWeight: FontWeight.w600, color: eg.text),
                ),
                subtitle: Text(
                  '${_record.material.category.displayNameTr} · ${_record.material.densityTonPerM3.toStringAsFixed(2)} t/m³',
                  style: TextStyle(color: eg.text2, fontSize: 12.5),
                ),
                trailing: Icon(Icons.swap_horiz, color: eg.muted),
                onTap: _showMaterialPicker,
              ),
            ),
          ),
          const SizedBox(height: EgBosluk.x3),

          // Etkileşimli 3D / Plan İnceleme Kartı (Canlı Tarama için Yan Yana Kil | Dokulu 3B Stüdyo önizleme)
          Semantics(
            button: true,
            label: hasLiveMesh ? s.studioInspectShort : s.inspect3dShort,
            child: InkWell(
              onTap: () => hasLiveMesh
                  ? _openLiveStudioViewer()
                  : _openInspector(),
            borderRadius: BorderRadius.circular(EgYaricap.orta),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: eg.surface,
                borderRadius: BorderRadius.circular(EgYaricap.orta),
                border: Border.all(color: eg.accent.withValues(alpha: 0.7)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      setState(() => _previewYaw += d.delta.dx * 0.015);
                    },
                    child: SizedBox(
                      height: 216,
                      width: double.infinity,
                      child: hasLiveMesh
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      CustomPaint(
                                        painter: Live3DMeshPainter(
                                          mesh: _record.liveMesh!,
                                          style: LiveRenderStyle.clay,
                                          yawRadians: _previewYaw,
                                          lightStudioBackground: true,
                                          showTurntableRing: true,
                                          showDimensionLabels: false,
                                          colors: eg,
                                        ),
                                        child: const SizedBox.expand(),
                                      ),
                                      Positioned(
                                        left: 10,
                                        top: 10,
                                        child: _previewOverlayTag(s.studioClayTag),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  color: const Color(0xFFCBD5E1),
                                ),
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      CustomPaint(
                                        painter: Live3DMeshPainter(
                                          mesh: _record.liveMesh!,
                                          style: LiveRenderStyle.textured,
                                          yawRadians: _previewYaw,
                                          lightStudioBackground: true,
                                          showTurntableRing: true,
                                          showDimensionLabels: false,
                                          colors: eg,
                                        ),
                                        child: const SizedBox.expand(),
                                      ),
                                      Positioned(
                                        left: 10,
                                        top: 10,
                                        child: _previewOverlayTag(
                                          s.studioTexturedTag,
                                        ),
                                      ),
                                      Positioned(
                                        right: 8,
                                        bottom: 8,
                                        child: _previewOverlayTag(
                                          '${_record.liveMesh!.triangleCount} ${s.trianglesUnit}',
                                          icon: Icons.threesixty,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                CustomPaint(
                                  painter: DsmViewerPainter(
                                    result: result,
                                    contours: const [],
                                    cameraMode: InspectorCameraMode.view3d,
                                    overlayLayer: InspectorOverlayLayer.height,
                                    yawRadians: _previewYaw,
                                    showScaleBar: true,
                                    showAxisGizmo: true,
                                    colors: eg,
                                  ),
                                  child: const SizedBox.expand(),
                                ),
                                Positioned(
                                  left: 10,
                                  top: 10,
                                  child: _previewOverlayTag('3D DSM'),
                                ),
                                Positioned(
                                  right: 8,
                                  bottom: 8,
                                  child: _previewOverlayTag(
                                    s.dragToRotateHint,
                                    icon: Icons.threesixty,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  Divider(color: eg.border, height: 1),
                  Container(
                    color: eg.raised,
                    padding: const EdgeInsets.symmetric(
                      horizontal: EgBosluk.x3,
                      vertical: EgBosluk.x2,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.open_in_full_rounded,
                          size: 14,
                          color: eg.accentText,
                        ),
                        const SizedBox(width: EgBosluk.x2),
                        Expanded(
                          child: Text(
                            hasLiveMesh ? s.studioInspectShort : s.inspect3dShort,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: eg.accentText,
                            ),
                          ),
                        ),
                        const SizedBox(width: EgBosluk.x2),
                        Flexible(
                          child: Text(
                            isSmallObj
                                ? '${(result.lengthMeters * 100).toStringAsFixed(1)} × ${(result.widthMeters * 100).toStringAsFixed(1)} × ${(result.maxHeightMeters * 100).toStringAsFixed(1)} cm'
                                : '${result.lengthMeters.toStringAsFixed(1)} × ${result.widthMeters.toStringAsFixed(1)} m · Y ${result.maxHeightMeters.toStringAsFixed(2)} m',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 12,
                              color: eg.text2,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
          const SizedBox(height: EgBosluk.x3),
          _buildGeometryMetadataStrip(
            eg: eg,
            s: s,
            result: result,
            hasLiveMesh: hasLiveMesh,
            isSmallObj: isSmallObj,
          ),

          // Sahadan çekilen gerçek kamera referans fotoğrafı
          if (hasPhoto) ...[
            const SizedBox(height: EgBosluk.x3),
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: eg.surface,
                borderRadius: BorderRadius.circular(EgYaricap.orta),
                border: Border.all(color: eg.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      EgBosluk.x3,
                      EgBosluk.x2,
                      EgBosluk.x3,
                      EgBosluk.x2,
                    ),
                    child: Text(
                      '${s.siteRefPhotoLabel} · ${DateFormat('dd.MM.yyyy HH:mm').format(_record.capturedAt)}',
                      style: TextStyle(fontSize: 12, color: eg.text2),
                    ),
                  ),
                  SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: Image.file(
                      File(_record.referencePhotoPath!),
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: EgBosluk.x4),

          // 3D Dışa Aktarım (5 Format) ve Veri Paylaşımı satırı
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _busyExport ? null : _showExport3dSheet,
                  icon: const Icon(Icons.view_in_ar_outlined, size: 18),
                  label: Text(s.export3dModel),
                ),
              ),
              const SizedBox(width: EgBosluk.x2),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busyExport ? null : _showShareDataSheet,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: Text(s.shareScanData),
                ),
              ),
            ],
          ),
          const SizedBox(height: EgBosluk.x2),

          // PDF Doğrudan Aç & Fotoğraf / 3B Stüdyo Modeli satırı
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => hasLiveMesh
                      ? _openLiveStudioViewer(
                          initialStyle: LiveRenderStyle.textured,
                        )
                      : _openInspector(
                          initialLayer: InspectorOverlayLayer.photo,
                        ),
                  icon: Icon(
                    hasLiveMesh
                        ? Icons.threed_rotation
                        : Icons.photo_outlined,
                    size: 18,
                  ),
                  label: Text(hasLiveMesh ? s.open3dStudio : s.photoModelBtn),
                ),
              ),
              const SizedBox(width: EgBosluk.x2),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busyExport ? null : _openPdfReportInApp,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(s.viewPdfReport),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 5 en yaygın 3D veri formatı (OBJ, STL, PLY, GLB, XYZ) seçim ve paylaşım alt sayfası.
  void _showExport3dSheet() {
    final eg = EgRenkler.of(context);
    final s = AppStrings(widget.store.settings.language);
    showModalBottomSheet<Export3DFormat>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(EgBosluk.x4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.export3dTitle,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: eg.text,
                ),
              ),
              const SizedBox(height: EgBosluk.x1),
              Text(
                s.export3dDesc,
                style: TextStyle(fontSize: 12.5, color: eg.text2),
              ),
              const SizedBox(height: EgBosluk.x3),
              ...Export3DFormat.values.map(
                (fmt) => ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: EgBosluk.x2,
                  ),
                  leading: Container(
                    width: 44,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: eg.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                      border: Border.all(color: eg.accent.withValues(alpha: 0.6)),
                    ),
                    child: Text(
                      fmt.shortLabel,
                      style: TextStyle(
                        color: eg.accentText,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Text(
                    fmt.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    fmt.descriptionTr,
                    style: TextStyle(fontSize: 12, color: eg.text2),
                  ),
                  trailing: Icon(Icons.ios_share, size: 18, color: eg.muted),
                  onTap: () => Navigator.of(ctx).pop(fmt),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((format) {
      if (format == null || !mounted) return;
      _exportAndShare3d(format);
    });
  }

  Future<void> _exportAndShare3d(Export3DFormat format) async {
    setState(() => _busyExport = true);
    try {
      final file = await Model3DExporter.exportToFile(
        record: _record,
        format: format,
        sourcePoints: widget.store.pointCloudFor(_record.id),
      );
      final sizeKb = (await file.length()) / 1024.0;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: format.mimeType)],
        subject: '3DTARA ${_record.title} (${format.shortLabel})',
        text:
            '${_record.title} · ${format.displayName} (${sizeKb.toStringAsFixed(1)} KB)',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${format.shortLabel} dosyası oluşturuldu (${sizeKb.toStringAsFixed(1)} KB).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('3D dışa aktarım hatası: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyExport = false);
    }
  }

  /// Oluşturulan tarama verilerini (JSON paketi, PDF raporu, 3D model, özet metin) paylaşma menüsü.
  void _showShareDataSheet() {
    final eg = EgRenkler.of(context);
    final s = AppStrings(widget.store.settings.language);
    showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(EgBosluk.x4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.shareDataTitle,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: eg.text,
                ),
              ),
              const SizedBox(height: EgBosluk.x3),
              ListTile(
                leading: Icon(Icons.picture_as_pdf_outlined, color: eg.accentText),
                title: Text(s.sharePdfTitle),
                subtitle: Text(s.sharePdfSub),
                onTap: () => Navigator.of(ctx).pop('pdf'),
              ),
              ListTile(
                leading: Icon(Icons.data_object, color: eg.info),
                title: Text(s.shareJsonTitle),
                subtitle: Text(s.shareJsonSub),
                onTap: () => Navigator.of(ctx).pop('json'),
              ),
              ListTile(
                leading: Icon(Icons.view_in_ar_outlined, color: eg.ok),
                title: Text(s.share3dTitle),
                subtitle: Text(s.share3dSub),
                onTap: () => Navigator.of(ctx).pop('3d'),
              ),
              ListTile(
                leading: Icon(Icons.text_snippet_outlined, color: eg.text2),
                title: Text(s.shareTextTitle),
                subtitle: Text(s.shareTextSub),
                onTap: () => Navigator.of(ctx).pop('text'),
              ),
            ],
          ),
        ),
      ),
    ).then((choice) async {
      if (choice == null || !mounted) return;
      if (choice == '3d') {
        _showExport3dSheet();
        return;
      }
      if (choice == 'pdf') {
        await _sharePdfDirect();
        return;
      }
      if (choice == 'json') {
        await _shareJsonPackage();
        return;
      }
      if (choice == 'text') {
        final r = _record.result!;
        final summary = StringBuffer()
          ..writeln('3DTARA Tarama Özeti — ${_record.title}')
          ..writeln('Mod: ${_record.mode.displayNameTr}')
          ..writeln(
            'Tarih: ${DateFormat('dd.MM.yyyy HH:mm').format(_record.capturedAt)}',
          )
          ..writeln(
            _record.mode.isObjectScale
                ? 'Hacim: ${(r.primaryVolumeM3 * 1000).toStringAsFixed(2)} L (${r.primaryVolumeM3.toStringAsFixed(4)} m³)'
                : 'Hacim: ${r.primaryVolumeM3.toStringAsFixed(2)} m³ (±${r.confidence.volumeUncertaintyM3.toStringAsFixed(2)} m³)',
          )
          ..writeln(
            'Boyutlar: ${r.lengthMeters.toStringAsFixed(2)} × ${r.widthMeters.toStringAsFixed(2)} × ${r.maxHeightMeters.toStringAsFixed(2)} m',
          )
          ..writeln(
            'Malzeme: ${_record.material.nameTr} (${_record.material.densityTonPerM3.toStringAsFixed(2)} t/m³) · Tahmini ağırlık: ${_record.estimatedMetricTons.toStringAsFixed(2)} t',
          )
          ..writeln(
            'Kalite: ${r.confidence.verdict.badgeTr} (%${r.confidence.measuredPercent.toStringAsFixed(0)} ölçüldü)',
          );
        await Share.share(summary.toString(), subject: '3DTARA · ${_record.title}');
      }
    });
  }

  Future<void> _shareJsonPackage() async {
    setState(() => _busyExport = true);
    try {
      final file = await Model3DExporter.exportScanSummaryJsonFile(
        record: _record,
      );
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: '3DTARA Tarama Verisi — ${_record.title}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Veri paylaşılamadı: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyExport = false);
    }
  }

  Future<({Uint8List bytes, String filePath, String fileName})>
      _generateAndSaveSinglePdf() async {
    Uint8List? refBytes;
    if (_record.referencePhotoPath != null) {
      final f = File(_record.referencePhotoPath!);
      if (await f.exists()) {
        refBytes = await f.readAsBytes();
      }
    }

    final project = _record.projectId == null
        ? null
        : widget.store
            .getAllProjects()
            .where((p) => p.id == _record.projectId)
            .firstOrNull;

    final previewPng = await _render3DPreviewPng();

    final pdfBytes = await PdfReportGenerator.generateSingleScanReport(
      record: _record,
      project: project,
      model3dPreviewPng: previewPng,
      referenceSitePhotoPng: refBytes,
    );

    final docs = await getApplicationDocumentsDirectory();
    final reportsDir = Directory(p.join(docs.path, 'reports'));
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    final fileName =
        '3DTARA_${Model3DExporter.sanitizeFilename(_record.title)}_${_record.id}.pdf';
    final filePath = p.join(reportsDir.path, fileName);
    await File(filePath).writeAsBytes(pdfBytes, flush: true);

    return (bytes: pdfBytes, filePath: filePath, fileName: fileName);
  }

  /// PDF Sayfa 1 için 3D model önizlemesini offscreen yüksek çözünürlüklü PNG'ye çizer.
  Future<Uint8List?> _render3DPreviewPng() async {
    try {
      const width = 900.0;
      const height = 460.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final mesh = _record.liveMesh;
      if (mesh != null && !mesh.isEmpty) {
        const halfW = width * 0.5;
        Live3DMeshPainter(
          mesh: mesh,
          style: LiveRenderStyle.clay,
          yawRadians: _previewYaw,
          lightStudioBackground: true,
          showTurntableRing: true,
          showDimensionLabels: true,
        ).paint(canvas, const Size(halfW, height));

        canvas.save();
        canvas.translate(halfW, 0);
        Live3DMeshPainter(
          mesh: mesh,
          style: LiveRenderStyle.textured,
          yawRadians: _previewYaw,
          lightStudioBackground: true,
          showTurntableRing: true,
          showDimensionLabels: false,
        ).paint(canvas, const Size(halfW, height));
        canvas.restore();

        canvas.drawLine(
          const Offset(halfW, 0),
          const Offset(halfW, height),
          Paint()
            ..color = const Color(0xFFCBD5E1)
            ..strokeWidth = 2,
        );
      } else if (_record.result != null) {
        DsmViewerPainter(
          result: _record.result!,
          contours: const [],
          cameraMode: InspectorCameraMode.view3d,
          overlayLayer: InspectorOverlayLayer.height,
          yawRadians: _previewYaw,
          showScaleBar: true,
          showAxisGizmo: true,
          colors: EgRenkler.light,
        ).paint(canvas, const Size(width, height));
      } else {
        return null;
      }

      final picture = recorder.endRecording();
      final img = await picture.toImage(width.toInt(), height.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _openPdfReportInApp() async {
    setState(() => _busyExport = true);
    try {
      final saved = await _generateAndSaveSinglePdf();
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(
            title: '${_record.title} — PDF Rapor',
            fileName: saved.fileName,
            pdfBytes: saved.bytes,
            savedFilePath: saved.filePath,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF oluşturulamadı: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyExport = false);
    }
  }

  Future<void> _sharePdfDirect() async {
    setState(() => _busyExport = true);
    try {
      final saved = await _generateAndSaveSinglePdf();
      await Share.shareXFiles(
        [XFile(saved.filePath, mimeType: 'application/pdf')],
        subject: '3DTARA PDF Raporu — ${_record.title}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF paylaşılamadı: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyExport = false);
    }
  }

  void _openLiveStudioViewer({
    LiveRenderStyle initialStyle = LiveRenderStyle.sideBySide,
  }) {
    final s = AppStrings(widget.store.settings.language);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LiveModelViewerScreen(
          record: _record,
          initialStyle: initialStyle,
          strings: s,
        ),
      ),
    );
  }

  void _openInspector({
    InspectorOverlayLayer initialLayer = InspectorOverlayLayer.height,
  }) {
    final s = AppStrings(widget.store.settings.language);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => InspectorScreen(
          record: _record,
          sourcePoints: widget.store.pointCloudFor(_record.id),
          initialOverlayLayer: initialLayer,
          initialContourInterval:
              widget.store.settings.defaultContourIntervalMeters,
          strings: s,
          onResultUpdated: (updated) {
            final next = _record.copyWith(result: updated);
            setState(() => _record = next);
            widget.store.saveScan(next);
          },
        ),
      ),
    );
  }

  void _showMaterialPicker() {
    final eg = EgRenkler.of(context);
    final s = AppStrings(widget.store.settings.language);
    showModalBottomSheet<MaterialDensity>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(EgBosluk.x4),
          children: [
            Text(
              s.materialPickerTitle,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: eg.text,
              ),
            ),
            const SizedBox(height: EgBosluk.x3),
            ...widget.store.allMaterials.map(
              (m) => ListTile(
                title: Text(s.isTr ? m.nameTr : m.nameEn),
                subtitle: Text(m.category.displayNameTr),
                trailing: Text(
                  '${m.densityTonPerM3.toStringAsFixed(2)} t/m³',
                  style: TextStyle(
                    color: eg.accentText,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                onTap: () => Navigator.of(context).pop(m),
              ),
            ),
          ],
        ),
      ),
    ).then((picked) {
      if (picked == null || !mounted) return;
      final next = _record.copyWith(material: picked);
      setState(() => _record = next);
      widget.store.saveScan(next);
    });
  }

  void _confirmDelete(AppStrings s, EgRenkler eg) {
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
              widget.store.deleteScan(_record.id);
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: Text(s.delete),
          ),
        ],
      ),
    );
  }

  void _renameScan(AppStrings s) {
    showDialog<void>(
      context: context,
      builder: (_) => _ResultRenameDialog(
        title: s.rename,
        labelText: s.scanName,
        initialValue: _record.title,
        cancelLabel: s.cancel,
        saveLabel: s.save,
        onSave: (nextTitle) {
          final next = _record.copyWith(title: nextTitle);
          if (mounted) {
            setState(() => _record = next);
          }
          widget.store.saveScan(next);
        },
      ),
    );
  }

  Widget _previewOverlayTag(String text, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: Colors.white),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeometryMetadataStrip({
    required EgRenkler eg,
    required AppStrings s,
    required VolumeResult result,
    required bool hasLiveMesh,
    required bool isSmallObj,
  }) {
    final List<(String, String)> items;
    if (hasLiveMesh) {
      final mesh = _record.liveMesh!;
      final areaCm2 = mesh.computeSurfaceAreaM2() * 1e4;
      items = [
        (s.surfaceAreaLabel, '${areaCm2.toStringAsFixed(0)} cm²'),
        ('${mesh.triangleCount}', s.trianglesUnit),
        ('${mesh.capturedFrames} ${s.framesUnit}', '%${mesh.coveragePercent.toStringAsFixed(0)}'),
      ];
    } else {
      final gridMm = (result.gridResolutionMeters * 1000).round();
      final footprintText = isSmallObj
          ? '${(result.footprintAreaM2 * 1e4).toStringAsFixed(0)} cm²'
          : '${result.footprintAreaM2.toStringAsFixed(1)} m²';
      items = [
        (s.footprintLabel, footprintText),
        (s.gridStepLabel, gridMm < 100 ? '$gridMm mm' : '${(gridMm / 10).toStringAsFixed(0)} cm'),
        (s.groundRmseLabel, '${result.groundPlane.rmseCm.toStringAsFixed(2)} cm'),
      ];
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x3,
        vertical: EgBosluk.x2 + 2,
      ),
      decoration: BoxDecoration(
        color: eg.surface,
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: eg.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Container(width: 1, height: 26, color: eg.border),
            Expanded(
              child: Column(
                children: [
                  Text(
                    items[i].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: eg.muted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    items[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: eg.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _badge(String text, Color color, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EgBosluk.x2,
        vertical: EgBosluk.x1,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(EgYaricap.kucuk),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: EgBosluk.x1),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultRenameDialog extends StatefulWidget {
  final String title;
  final String labelText;
  final String initialValue;
  final String cancelLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;

  const _ResultRenameDialog({
    required this.title,
    required this.labelText,
    required this.initialValue,
    required this.cancelLabel,
    required this.saveLabel,
    required this.onSave,
  });

  @override
  State<_ResultRenameDialog> createState() => _ResultRenameDialogState();
}

class _ResultRenameDialogState extends State<_ResultRenameDialog> {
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
        autofocus: true,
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
