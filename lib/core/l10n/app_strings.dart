import '../config/app_settings.dart';

/// EG tasarım dili kurallarına uygun, sade, nötr, Türkçe cümle düzeni (ünlemsiz, emojisiz)
/// ve İngilizce çoklu dil metinleri.
class AppStrings {
  final AppLanguage lang;

  const AppStrings(this.lang);

  bool get isTr => lang == AppLanguage.tr;

  // Gezinme
  String get navScans => isTr ? 'Taramalar' : 'Scans';
  String get navProjects => isTr ? 'Projeler' : 'Projects';
  String get navSettings => isTr ? 'Ayarlar' : 'Settings';
  String get navAbout => isTr ? 'Hakkında' : 'About';

  // Hakkında
  String get aboutWebsite => isTr ? 'İnternet sitemiz' : 'Our website';
  String get aboutContributors => isTr ? 'Katkıda bulunanlar' : 'Contributors';
  String get aboutRoleMapEngineer =>
      isTr ? 'Harita Mühendisi' : 'Geomatics Engineer';
  String get aboutRoleComputerEngineer =>
      isTr ? 'Bilgisayar Mühendisi' : 'Computer Engineer';
  String get aboutEmail => isTr ? 'E-posta' : 'Email';
  String get aboutProductLine => isTr
      ? '3DTARA bir EG ARGE MÜHENDİSLİK ürünüdür.'
      : '3DTARA is a product of EG ARGE MÜHENDİSLİK.';
  String get aboutOpenFailed =>
      isTr ? 'Bağlantı açılamadı.' : 'Could not open the link.';

  // Dashboard
  String get offlineTag => isTr ? 'Çevrimdışı' : 'Offline';
  String get newScan => isTr ? 'Yeni tarama' : 'New scan';
  String get weeklyScans => isTr ? 'Bu hafta tarama' : 'Scans this week';
  String get weeklyVolume => isTr ? 'Ölçülen hacim' : 'Measured volume';
  String get weeklyTonnage => isTr ? 'Tahmini tonaj' : 'Estimated tonnage';
  String get recentScans => isTr ? 'Son taramalar' : 'Recent scans';
  String get pendingQueueTitle =>
      isTr ? 'İşlenmeyi bekleyen taramalar' : 'Pending processing queue';
  String get emptyScansTitle =>
      isTr ? 'Henüz kayıtlı tarama yok' : 'No scans recorded yet';
  String get emptyScansDesc => isTr
      ? 'İlk yığın veya kazı ölçümünü başlatmak için Yeni tarama düğmesine dokunun. Tüm veriler yalnızca bu cihazda saklanır.'
      : 'Tap New scan to start your first stockpile or excavation measurement. All data stays on this device.';

  // Tarama işlemleri
  String get selectScanMode =>
      isTr ? 'Tarama modu seçin' : 'Select scan mode';
  String get selectProjectOptional =>
      isTr ? 'Proje bağlantısı (isteğe bağlı)' : 'Project assignment (optional)';
  String get noProject => isTr ? 'Projesiz' : 'No project';
  String get scanName => isTr ? 'Tarama adı' : 'Scan title';
  String get delete => isTr ? 'Sil' : 'Delete';
  String get rename => isTr ? 'Yeniden adlandır' : 'Rename';
  String get edit => isTr ? 'Düzenle' : 'Edit';
  String get cancel => isTr ? 'Vazgeç' : 'Cancel';
  String get save => isTr ? 'Kaydet' : 'Save';
  String get processNow => isTr ? 'Şimdi işle' : 'Process now';
  String get deleteScanTitle => isTr ? 'Taramayı sil' : 'Delete scan';
  String get deleteScanConfirm => isTr
      ? 'Bu tarama kaydı ve yerel ölçüm verileri cihazdan kalıcı olarak silinecektir.'
      : 'This scan record and its local measurement data will be permanently deleted.';

  // Projeler
  String get newProject => isTr ? 'Yeni proje' : 'New project';
  String get editProject => isTr ? 'Projeyi düzenle' : 'Edit project';
  String get deleteProject => isTr ? 'Projeyi sil' : 'Delete project';
  String get projectName => isTr ? 'Proje adı' : 'Project name';
  String get clientName => isTr ? 'Müşteri / firma' : 'Client / company';
  String get siteLocation => isTr ? 'Saha konumu' : 'Site location';
  String get notes => isTr ? 'Notlar' : 'Notes';
  String get emptyProjectsTitle =>
      isTr ? 'Henüz proje oluşturulmadı' : 'No projects created yet';
  String get emptyProjectsDesc => isTr
      ? 'Yığın ve kazı taramalarınızı şantiye veya müşteri bazında gruplamak için yeni proje ekleyin.'
      : 'Create a project to group scans by job site or client and export combined reports.';
  String get exportCsv => isTr ? 'CSV dışa aktar' : 'Export CSV';
  String get exportProjectPdf => isTr ? 'Proje PDF' : 'Project PDF';
  String get openProjectPdf => isTr ? 'PDF raporunu aç' : 'Open PDF report';
  String get export3dModel => isTr ? '3D dışa aktar' : 'Export 3D';
  String get shareScanData => isTr ? 'Veriyi paylaş' : 'Share data';
  String get viewPdfReport => isTr ? 'PDF aç' : 'Open PDF';

  // Ayarlar
  String get settingsAppearance => isTr ? 'Görünüm ve dil' : 'Appearance & language';
  String get settingsTheme => isTr ? 'Tema' : 'Theme';
  String get settingsPalette => isTr ? 'Renk paleti' : 'Color palette';
  String get themeDark => isTr ? 'Koyu' : 'Dark';
  String get themeLight => isTr ? 'Açık' : 'Light';
  String get themeSystem => isTr ? 'Sistem' : 'System';
  String get settingsLanguage => isTr ? 'Uygulama dili' : 'App language';
  String get settingsUnits => isTr ? 'Ölçüm birimleri' : 'Measurement units';
  String get settingsVolumeUnit => isTr ? 'Hacim birimi' : 'Volume unit';
  String get settingsWeightUnit => isTr ? 'Ağırlık birimi' : 'Weight unit';
  String get settingsSurvey =>
      isTr ? 'Haritacılık ve DSM motoru' : 'Surveying & DSM engine';
  String get settingsGridStep =>
      isTr ? 'DSM ızgara çözünürlüğü' : 'DSM grid resolution';
  String get settingsContourInterval =>
      isTr ? 'Varsayılan eşyükselti aralığı' : 'Default contour interval';
  String get settingsDefaultMaterial =>
      isTr ? 'Varsayılan malzeme' : 'Default material';
  String get settingsCustomMaterials =>
      isTr ? 'Özel tedarikçi malzemeleri' : 'Custom supplier materials';
  String get addCustomMaterial =>
      isTr ? 'Özel malzeme ekle' : 'Add custom material';
  String get settingsKeepAwake =>
      isTr ? 'İşleme sırasında ekranı açık tut' : 'Keep screen awake while processing';
  String get settingsReportDefaults =>
      isTr ? 'Rapor imza varsayılanları' : 'Report signature defaults';
  String get scannedByLabel => isTr ? 'Tarayan' : 'Scanned by';
  String get checkedByLabel => isTr ? 'Kontrol eden' : 'Checked by';
  String get settingsStorage => isTr ? 'Yerel depolama ve sürüm' : 'Local storage & version';
  String get clearAllData => isTr ? 'Tüm tarama ve projeleri temizle' : 'Clear all scans & projects';
  String get clearAllConfirm => isTr
      ? 'Cihazdaki tüm taramalar ve projeler kalıcı olarak silinecektir. Bu işlem geri alınamaz.'
      : 'All local scans and projects on this device will be permanently removed. This cannot be undone.';

  // Canlı Kamera & Tarama
  String get cameraPermissionTitle =>
      isTr ? 'Kamera erişimi gerekiyor' : 'Camera access required';
  String get cameraPermissionDesc => isTr
      ? 'Yığın ve kazı yüzeylerini canlı olarak görmek ve tarama yapmak için kamera izni vermeniz gerekir.'
      : 'Grant camera permission to view the stockpile live and capture measurements.';
  String get grantPermission => isTr ? 'Kamera izni ver' : 'Grant permission';
  String get openSystemSettings =>
      isTr ? 'Sistem ayarlarını aç' : 'Open system settings';
  String get groundFound => isTr ? 'Zemin bulundu' : 'Ground detected';
  String get searchingGround => isTr ? 'Zemin aranıyor' : 'Searching for ground';
  String get startScan => isTr ? 'Taramayı başlat' : 'Start scan';
  String get finishAndMeasure => isTr ? 'Bitir ve ölç' : 'Finish & measure';
  String get saveForLater => isTr ? 'Sonra işle' : 'Process later';
  String get prepareLabel => isTr ? 'Hazırlan' : 'Get ready';

  // Canlı 3B Tarama & Nesne Algılama
  String get liveScanTitle => isTr ? 'Canlı 3B Tarama' : 'Live 3D Scan';
  String get liveScanHint => isTr
      ? 'Önce nesneyi çerçeveye alın (veya dokunun); kilitlenince kırmızı düğmeyle 360° tarayın.'
      : 'First frame or tap the object; once locked, press the red button to orbit 360°.';
  String get saveModel => isTr ? 'Modeli kaydet' : 'Save model';
  String get resetScan => isTr ? 'Sıfırla' : 'Reset';
  String get open3dStudio => isTr ? '3B stüdyoda incele' : 'Open 3D studio';
  String get searchingObject => isTr ? 'Nesne aranıyor' : 'Searching object';
  String get stabilizingObject => isTr ? 'Nesne algılanıyor' : 'Detecting object';
  String get objectLocked => isTr ? 'Nesne kilitlendi' : 'Object locked';
  String get objectLost => isTr ? 'Nesne kadrajdan çıktı' : 'Object out of frame';
  String get redetectObject => isTr ? 'Yeniden algıla' : 'Re-detect';
  String get waitingForObjectLock => isTr
      ? 'Önce nesne algılanıyor — kilitlendiğinde tarama otomatik başlayacak.'
      : 'Detecting object first — scanning will start automatically once locked.';
  String get studioClayTag => isTr ? 'Kil Model' : 'Clay';
  String get studioTexturedTag => isTr ? 'Dokulu 3B' : 'Textured';
  String get studioInspectShort => isTr ? '3B Stüdyoda İncele' : 'Open 3D Studio';
  String get inspect3dShort => isTr ? '3D İncele' : 'Inspect 3D';
  String get dragToRotateHint => isTr ? 'Döndürmek için sürükle' : 'Drag to rotate';
  String get trianglesUnit => isTr ? 'üçgen' : 'triangles';
  String get framesUnit => isTr ? 'kare' : 'frames';
  String get surfaceAreaLabel => isTr ? 'Yüzey alanı' : 'Surface area';
  String get footprintLabel => isTr ? 'Taban alanı' : 'Footprint';
  String get gridStepLabel => isTr ? 'DSM adımı' : 'DSM step';
  String get groundRmseLabel => isTr ? 'Zemin RMSE' : 'Ground RMSE';

  // Sonuç & Dışa Aktarım
  String get objectVolumeLabel => isTr ? 'Nesne hacmi' : 'Object volume';
  String get excavationVolumeLabel => isTr ? 'Kazı hacmi' : 'Excavation volume';
  String get measuredVolumeLabel => isTr ? 'Ölçülen hacim' : 'Measured volume';
  String get dimensionsHeader => isTr ? 'Boyut (U×G×Y)' : 'Dimensions (L×W×H)';
  String get estimatedTonnageLabel => isTr ? 'Tahmini tonaj' : 'Estimated tonnage';
  String measuredPctText(double pct) =>
      isTr ? '%${pct.toStringAsFixed(0)} ölçüldü' : '${pct.toStringAsFixed(0)}% measured';
  String get insufficientDataBanner => isTr
      ? 'Yetersiz veri · güvenilir ölçüm üretilemedi'
      : 'Insufficient data · reliable measurement could not be produced';
  String get materialPickerTitle =>
      isTr ? 'Malzeme ve gevşek yoğunluk seçin' : 'Select material and loose density';
  String get photoModelBtn => isTr ? 'Fotoğraf modeli' : 'Photo model';
  String get siteRefPhotoLabel =>
      isTr ? 'Saha referans fotoğrafı' : 'Site reference photo';
  String get export3dTitle =>
      isTr ? '3D veri formatı seçin (5 format)' : 'Choose 3D format (5 formats)';
  String get export3dDesc => isTr
      ? 'Dosya cihazda çevrimdışı oluşturulur ve paylaşım menüsüyle dışa aktarılır.'
      : 'Generated offline on-device and exported via the system share sheet.';
  String get shareDataTitle =>
      isTr ? 'Tarama verilerini paylaş' : 'Share scan data';
  String get sharePdfTitle =>
      isTr ? '2 Sayfalık PDF Raporu' : '2-Page PDF Report';
  String get sharePdfSub => isTr
      ? 'Ölçüm özeti, plan çizimi ve referans fotoğraf'
      : 'Measurement summary, plan drawing, and reference photo';
  String get shareJsonTitle =>
      isTr ? 'Tam Tarama Verisi (JSON)' : 'Full Scan Data (JSON)';
  String get shareJsonSub => isTr
      ? 'Tüm DSM hücreleri, düzlem katsayıları ve boyutlar'
      : 'All DSM cells, plane coefficients, and dimensions';
  String get share3dTitle => isTr
      ? '3D Model Dosyası (OBJ / STL / PLY / GLB / XYZ)'
      : '3D Model File (OBJ / STL / PLY / GLB / XYZ)';
  String get share3dSub => isTr
      ? 'En çok kullanılan 5 3D formattan birini paylaş'
      : 'Share one of the 5 standard 3D formats';
  String get shareTextTitle =>
      isTr ? 'Ölçüm Özeti Metni' : 'Measurement Summary Text';
  String get shareTextSub => isTr
      ? 'WhatsApp, e-posta veya notlara hızlı yapıştır'
      : 'Quick paste to messaging, email, or notes';

  // 3D İnceleyici
  String get topView => isTr ? 'Üst' : 'Top';
  String get sideView => isTr ? 'Yan' : 'Side';
  String get heightLayer => isTr ? 'Yükseklik' : 'Height';
  String get confidenceLayer => isTr ? 'Güvenilirlik' : 'Confidence';
  String get photoLayer => isTr ? 'Fotoğraf' : 'Photo';
  String get editToe => isTr ? 'Etek düzenle' : 'Edit toe';
  String get finishEdit => isTr ? 'Bitir' : 'Done';
  String get toeEditBanner => isTr
      ? 'Manuel etek düzenleyici etkin. Turuncu köşe noktalarını sürükleyin; hacim anında yeniden hesaplanır.'
      : 'Manual toe editor active. Drag orange vertices to recalculate volume live.';
  String get zoomIn => isTr ? 'Yakınlaştır' : 'Zoom in';
  String get zoomOut => isTr ? 'Uzaklaştır' : 'Zoom out';
  String get basePlaneLabel =>
      isTr ? 'Taban: en iyi uyan düzlem' : 'Base: best-fit plane';
  String get measuredShort => isTr ? 'Ölçülen' : 'Measured';
  String get unmeasuredShort => isTr ? 'Taranmadı' : 'Unmeasured';

  // İşleme Modalı
  String get processingOfflineBadge =>
      isTr ? 'Cihaz içi işleme · çevrimdışı' : 'On-device processing · offline';
  String get processingModalTitle =>
      isTr ? 'Cihaz içi 3D model oluşturuluyor' : 'Building on-device 3D model';
  String processingPctDone(double pct) => isTr
      ? '%${(pct * 100).toStringAsFixed(0)} tamamlandı · çevrimdışı'
      : '${(pct * 100).toStringAsFixed(0)}% complete · offline';
  String get processLaterSaveBtn => isTr
      ? 'Sonra işle (ham paketi kaydet)'
      : 'Process later (save raw bundle)';
  String get cancelAndExitBtn => isTr ? 'İptal et ve çık' : 'Cancel & exit';
  String get keepInQueueAndExitBtn =>
      isTr ? 'Kuyrukta bırak ve çık' : 'Keep in queue & exit';

  // Stüdyo & Tarama Kontrolleri
  String get lightStudioTooltip => isTr ? 'Açık stüdyo' : 'Light studio';
  String get darkStudioTooltip => isTr ? 'Koyu stüdyo' : 'Dark studio';
  String get autoRotateTooltip =>
      isTr ? '360° otomatik döndür' : 'Auto-rotate 360°';
  String get stopRotateTooltip => isTr ? 'Döndürmeyi durdur' : 'Stop rotation';
  String get live3dModelSubtitle => isTr ? 'Canlı 3B Model' : 'Live 3D Model';
  String get exportLive3dTitle =>
      isTr ? 'Canlı 3B modeli dışa aktar' : 'Export live 3D model';
  String get cameraInitializingMsg =>
      isTr ? 'Kamera başlatılıyor...' : 'Starting camera...';
  String get liveCameraInitializingMsg =>
      isTr ? 'Canlı 3B kamera başlatılıyor...' : 'Starting live 3D camera...';
  String get lockGroundManualBtn =>
      isTr ? 'Zemini manuel kilitle' : 'Lock ground manually';
  String get lockObjectManualBtn => isTr
      ? 'Nesneyi manuel kilitle ve devam et'
      : 'Lock object manually & continue';
  String get pauseLabel => isTr ? 'Duraklat' : 'Pause';
  String get detectingLabel => isTr ? 'Algılanıyor...' : 'Detecting...';
  String get startScanBtn => isTr ? 'Taramayı başlat' : 'Start scan';
  String get detectAndScanBtn => isTr ? 'Algıla & tara' : 'Detect & scan';
  String get splitStudioBtn => isTr ? 'Kil | Dokulu' : 'Clay | Tex';
  String get fullscreenBtn => isTr ? 'Tam ekran' : 'Fullscreen';
  String get dsmHighLabel => isTr ? '5 cm (yüksek)' : '5 cm (high)';
  String get dsmStandardLabel => isTr ? '10 cm (standart)' : '10 cm (std)';
}
