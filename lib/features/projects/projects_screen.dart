import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/math/material_catalog.dart';
import '../../core/models/scan_record.dart';
import '../../core/storage/app_store.dart';
import '../../core/theme/eg_tema.dart';
import '../inspector/scan_result_screen.dart';
import '../reporting/csv_exporter.dart';
import '../reporting/model_3d_exporter.dart';
import '../reporting/pdf_preview_screen.dart';
import '../reporting/pdf_report_generator.dart';

/// Proje / İş Yönetimi Ekranı (Tam CRUD + Doğrudan Uygulama İçi PDF Açma + CSV Paylaşım).
class ProjectsScreen extends StatelessWidget {
  final AppStore store;

  const ProjectsScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final cfg = store.settings;
    final s = AppStrings(cfg.language);
    final projects = store.getAllProjects();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            EgBosluk.x4,
            EgBosluk.x3,
            EgBosluk.x4,
            EgBosluk.x2,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${projects.length} ${s.navProjects.toLowerCase()}',
                style: TextStyle(color: eg.text2, fontSize: 13),
              ),
              OutlinedButton.icon(
                onPressed: () => _showProjectFormDialog(context, s),
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: Text(s.newProject),
              ),
            ],
          ),
        ),
        Expanded(
          child: projects.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(EgBosluk.x6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_open_outlined,
                          size: 40,
                          color: eg.muted,
                        ),
                        const SizedBox(height: EgBosluk.x3),
                        Text(
                          s.emptyProjectsTitle,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: eg.text,
                          ),
                        ),
                        const SizedBox(height: EgBosluk.x2),
                        Text(
                          s.emptyProjectsDesc,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: eg.text2, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    EgBosluk.x4,
                    EgBosluk.x2,
                    EgBosluk.x4,
                    EgBosluk.x12 + EgBosluk.x8,
                  ),
                  itemCount: projects.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: EgBosluk.x3),
                  itemBuilder: (context, idx) {
                    final project = projects[idx];
                    return _buildProjectCard(context, project, eg, s);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildProjectCard(
    BuildContext context,
    ProjectJob project,
    EgRenkler eg,
    AppStrings s,
  ) {
    final cfg = store.settings;
    final scans = store.getScansByProject(project.id);
    final totalVolM3 =
        scans.fold<double>(0.0, (sum, item) => sum + item.primaryVolumeM3);
    final totalTonsMetric =
        scans.fold<double>(0.0, (sum, item) => sum + item.estimatedMetricTons);

    final dispVol = MaterialCatalogService.convertVolumeFromM3(
      totalVolM3,
      cfg.volumeUnit,
    );
    final dispWeight = MaterialCatalogService.convertWeightFromMetricTons(
      totalTonsMetric,
      cfg.weightUnit,
    );

    final allObjectScale =
        scans.isNotEmpty && scans.every((sc) => sc.mode.isObjectScale);
    final volSummaryText = allObjectScale && totalVolM3 < 0.1
        ? '${(totalVolM3 * 1000.0).toStringAsFixed(2)} L'
        : '${dispVol.toStringAsFixed(1)} ${cfg.volumeUnit.symbol}';
    final weightSummaryText = allObjectScale && totalTonsMetric < 0.1
        ? '${(totalTonsMetric * 1000.0).toStringAsFixed(1)} kg'
        : '${dispWeight.toStringAsFixed(1)} ${cfg.weightUnit.symbol}';

    final hasSavedPdf = project.lastPdfPath != null &&
        File(project.lastPdfPath!).existsSync();

    return Container(
      decoration: BoxDecoration(
        color: eg.surface,
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: eg.border, width: 1),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(EgBosluk.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              project.name,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: eg.text,
                              ),
                            ),
                            const SizedBox(height: EgBosluk.x1),
                            Text(
                              '${project.clientName}${project.siteLocation.isNotEmpty ? " · ${project.siteLocation}" : ""}',
                              style: TextStyle(color: eg.text2, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: Icon(Icons.more_vert, color: eg.muted),
                        onSelected: (action) {
                          if (action == 'edit') {
                            _showProjectFormDialog(
                              context,
                              s,
                              existing: project,
                            );
                          } else if (action == 'delete') {
                            _confirmDeleteProject(
                              context,
                              project,
                              scans.length,
                              s,
                              eg,
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'edit', child: Text(s.edit)),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              s.delete,
                              style: TextStyle(color: eg.danger),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (project.notes.isNotEmpty) ...[
                    const SizedBox(height: EgBosluk.x2),
                    Text(
                      project.notes,
                      style: TextStyle(color: eg.muted, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: EgBosluk.x3),
                  Row(
                    children: [
                      Text(
                        volSummaryText,
                        style: TextStyle(
                          color: eg.accentText,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: EgBosluk.x3),
                      Text(
                        weightSummaryText,
                        style: TextStyle(
                          color: eg.text2,
                          fontSize: 13,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${scans.length} tarama',
                        style: TextStyle(color: eg.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
  
            // Oluşturulmuş proje PDF'i varsa tek dokunuşla uygulama içinde aç
            if (hasSavedPdf) ...[
              Divider(color: eg.border, height: 1),
              InkWell(
                onTap: () => _openSavedProjectPdf(context, project),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: EgBosluk.x4,
                    vertical: EgBosluk.x3,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 18,
                        color: eg.accentText,
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.openProjectPdf,
                              style: TextStyle(
                                color: eg.accentText,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            if (project.lastPdfGeneratedAt != null)
                              Text(
                                DateFormat('dd.MM.yyyy HH:mm')
                                    .format(project.lastPdfGeneratedAt!),
                                style: TextStyle(
                                  color: eg.muted,
                                  fontSize: 11.5,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(Icons.open_in_new, size: 16, color: eg.accentText),
                    ],
                  ),
                ),
              ),
            ],
  
            // Proje içindeki taramalar
            if (scans.isNotEmpty) ...[
              Divider(color: eg.border, height: 1),
              ...scans.map(
                (scan) => ListTile(
                  dense: true,
                  title: Text(
                    scan.title,
                    style: TextStyle(color: eg.text, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    '${scan.mode.displayNameTr} · ${DateFormat('dd.MM.yyyy HH:mm').format(scan.capturedAt)}',
                    style: TextStyle(color: eg.muted, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        scan.mode.isObjectScale
                            ? '${(scan.primaryVolumeM3 * 1000).toStringAsFixed(1)} L'
                            : '${MaterialCatalogService.convertVolumeFromM3(scan.primaryVolumeM3, cfg.volumeUnit).toStringAsFixed(1)} ${cfg.volumeUnit.symbol}',
                        style: TextStyle(
                          color: eg.accentText,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: eg.muted,
                        ),
                        onPressed: () => store.deleteScan(scan.id),
                      ),
                    ],
                  ),
                  onTap: scan.result == null
                      ? null
                      : () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ScanResultScreen(
                                record: scan,
                                store: store,
                              ),
                            ),
                          );
                        },
                ),
              ),
            ],
  
            Divider(color: eg.border, height: 1),
            Padding(
              padding: const EdgeInsets.all(EgBosluk.x3),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: scans.isEmpty
                          ? null
                          : () => _exportAndShareCsv(context, project, scans),
                      icon: const Icon(Icons.table_chart_outlined, size: 16),
                      label: Text(s.exportCsv),
                    ),
                  ),
                  const SizedBox(width: EgBosluk.x2),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: scans.isEmpty
                          ? null
                          : () => _generateAndOpenProjectPdf(
                                context,
                                project,
                                scans,
                              ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: Text(s.exportProjectPdf),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportAndShareCsv(
    BuildContext context,
    ProjectJob project,
    List<ScanRecord> scans,
  ) async {
    try {
      final csvData = CsvProjectExporter.exportProjectCsv(
        project: project,
        scans: scans,
      );
      final docs = await getApplicationDocumentsDirectory();
      final exportDir = Directory(p.join(docs.path, 'exports'));
      if (!await exportDir.exists()) {
        await exportDir.create(recursive: true);
      }
      final safeName = Model3DExporter.sanitizeFilename(project.name);
      final csvPath = p.join(exportDir.path, '3DTARA_$safeName.csv');
      await File(csvPath).writeAsString(csvData, flush: true);

      await Share.shareXFiles(
        [XFile(csvPath, mimeType: 'text/csv')],
        subject: '3DTARA CSV — ${project.name}',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV dışa aktarılamadı: $e')),
      );
    }
  }

  Future<void> _generateAndOpenProjectPdf(
    BuildContext context,
    ProjectJob project,
    List<ScanRecord> scans,
  ) async {
    try {
      final bytes = await PdfReportGenerator.generateProjectSummaryReport(
        project: project,
        scans: scans,
      );
      final docs = await getApplicationDocumentsDirectory();
      final reportsDir = Directory(p.join(docs.path, 'reports'));
      if (!await reportsDir.exists()) {
        await reportsDir.create(recursive: true);
      }
      final safeName = Model3DExporter.sanitizeFilename(project.name);
      final fileName = '3DTARA_Proje_${safeName}_${project.id}.pdf';
      final filePath = p.join(reportsDir.path, fileName);
      await File(filePath).writeAsBytes(bytes, flush: true);

      store.saveProject(
        project.copyWith(
          lastPdfPath: filePath,
          lastPdfGeneratedAt: DateTime.now(),
        ),
      );

      if (!context.mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(
            title: '${project.name} — Proje PDF',
            fileName: fileName,
            pdfBytes: bytes,
            savedFilePath: filePath,
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Proje PDF oluşturulamadı: $e')),
      );
    }
  }

  void _openSavedProjectPdf(BuildContext context, ProjectJob project) {
    final path = project.lastPdfPath;
    if (path == null || !File(path).existsSync()) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          title: '${project.name} — Proje PDF',
          fileName: p.basename(path),
          savedFilePath: path,
        ),
      ),
    );
  }

  void _showProjectFormDialog(
    BuildContext context,
    AppStrings s, {
    ProjectJob? existing,
  }) {
    showDialog<void>(
      context: context,
      builder: (_) => _ProjectEditorDialog(
        store: store,
        strings: s,
        existing: existing,
      ),
    );
  }

  void _confirmDeleteProject(
    BuildContext context,
    ProjectJob project,
    int scanCount,
    AppStrings s,
    EgRenkler eg,
  ) {
    var deleteScansToo = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.deleteProject),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"${project.name}" projesini silmek istediğinize emin misiniz?',
              ),
              if (scanCount > 0) ...[
                const SizedBox(height: EgBosluk.x3),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteScansToo,
                  activeColor: eg.dangerFill,
                  onChanged: (v) =>
                      setDialogState(() => deleteScansToo = v ?? false),
                  title: Text(
                    'Bu projeye bağlı $scanCount taramayı da sil',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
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
                store.deleteProject(
                  project.id,
                  deleteAssociatedScans: deleteScansToo,
                );
                Navigator.of(ctx).pop();
              },
              child: Text(s.delete),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProjectEditorDialog extends StatefulWidget {
  final AppStore store;
  final AppStrings strings;
  final ProjectJob? existing;

  const _ProjectEditorDialog({
    required this.store,
    required this.strings,
    this.existing,
  });

  @override
  State<_ProjectEditorDialog> createState() => _ProjectEditorDialogState();
}

class _ProjectEditorDialogState extends State<_ProjectEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _clientCtrl;
  late final TextEditingController _locCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _clientCtrl = TextEditingController(text: widget.existing?.clientName ?? '');
    _locCtrl = TextEditingController(text: widget.existing?.siteLocation ?? '');
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _clientCtrl.dispose();
    _locCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final existing = widget.existing;
    return AlertDialog(
      title: Text(existing == null ? s.newProject : s.editProject),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: s.projectName),
            ),
            const SizedBox(height: EgBosluk.x3),
            TextField(
              controller: _clientCtrl,
              decoration: InputDecoration(labelText: s.clientName),
            ),
            const SizedBox(height: EgBosluk.x3),
            TextField(
              controller: _locCtrl,
              decoration: InputDecoration(labelText: s.siteLocation),
            ),
            const SizedBox(height: EgBosluk.x3),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(labelText: s.notes),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        ElevatedButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            if (existing == null) {
              widget.store.saveProject(
                ProjectJob(
                  id: 'proj_${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  clientName: _clientCtrl.text.trim().isEmpty
                      ? 'Genel'
                      : _clientCtrl.text.trim(),
                  siteLocation: _locCtrl.text.trim(),
                  createdAt: DateTime.now(),
                  notes: _notesCtrl.text.trim(),
                ),
              );
            } else {
              widget.store.saveProject(
                existing.copyWith(
                  name: name,
                  clientName: _clientCtrl.text.trim(),
                  siteLocation: _locCtrl.text.trim(),
                  notes: _notesCtrl.text.trim(),
                ),
              );
            }
            Navigator.of(context).pop();
          },
          child: Text(s.save),
        ),
      ],
    );
  }
}
