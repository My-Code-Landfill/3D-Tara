import '../models/material_density.dart';

/// Desteklenen hacim birimleri.
enum VolumeUnit {
  cubicMeters,
  cubicYards,
  cubicFeet;

  String get symbol => switch (this) {
        VolumeUnit.cubicMeters => 'm³',
        VolumeUnit.cubicYards => 'yd³',
        VolumeUnit.cubicFeet => 'ft³',
      };
}

/// Desteklenen ağırlık birimleri.
enum WeightUnit {
  metricTons,
  usShortTons,
  kilograms;

  String get symbol => switch (this) {
        WeightUnit.metricTons => 't',
        WeightUnit.usShortTons => 'US ton',
        WeightUnit.kilograms => 'kg',
      };
}

/// 16 yerleşik dökme malzeme yoğunluk kütüphanesi + özel tedarikçi yoğunlukları
/// ve mühendislik birim dönüştürücü servisi.
class MaterialCatalogService {
  static const double cubicYardsPerCubicMeter = 1.30795;
  static const double cubicFeetPerCubicMeter = 35.3147;
  static const double usShortTonsPerMetricTon = 1.10231;
  static const double kgPerMetricTon = 1000.0;

  /// Yerleşik 16 hazır malzeme (gevşek yığın yoğunluğu, t/m³).
  static const List<MaterialDensity> builtInMaterials = [
    // --- Agregalar (7) ---
    MaterialDensity(
      id: 'road_base',
      nameTr: 'Kırmataş / Temel Malzemesi',
      nameEn: 'Crushed Stone / Road Base',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.60,
    ),
    MaterialDensity(
      id: 'crusher_fines',
      nameTr: 'Taş Tozu / Konkasör İncesi',
      nameEn: 'Crusher Fines / Quarry Dust',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.70,
    ),
    MaterialDensity(
      id: 'river_gravel',
      nameTr: 'Dere Çakılı',
      nameEn: 'River Gravel',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.60,
    ),
    MaterialDensity(
      id: 'rail_ballast',
      nameTr: 'Demiryolu Balastı',
      nameEn: 'Railway Ballast',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.55,
    ),
    MaterialDensity(
      id: 'recycled_concrete',
      nameTr: 'Geri Dönüşüm Kırma Beton',
      nameEn: 'Recycled Crushed Concrete',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.45,
    ),
    MaterialDensity(
      id: 'rap_asphalt',
      nameTr: 'Kazınmış Asfalt / RAP',
      nameEn: 'Reclaimed Asphalt Pavement (RAP)',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.55,
    ),
    MaterialDensity(
      id: 'decorative_gravel',
      nameTr: 'Dekoratif Çakıl',
      nameEn: 'Decorative Gravel',
      category: MaterialCategory.aggregates,
      densityTonPerM3: 1.55,
    ),

    // --- Kum ve Toprak (6) ---
    MaterialDensity(
      id: 'dry_sand',
      nameTr: 'Kuru Kum',
      nameEn: 'Dry Sand',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.50,
    ),
    MaterialDensity(
      id: 'wet_sand',
      nameTr: 'Nemli / Islak Kum',
      nameEn: 'Damp / Wet Sand',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.80,
    ),
    MaterialDensity(
      id: 'topsoil',
      nameTr: 'Bitkisel Üst Toprak',
      nameEn: 'Topsoil',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.30,
    ),
    MaterialDensity(
      id: 'fill_dirt',
      nameTr: 'Dolgu Toprağı',
      nameEn: 'Fill Dirt',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.60,
    ),
    MaterialDensity(
      id: 'clay',
      nameTr: 'Kil',
      nameEn: 'Clay',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.70,
    ),
    MaterialDensity(
      id: 'garden_mix',
      nameTr: 'Bahçe / Peyzaj Karışımı',
      nameEn: 'Garden / Landscape Mix',
      category: MaterialCategory.sandAndSoil,
      densityTonPerM3: 1.00,
    ),

    // --- Organik / Yeşil Atık (3) ---
    MaterialDensity(
      id: 'woodchip_mulch',
      nameTr: 'Odun Yonga Malç',
      nameEn: 'Woodchip Mulch',
      category: MaterialCategory.organicAndGreenWaste,
      densityTonPerM3: 0.30,
    ),
    MaterialDensity(
      id: 'bark_mulch',
      nameTr: 'Ağaç Kabuğu Malç',
      nameEn: 'Bark Mulch',
      category: MaterialCategory.organicAndGreenWaste,
      densityTonPerM3: 0.40,
    ),
    MaterialDensity(
      id: 'screened_compost',
      nameTr: 'Elenmiş Kompost',
      nameEn: 'Screened Compost',
      category: MaterialCategory.organicAndGreenWaste,
      densityTonPerM3: 0.70,
    ),
  ];

  final List<MaterialDensity> _customMaterials = [];

  List<MaterialDensity> get allMaterials =>
      List.unmodifiable([...builtInMaterials, ..._customMaterials]);

  List<MaterialDensity> get customMaterials =>
      List.unmodifiable(_customMaterials);

  MaterialDensity findById(String id) {
    return allMaterials.firstWhere(
      (m) => m.id == id,
      orElse: () => builtInMaterials.first,
    );
  }

  /// Özel tedarikçi yoğunluğu ekler (t/m³ > 0 zorunludur).
  MaterialDensity addCustomMaterial({
    required String nameTr,
    required double densityTonPerM3,
    String? supplierNote,
  }) {
    if (nameTr.trim().isEmpty) {
      throw ArgumentError('Malzeme adı boş olamaz.');
    }
    if (!densityTonPerM3.isFinite ||
        densityTonPerM3 <= 0.0 ||
        densityTonPerM3 > 25.0) {
      throw ArgumentError(
        'Yoğunluk 0 ile 25 t/m³ arasında olmalıdır (gelen: $densityTonPerM3).',
      );
    }

    final custom = MaterialDensity(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      nameTr: nameTr.trim(),
      nameEn: nameTr.trim(),
      category: MaterialCategory.custom,
      densityTonPerM3: densityTonPerM3,
      isCustom: true,
      supplierNote: supplierNote,
    );
    _customMaterials.add(custom);
    return custom;
  }

  /// Hacmi m³ cinsinden hedef birime dönüştürür.
  static double convertVolumeFromM3(double volumeM3, VolumeUnit targetUnit) {
    return switch (targetUnit) {
      VolumeUnit.cubicMeters => volumeM3,
      VolumeUnit.cubicYards => volumeM3 * cubicYardsPerCubicMeter,
      VolumeUnit.cubicFeet => volumeM3 * cubicFeetPerCubicMeter,
    };
  }

  /// Tonaj hesabı: W_ton = V_m3 * ρ_(t/m³), ardından hedef ağırlık birimine çevrim.
  static double calculateWeight({
    required double volumeM3,
    required double densityTonPerM3,
    WeightUnit targetUnit = WeightUnit.metricTons,
  }) {
    final metricTons = volumeM3 * densityTonPerM3;
    return convertWeightFromMetricTons(metricTons, targetUnit);
  }

  static double convertWeightFromMetricTons(
    double metricTons,
    WeightUnit targetUnit,
  ) {
    return switch (targetUnit) {
      WeightUnit.metricTons => metricTons,
      WeightUnit.usShortTons => metricTons * usShortTonsPerMetricTon,
      WeightUnit.kilograms => metricTons * kgPerMetricTon,
    };
  }
}
