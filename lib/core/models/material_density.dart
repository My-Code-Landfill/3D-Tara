/// Malzeme kategorisi.
enum MaterialCategory {
  aggregates,
  sandAndSoil,
  organicAndGreenWaste,
  custom;

  String get displayNameTr => switch (this) {
        MaterialCategory.aggregates => 'Agregalar',
        MaterialCategory.sandAndSoil => 'Kum ve Toprak',
        MaterialCategory.organicAndGreenWaste => 'Organik / Yeşil Atık',
        MaterialCategory.custom => 'Özel Tedarikçi Malzemesi',
      };
}

/// Dökme malzeme yoğunluk modeli (gevşek yığın yoğunluğu, t/m³).
class MaterialDensity {
  final String id;
  final String nameTr;
  final String nameEn;
  final MaterialCategory category;

  /// Gevşek yığın yoğunluğu (ton / m³).
  final double densityTonPerM3;
  final bool isCustom;
  final String? supplierNote;

  const MaterialDensity({
    required this.id,
    required this.nameTr,
    required this.nameEn,
    required this.category,
    required this.densityTonPerM3,
    this.isCustom = false,
    this.supplierNote,
  });

  MaterialDensity copyWith({
    String? id,
    String? nameTr,
    String? nameEn,
    MaterialCategory? category,
    double? densityTonPerM3,
    bool? isCustom,
    String? supplierNote,
  }) {
    return MaterialDensity(
      id: id ?? this.id,
      nameTr: nameTr ?? this.nameTr,
      nameEn: nameEn ?? this.nameEn,
      category: category ?? this.category,
      densityTonPerM3: densityTonPerM3 ?? this.densityTonPerM3,
      isCustom: isCustom ?? this.isCustom,
      supplierNote: supplierNote ?? this.supplierNote,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameTr': nameTr,
        'nameEn': nameEn,
        'category': category.name,
        'densityTonPerM3': densityTonPerM3,
        'isCustom': isCustom,
        'supplierNote': supplierNote,
      };

  factory MaterialDensity.fromJson(Map<String, dynamic> json) =>
      MaterialDensity(
        id: json['id'] as String,
        nameTr: json['nameTr'] as String,
        nameEn: json['nameEn'] as String,
        category: MaterialCategory.values.byName(json['category'] as String),
        densityTonPerM3: (json['densityTonPerM3'] as num).toDouble(),
        isCustom: json['isCustom'] as bool? ?? false,
        supplierNote: json['supplierNote'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MaterialDensity &&
          id == other.id &&
          (densityTonPerM3 - other.densityTonPerM3).abs() < 1e-9;

  @override
  int get hashCode => Object.hash(id, densityTonPerM3);
}
