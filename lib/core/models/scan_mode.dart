/// Desteklenen 7 tarama modu (5 saha yığın/kazı modu + Nesne Tarama + Canlı 3B Tarama).
enum ScanMode {
  openPile,
  againstWall,
  inCorner,
  inBay,
  trenchOrHole,
  smallObject,
  liveScan;

  String get displayNameTr => switch (this) {
        ScanMode.openPile => 'Açık Yığın',
        ScanMode.againstWall => 'Duvara Dayalı',
        ScanMode.inCorner => 'Köşe',
        ScanMode.inBay => 'Bölme / Havuz',
        ScanMode.trenchOrHole => 'Hendek / Çukur',
        ScanMode.smallObject => 'Nesne Tarama',
        ScanMode.liveScan => 'Canlı Tarama',
      };

  String get displayNameEn => switch (this) {
        ScanMode.openPile => 'Open Pile',
        ScanMode.againstWall => 'Against Wall',
        ScanMode.inCorner => 'In Corner',
        ScanMode.inBay => 'In Bay / Bin',
        ScanMode.trenchOrHole => 'Trench / Pit',
        ScanMode.smallObject => 'Object Scan',
        ScanMode.liveScan => 'Live 3D Scan',
      };

  String get badgeLabelTr => switch (this) {
        ScanMode.openPile => 'AÇIK YIĞIN',
        ScanMode.againstWall => 'DUVARA DAYALI',
        ScanMode.inCorner => 'KÖŞE YIĞINI',
        ScanMode.inBay => 'BÖLME / HAVUZ',
        ScanMode.trenchOrHole => 'HENDEK / ÇUKUR',
        ScanMode.smallObject => 'NESNE TARAMA',
        ScanMode.liveScan => 'CANLI 3B TARAMA',
      };

  String get descriptionTr => switch (this) {
        ScanMode.openPile => 'Etrafında 360° tam dönülebilen serbest yığın.',
        ScanMode.againstWall =>
          'Tek dikey duvara yaslı yığın; arka yüz duvara kadar kapatılır.',
        ScanMode.inCorner =>
          'İki dikey duvarın kesiştiği köşedeki yığın; iki yüz kilitlenir.',
        ScanMode.inBay =>
          'Üç duvarlı (arka + 2 yan) depolama bölmesi/havuzu.',
        ScanMode.trenchOrHole =>
          'Zemin kotu altındaki kazı boşluğunu (cut volume) ölçer.',
        ScanMode.smallObject =>
          'Küçük cisimler ve parçalar (5 cm – 1.5 m); santimetre ve litre hassasiyetinde 360° tarama.',
        ScanMode.liveScan =>
          'Gerçek zamanlı 3B modelleme: kameradan canlı kil ve renkli dokulu 3B model oluşturma + anlık hacim hesabı.',
      };

  String get descriptionEn => switch (this) {
        ScanMode.openPile => 'Free-standing pile with full 360° walk-around.',
        ScanMode.againstWall =>
          'Pile resting against one vertical wall; back closed cleanly.',
        ScanMode.inCorner =>
          'Pile inside a two-wall corner; both planes locked.',
        ScanMode.inBay => 'Three-wall storage bay or bunker.',
        ScanMode.trenchOrHole =>
          'Measures excavation cut volume below ground level.',
        ScanMode.smallObject =>
          'Small objects and parts (5 cm – 1.5 m); cm & liter precision 360° capture.',
        ScanMode.liveScan =>
          'Real-time 3D reconstruction: live clay & textured RGB 3D model directly from camera with live volume.',
      };

  /// Tarama öncesi kilitlenmesi gereken dikey duvar sayısı.
  int get requiredWallCount => switch (this) {
        ScanMode.openPile => 0,
        ScanMode.againstWall => 1,
        ScanMode.inCorner => 2,
        ScanMode.inBay => 3,
        ScanMode.trenchOrHole => 0,
        ScanMode.smallObject => 0,
        ScanMode.liveScan => 0,
      };

  bool get isExcavation => this == ScanMode.trenchOrHole;
  bool get isSmallObject => this == ScanMode.smallObject;
  bool get isLiveScan => this == ScanMode.liveScan;

  /// Küçük ölçekli (santimetre / litre) nesne gösterimi kullanan modlar.
  bool get isObjectScale =>
      this == ScanMode.smallObject || this == ScanMode.liveScan;
}

/// Cihaz sensör türü.
enum DepthSensorType {
  lidar,
  arCoreDepth,
  photogrammetryOnly;

  String get displayNameTr => switch (this) {
        DepthSensorType.lidar => 'LiDAR + Fotogrametri',
        DepthSensorType.arCoreDepth => 'ARCore Depth + Fotogrametri',
        DepthSensorType.photogrammetryOnly => 'Yalnızca Fotoğraf (SfM/MVS)',
      };

  bool get hasHardwareDepth => this != DepthSensorType.photogrammetryOnly;
}

/// Tarama kalite kararı (Verdict).
enum ScanVerdict {
  goodScan,
  usableScan,
  insufficientData;

  String get badgeTr => switch (this) {
        ScanVerdict.goodScan => 'İYİ TARAMA',
        ScanVerdict.usableScan => 'KULLANILABİLİR',
        ScanVerdict.insufficientData => 'YETERSİZ VERİ',
      };

  bool get isValidMeasurement => this != ScanVerdict.insufficientData;
}

/// Tarama kaydının işleme durumu.
enum ScanProcessingStatus {
  queuedForLater,
  processing,
  completed,
  failed,
}
