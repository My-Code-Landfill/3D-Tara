import 'package:flutter/material.dart';

import '../math/material_catalog.dart';
import '../theme/eg_tema.dart';

/// Desteklenen uygulama dilleri.
enum AppLanguage {
  tr,
  en;

  String get displayName => switch (this) {
        AppLanguage.tr => 'Türkçe',
        AppLanguage.en => 'English',
      };
}

/// Uygulama ayarları modeli (SharedPreferences ile cihazda kalıcı saklanır).
class AppSettings {
  final ThemeMode themeMode;
  final EgPaletteId paletteId;
  final AppLanguage language;
  final VolumeUnit volumeUnit;
  final WeightUnit weightUnit;

  /// DSM ızgara çözünürlüğü (0.05 m veya 0.10 m).
  final double dsmResolutionMeters;

  /// Eşyükselti aralığı (null = Otomatik, veya 0.25 / 0.50 / 1.0).
  final double? defaultContourIntervalMeters;

  /// Varsayılan malzeme kimliği.
  final String defaultMaterialId;

  /// İşleme sırasında ekranı açık tut (wakelock).
  final bool keepScreenAwake;

  /// PDF raporu varsayılan imza alanları.
  final String defaultScannedBy;
  final String defaultCheckedBy;

  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.paletteId = EgPaletteId.obsidyenKehribar,
    this.language = AppLanguage.tr,
    this.volumeUnit = VolumeUnit.cubicMeters,
    this.weightUnit = WeightUnit.metricTons,
    this.dsmResolutionMeters = 0.10,
    this.defaultContourIntervalMeters,
    this.defaultMaterialId = 'road_base',
    this.keepScreenAwake = true,
    this.defaultScannedBy = '',
    this.defaultCheckedBy = '',
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    EgPaletteId? paletteId,
    AppLanguage? language,
    VolumeUnit? volumeUnit,
    WeightUnit? weightUnit,
    double? dsmResolutionMeters,
    double? Function()? defaultContourIntervalMeters,
    String? defaultMaterialId,
    bool? keepScreenAwake,
    String? defaultScannedBy,
    String? defaultCheckedBy,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      paletteId: paletteId ?? this.paletteId,
      language: language ?? this.language,
      volumeUnit: volumeUnit ?? this.volumeUnit,
      weightUnit: weightUnit ?? this.weightUnit,
      dsmResolutionMeters: dsmResolutionMeters ?? this.dsmResolutionMeters,
      defaultContourIntervalMeters: defaultContourIntervalMeters != null
          ? defaultContourIntervalMeters()
          : this.defaultContourIntervalMeters,
      defaultMaterialId: defaultMaterialId ?? this.defaultMaterialId,
      keepScreenAwake: keepScreenAwake ?? this.keepScreenAwake,
      defaultScannedBy: defaultScannedBy ?? this.defaultScannedBy,
      defaultCheckedBy: defaultCheckedBy ?? this.defaultCheckedBy,
    );
  }
}
