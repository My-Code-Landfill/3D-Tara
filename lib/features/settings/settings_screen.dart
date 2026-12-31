import 'package:flutter/material.dart';

import '../../core/config/app_settings.dart';
import '../../core/config/app_version.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/math/material_catalog.dart';
import '../../core/models/material_density.dart';
import '../../core/storage/app_store.dart';
import '../../core/theme/eg_tema.dart';

/// 3DTARA Ayarlar Ekranı (EG Tasarım Sistemi: Obsidyen-Kehribar Koyu & Açık Tema).
class SettingsScreen extends StatelessWidget {
  final AppStore store;

  const SettingsScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final cfg = store.settings;
    final s = AppStrings(cfg.language);
    final customMaterials = store.getCustomMaterials();
    final defaultMat = store.findMaterialById(cfg.defaultMaterialId);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        EgBosluk.x4,
        EgBosluk.x4,
        EgBosluk.x4,
        EgBosluk.x12 + EgBosluk.x8,
      ),
      children: [
        // 1. Görünüm ve dil
        _sectionHeader(s.settingsAppearance, eg),
        _panel(
          eg,
          children: [
            _rowTitle(s.settingsTheme, eg),
            const SizedBox(height: EgBosluk.x2),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: ThemeMode.dark, label: Text(s.themeDark)),
                ButtonSegment(value: ThemeMode.light, label: Text(s.themeLight)),
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(s.themeSystem),
                ),
              ],
              selected: {cfg.themeMode},
              onSelectionChanged: (sel) =>
                  store.updateSettings(cfg.copyWith(themeMode: sel.first)),
            ),
            const SizedBox(height: EgBosluk.x4),
            Divider(color: eg.border, height: 1),
            const SizedBox(height: EgBosluk.x4),
            _rowTitle(s.settingsPalette, eg),
            const SizedBox(height: EgBosluk.x2),
            ...EgPaletteId.values.map(
              (palette) => Padding(
                padding: const EdgeInsets.only(bottom: EgBosluk.x2),
                child: _paletteOptionCard(
                  palette: palette,
                  selected: cfg.paletteId == palette,
                  eg: eg,
                  isTr: s.isTr,
                  onTap: () => store.updateSettings(
                    cfg.copyWith(paletteId: palette),
                  ),
                ),
              ),
            ),
            const SizedBox(height: EgBosluk.x2),
            Divider(color: eg.border, height: 1),
            const SizedBox(height: EgBosluk.x4),
            _rowTitle(s.settingsLanguage, eg),
            const SizedBox(height: EgBosluk.x2),
            SegmentedButton<AppLanguage>(
              showSelectedIcon: false,
              segments: AppLanguage.values
                  .map(
                    (l) => ButtonSegment(value: l, label: Text(l.displayName)),
                  )
                  .toList(),
              selected: {cfg.language},
              onSelectionChanged: (sel) =>
                  store.updateSettings(cfg.copyWith(language: sel.first)),
            ),
          ],
        ),
        const SizedBox(height: EgBosluk.x6),

        // 2. Ölçüm birimleri
        _sectionHeader(s.settingsUnits, eg),
        _panel(
          eg,
          children: [
            _rowTitle(s.settingsVolumeUnit, eg),
            const SizedBox(height: EgBosluk.x2),
            SegmentedButton<VolumeUnit>(
              showSelectedIcon: false,
              segments: VolumeUnit.values
                  .map((u) => ButtonSegment(value: u, label: Text(u.symbol)))
                  .toList(),
              selected: {cfg.volumeUnit},
              onSelectionChanged: (sel) =>
                  store.updateSettings(cfg.copyWith(volumeUnit: sel.first)),
            ),
            const SizedBox(height: EgBosluk.x4),
            Divider(color: eg.border, height: 1),
            const SizedBox(height: EgBosluk.x4),
            _rowTitle(s.settingsWeightUnit, eg),
            const SizedBox(height: EgBosluk.x2),
            SegmentedButton<WeightUnit>(
              showSelectedIcon: false,
              segments: WeightUnit.values
                  .map((u) => ButtonSegment(value: u, label: Text(u.symbol)))
                  .toList(),
              selected: {cfg.weightUnit},
              onSelectionChanged: (sel) =>
                  store.updateSettings(cfg.copyWith(weightUnit: sel.first)),
            ),
          ],
        ),
        const SizedBox(height: EgBosluk.x6),

        // 3. Haritacılık ve DSM motoru
        _sectionHeader(s.settingsSurvey, eg),
        _panel(
          eg,
          children: [
            _rowTitle(s.settingsGridStep, eg),
            const SizedBox(height: EgBosluk.x2),
            SegmentedButton<double>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 0.05,
                  label: Text(
                    s.dsmHighLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment(
                  value: 0.10,
                  label: Text(
                    s.dsmStandardLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: {cfg.dsmResolutionMeters},
              onSelectionChanged: (sel) => store.updateSettings(
                cfg.copyWith(dsmResolutionMeters: sel.first),
              ),
            ),
            const SizedBox(height: EgBosluk.x4),
            Divider(color: eg.border, height: 1),
            const SizedBox(height: EgBosluk.x4),
            _rowTitle(s.settingsContourInterval, eg),
            const SizedBox(height: EgBosluk.x2),
            Wrap(
              spacing: EgBosluk.x2,
              runSpacing: EgBosluk.x2,
              children: [
                _choiceChip(
                  label: s.isTr ? 'Otomatik' : 'Auto',
                  selected: cfg.defaultContourIntervalMeters == null,
                  eg: eg,
                  onTap: () => store.updateSettings(
                    cfg.copyWith(defaultContourIntervalMeters: () => null),
                  ),
                ),
                for (final v in [0.25, 0.50, 1.0])
                  _choiceChip(
                    label: '${v.toStringAsFixed(2)} m',
                    selected: cfg.defaultContourIntervalMeters == v,
                    eg: eg,
                    onTap: () => store.updateSettings(
                      cfg.copyWith(defaultContourIntervalMeters: () => v),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: EgBosluk.x4),
            Divider(color: eg.border, height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.settingsDefaultMaterial),
              subtitle: Text(
                '${defaultMat.nameTr} · ${defaultMat.densityTonPerM3.toStringAsFixed(2)} t/m³',
                style: TextStyle(color: eg.text2, fontSize: 13),
              ),
              trailing: Icon(Icons.chevron_right, color: eg.muted),
              onTap: () => _pickDefaultMaterial(context, cfg),
            ),
            Divider(color: eg.border, height: 1),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.settingsKeepAwake),
              value: cfg.keepScreenAwake,
              activeColor: eg.accent,
              onChanged: (v) =>
                  store.updateSettings(cfg.copyWith(keepScreenAwake: v)),
            ),
          ],
        ),
        const SizedBox(height: EgBosluk.x6),

        // 4. Özel tedarikçi malzemeleri
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _sectionHeader(s.settingsCustomMaterials, eg),
            TextButton.icon(
              onPressed: () => _showAddCustomMaterialDialog(context, s),
              icon: const Icon(Icons.add, size: 18),
              label: Text(s.addCustomMaterial),
            ),
          ],
        ),
        _panel(
          eg,
          children: [
            if (customMaterials.isEmpty)
              Text(
                s.isTr
                    ? 'Henüz özel tedarikçi malzemesi eklenmedi. 16 yerleşik malzeme kullanıma hazırdır.'
                    : 'No custom supplier materials added yet. 16 built-in materials are ready.',
                style: TextStyle(color: eg.text2, fontSize: 13),
              )
            else
              ...customMaterials.map(
                (m) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.nameTr),
                  subtitle: Text(
                    '${m.densityTonPerM3.toStringAsFixed(2)} t/m³${m.supplierNote != null && m.supplierNote!.isNotEmpty ? " · ${m.supplierNote}" : ""}',
                    style: TextStyle(color: eg.text2, fontSize: 12.5),
                  ),
                  trailing: IconButton(
                    icon: Icon(Icons.delete_outline, color: eg.danger),
                    onPressed: () => store.deleteCustomMaterial(m.id),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: EgBosluk.x6),

        // 5. Rapor imza varsayılanları
        _sectionHeader(s.settingsReportDefaults, eg),
        _panel(
          eg,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.scannedByLabel),
              subtitle: Text(
                cfg.defaultScannedBy.isEmpty ? '—' : cfg.defaultScannedBy,
                style: TextStyle(color: eg.text2),
              ),
              trailing: Icon(Icons.edit_outlined, size: 18, color: eg.muted),
              onTap: () => _editSignatureField(
                context: context,
                title: s.scannedByLabel,
                initial: cfg.defaultScannedBy,
                s: s,
                onSave: (val) =>
                    store.updateSettings(cfg.copyWith(defaultScannedBy: val)),
              ),
            ),
            Divider(color: eg.border, height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.checkedByLabel),
              subtitle: Text(
                cfg.defaultCheckedBy.isEmpty ? '—' : cfg.defaultCheckedBy,
                style: TextStyle(color: eg.text2),
              ),
              trailing: Icon(Icons.edit_outlined, size: 18, color: eg.muted),
              onTap: () => _editSignatureField(
                context: context,
                title: s.checkedByLabel,
                initial: cfg.defaultCheckedBy,
                s: s,
                onSave: (val) =>
                    store.updateSettings(cfg.copyWith(defaultCheckedBy: val)),
              ),
            ),
          ],
        ),
        const SizedBox(height: EgBosluk.x6),

        // 6. Yerel depolama ve sürüm
        _sectionHeader(s.settingsStorage, eg),
        _panel(
          eg,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(
                      Icons.view_in_ar_outlined,
                      size: 32,
                      color: eg.accent,
                    ),
                  ),
                ),
                const SizedBox(width: EgBosluk.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '3DTARA ${AppVersion.displayTag}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: eg.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        '${store.getAllScans().length} tarama · ${store.getAllProjects().length} proje',
                        style: TextStyle(
                          color: eg.text2,
                          fontSize: 13,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: EgBosluk.x3),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: eg.danger,
                side: BorderSide(color: eg.danger.withValues(alpha: 0.7)),
              ),
              onPressed: (store.getAllScans().isEmpty &&
                      store.getAllProjects().isEmpty)
                  ? null
                  : () => _confirmClearAll(context, s, eg),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: Text(s.clearAllData),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sectionHeader(String title, EgRenkler eg) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EgBosluk.x2),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: eg.text2,
        ),
      ),
    );
  }

  Widget _rowTitle(String title, EgRenkler eg) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: eg.text,
      ),
    );
  }

  Widget _panel(EgRenkler eg, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(EgBosluk.x4),
      decoration: BoxDecoration(
        color: eg.surface,
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(color: eg.border, width: 1),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  Widget _paletteOptionCard({
    required EgPaletteId palette,
    required bool selected,
    required EgRenkler eg,
    required bool isTr,
    required VoidCallback onTap,
  }) {
    final darkPreview = palette.colorsFor(Brightness.dark);
    final lightPreview = palette.colorsFor(Brightness.light);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(
          horizontal: EgBosluk.x3,
          vertical: EgBosluk.x2,
        ),
        decoration: BoxDecoration(
          color: selected ? eg.accent.withValues(alpha: 0.12) : eg.field,
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          border: Border.all(
            color: selected ? eg.accent : eg.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isTr ? palette.displayNameTr : palette.displayNameEn,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? eg.accentText : eg.text,
                    ),
                  ),
                  Text(
                    isTr ? palette.subtitleTr : palette.subtitleEn,
                    style: TextStyle(fontSize: 12, color: eg.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: EgBosluk.x2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _colorDot(darkPreview.bg, eg.borderControl),
                const SizedBox(width: 4),
                _colorDot(darkPreview.accent, eg.borderControl),
                const SizedBox(width: 4),
                _colorDot(lightPreview.bg, eg.borderControl),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _colorDot(Color fill, Color border) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: border, width: 1),
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required EgRenkler eg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(EgYaricap.kucuk),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(
          horizontal: EgBosluk.x3,
          vertical: EgBosluk.x2,
        ),
        decoration: BoxDecoration(
          color: selected ? eg.accent.withValues(alpha: 0.16) : eg.field,
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          border: Border.all(
            color: selected ? eg.accent : eg.borderControl,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? eg.accentText : eg.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  void _pickDefaultMaterial(BuildContext context, AppSettings cfg) {
    final eg = EgRenkler.of(context);
    showModalBottomSheet<MaterialDensity>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(EgBosluk.x4),
          children: [
            Text(
              'Varsayılan malzeme seçin',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: eg.text,
              ),
            ),
            const SizedBox(height: EgBosluk.x3),
            ...store.allMaterials.map(
              (m) => ListTile(
                title: Text(m.nameTr),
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
      if (picked != null) {
        store.updateSettings(cfg.copyWith(defaultMaterialId: picked.id));
      }
    });
  }

  void _showAddCustomMaterialDialog(BuildContext context, AppStrings s) {
    showDialog<void>(
      context: context,
      builder: (_) => _AddCustomMaterialDialog(store: store, strings: s),
    );
  }

  void _editSignatureField({
    required BuildContext context,
    required String title,
    required String initial,
    required AppStrings s,
    required ValueChanged<String> onSave,
  }) {
    showDialog<void>(
      context: context,
      builder: (_) => _SignatureFieldDialog(
        title: title,
        initial: initial,
        cancelLabel: s.cancel,
        saveLabel: s.save,
        onSave: onSave,
      ),
    );
  }

  void _confirmClearAll(BuildContext context, AppStrings s, EgRenkler eg) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.clearAllData),
        content: Text(s.clearAllConfirm),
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
              store.clearAllData();
              Navigator.of(ctx).pop();
            },
            child: Text(s.delete),
          ),
        ],
      ),
    );
  }
}

class _AddCustomMaterialDialog extends StatefulWidget {
  final AppStore store;
  final AppStrings strings;

  const _AddCustomMaterialDialog({
    required this.store,
    required this.strings,
  });

  @override
  State<_AddCustomMaterialDialog> createState() =>
      _AddCustomMaterialDialogState();
}

class _AddCustomMaterialDialogState extends State<_AddCustomMaterialDialog> {
  final _nameCtrl = TextEditingController();
  final _densityCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _densityCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(s.addCustomMaterial),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Malzeme adı'),
            ),
            const SizedBox(height: EgBosluk.x3),
            TextField(
              controller: _densityCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Gevşek yoğunluk (t/m³)',
                hintText: '1.65',
              ),
            ),
            const SizedBox(height: EgBosluk.x3),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Tedarikçi notu (isteğe bağlı)',
              ),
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
            final d =
                double.tryParse(_densityCtrl.text.trim().replaceAll(',', '.'));
            if (name.isEmpty ||
                d == null ||
                !d.isFinite ||
                d <= 0 ||
                d > 25) {
              return;
            }
            widget.store.saveCustomMaterial(
              MaterialDensity(
                id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
                nameTr: name,
                nameEn: name,
                category: MaterialCategory.custom,
                densityTonPerM3: d,
                isCustom: true,
                supplierNote: _noteCtrl.text.trim(),
              ),
            );
            Navigator.of(context).pop();
          },
          child: Text(s.save),
        ),
      ],
    );
  }
}

class _SignatureFieldDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String cancelLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;

  const _SignatureFieldDialog({
    required this.title,
    required this.initial,
    required this.cancelLabel,
    required this.saveLabel,
    required this.onSave,
  });

  @override
  State<_SignatureFieldDialog> createState() => _SignatureFieldDialogState();
}

class _SignatureFieldDialogState extends State<_SignatureFieldDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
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
        decoration: InputDecoration(labelText: widget.title),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        ElevatedButton(
          onPressed: () {
            widget.onSave(_ctrl.text.trim());
            Navigator.of(context).pop();
          },
          child: Text(widget.saveLabel),
        ),
      ],
    );
  }
}
