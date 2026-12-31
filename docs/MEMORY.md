# 3DTARA — Proje Hafızası (MEMORY.md)

> **Bu dosya her anlamlı kod/konfigürasyon değişikliğinden sonra otomatik olarak güncellenir.**
> Yeni bir ajan oturumu veya geliştirici projeye başladığında ilk olarak bu dosyayı okumalıdır.

---

## 1. Güncel Sürüm ve Son Derleme Bilgisi

| Alan | Değer |
|---|---|
| **Uygulama Adı** | `3DTARA` |
| **Güncel Versiyon** | `v1.6.2+13` |
| **Son Güncelleme Tarihi** | `2026-12-31` |
| **Son Derlenen App Dosyası** | `releases/3DTARA-v1.6.2+13-release.apk` (`58.13 MB`, SHA256: `1CED37414CF0FA1A9F27C1CBD7CCDDDE3A5FBEC3359792E20BC64CE546189991`) |
| **Saklanan Önceki Sürüm** | `3DTARA-v1.6.1+12-release.apk` (farklı debug anahtarıyla imzalı olduğu için `-KeepPrevious` ile korundu; bkz. Bölüm 4, madde 10) |
| **Silinen Önceki Sürümler** | `3DTARA-v1.0.0+1-release.apk`, `3DTARA-v1.0.1+2-release.apk`, `3DTARA-v1.1.0+3-release.apk`, `3DTARA-v1.1.1+4-release.apk`, `3DTARA-v1.2.0+5-release.apk`, `3DTARA-v1.2.1+6-release.apk`, `3DTARA-v1.3.0+7-release.apk`, `3DTARA-v1.4.0+8-release.apk`, `3DTARA-v1.4.0+9-release.apk`, `3DTARA-v1.5.0+10-release.apk`, `3DTARA-v1.6.0+11-release.apk` (otomatik temizlendi) |
| **Flutter / Dart SDK** | Flutter `3.50.3` (stable) / Dart `3.14.3` |
| **Test Durumu** | `flutter analyze`: 0 hata, 0 uyarı, 21 bilgi notu (kullanımdan kalkan API) · `flutter test`: 24/24 geçti (19 matematik/nesne algılama/canlı 3B/regresyon/ihracat/PDF testi + 5 widget/stüdyo/önizleme/dar-ekran/kuyruk/tema testi) |

---

## 2. Proje Özeti ve Temel İlkeler

- **Amaç:** İnşaat, hafriyat, madencilik, peyzaj, lojistik ve atölye/endüstri sahalarında dökme malzeme yığınlarının, kazı boşluklarının ve **küçük 3D nesnelerin** hacmini, boyutlarını ve tonajını **%100 cihaz üzerinde (offline)** ölçen Flutter/Dart mobil uygulaması.
- **7 Desteklenen Tarama Modu:** Açık Yığın (`openPile`), Duvara Dayalı (`againstWall`), Köşe (`inCorner`), Bölme/Havuz (`inBay`), Hendek/Çukur (`trenchOrHole`), **Nesne Tarama (`smallObject`, 5 cm – 1.5 m)**, **Canlı Tarama (`liveScan`, gerçek zamanlı 3B Kil + Renkli Dokulu modelleme)**.
- **Sıfır Bulut Zorunluluğu:** Tüm veriler, ham "Sonra İşle" paketleri, projeler, PDF raporları, 3D dışa aktarımlar ve özel malzeme yoğunlukları yerel cihazda tutulur.
- **"Tahmin Yapmama" Koruması:** Gerekli duvarlar kilitlenemediyse, zemin halkası <%35 ise veya taranmamış yüzey >%45 ise uygulama uydurma hacim yerine `ScanVerdict.insufficientData` döner.
- **Otomatik Eski App Sürümü Temizliği (ZORUNLU KURAL):** Her yeni release APK derlemesinde `scripts/build_app.ps1` `releases/` klasöründeki tüm önceki `3DTARA-*.apk` dosyalarını otomatik olarak siler; diskte yalnızca en güncel sürüm saklanır.

---

## 3. Tamamlanan Modüller

- [x] **Veri Modelleri (`lib/core/models/`):** `geometry_types.dart`, `scan_mode.dart` (7 mod: yığın/kazı + `smallObject` + `liveScan`), `live_mesh_3d.dart` (kapalı RGB köşe renkli 3B üçgen ağı, `Expando` tabanlı sınır/normal önbelleği, Diverjans Teoremi hacim & alan hesabı, köşe normalleri), `processing_progress.dart`, `scan_telemetry.dart`, `material_density.dart`, `grid_cell.dart`, `confidence_stats.dart`, `volume_result.dart`, `scan_record.dart` (`liveMesh`, `ProjectJob.lastPdfPath` / `lastPdfGeneratedAt` destekli).
- [x] **Algısal CIE-Lab Nesne Algılama & İki Aşamalı Takip Motoru (`lib/core/math/object_segmentation_engine.dart`):**
  - `ObjectSegmentationEngine`: CIE-Lab renk uzayı + `L*` oranlı gölge-değişmez uzaklık (masa gölgelerini eler), çok-prototipli (`K=6`) adaptif arka plan + sahne gürültü tabanı, GrabCut-benzeri `K=4` ön plan renk modeli + kenar-korumalı Potts MRF düzgünleştirme, 2B 4-komşulu BFS bağlantılı bileşen izolasyonu (raf/klavye/kablo temizliği), dıştan BFS ile iç parlama deliği doldurma ve sıfır sahte-oval koruması (boş masada dürüstçe `hasObject = false`).
  - `ObjectDetectionTracker`: İki aşamalı **"Önce Nesneyi Algıla & Kilitle → Sonra Tara"** durum makinesi (`searching` → `stabilizing` → `locked` → `trackingLost`), dokunarak hedef nesne seçme (`setFocusPoint`) ve yeni yüzler döndükçe yumuşak EMA renk modeli uyarlaması.
- [x] **Gerçek Zamanlı Canlı 3B Rekonstrüksiyon & Stüdyo Görüntüleyici (`lib/core/math/live_3d_reconstruction_engine.dart`, `lib/features/live_scan/`):**
  - `Live3DReconstructionEngine`: 2×2 kutu-ortalamalı (`64×80`) + `BoxFit.cover` 1:1 görünür kırpmalı YUV420/BGRA8888 RGB çözümü, kilitli nesne kapısı (`requireObjectLock`), DC-sıfırlanmış 3-bantlı optik akış (otomatik pozlama titreşimine bağışık), asimetrik sol/sağ görsel kabuk oyması (visual hull carving) + gerçek RGB doku füzyonu, canlı hacim (`L`/`cm³`)/boyut/alan/üçgen hesabı ve "Tahmin Yapmama" (`<%35` kapsam -> `insufficientData`) koruması.
  - `Live3DMeshPainter`: GPU hızlandırmalı (`ui.Vertices.raw`) pürüzsüz Gouraud gölgelendirmeli 3 noktalı stüdyo aydınlatma; **Kil Model** (mat gri stüdyo heykeli), **Dokulu 3B** (gerçek kamera RGB), **Yan Yana (Kil | Dokulu)** ve **Tel Kafes** görünümleri.
  - `LiveScanScreen` & `LiveModelViewerScreen`: İki aşamalı önce-algıla-sonra-tara (kayıt düğmesine erken basılırsa nesne kilitlendiği anda otomatik başlatma), ekranda dokunarak nesne seçme + 1:1 hizalı kontur/köşe kilit çerçevesi, yüzen canlı 3B önizleme, tek dokunuşla kamera + yan yana Kil|Dokulu bölünmüş canlı görünüm, tam ekran 360° stüdyo inceleyici ve `LiveMesh3D` üzerinden doğrudan 5 format 3D ihracat (`OBJ`, `STL`, `PLY`, `GLB`, `XYZ`).
- [x] **Haritacılık & Küçük Nesne Matematik Motoru (`lib/core/math/`):**
  - `best_fit_plane.dart`: Deterministik RANSAC + merkezlenmiş OLS, RMSE, 1 cm hassasiyet ($\Delta V_{1\text{cm}} = A_{\text{taban}} \times 0.01$).
  - `geometry_utils.dart`: Ray-casting, Convex Hull, Rotating Calipers OBB, Sutherland-Hodgman duvar kırpma, otomatik etek çokgeni.
  - `dsm_volume_engine.dart`: 0.5–10 cm ayarlanabilir DSM 2.5D hacim integrasyonu (`smallObject` modunda otomatik `1 cm` adım + dar masa/zemin halkası `4–35 cm`), 4 sınıflı güvenilirlik haritası, hata yayılımı ($\pm\Delta V$), manuel etek canlı yeniden hesaplama.
  - `marching_squares.dart`: `0.02 / 0.05 / 0.25 / 0.50 / 1.0 m` otomatik eşyükselti eğrileri + polilin birleştirme + kalın ana eğriler.
  - `material_catalog.dart`: 16 yerleşik malzeme + özel tedarikçi yoğunluğu + `m³/yd³/ft³` ve `t/US ton/kg` dönüşümleri.
- [x] **Saf Flutter/Dart Çekirdek Yapısı (v1.5.0):** Kullanılmayan ölü native iskeletler (`native/`, `lib/core/native/`, `ARScanPlugin.kt`, `ARScanPlugin.swift`, `com.google.ar:core`, `ffi` paketi) temizlenerek uygulama tamamen saf Dart/Flutter kamera ve geometri boru hattına hizalandı.
- [x] **EG Tasarım Sistemi, 4 Renk Paleti & Uygulama Görseli (`lib/core/theme/eg_tema.dart`, `assets/images/app_icon.png`):**
  - `Tasarım ve Renk Skill` içindeki 4 resmi paletin tamamı (Koyu + Açık mod): `Obsidyen & Kehribar`, `İsviçre & Vermilion`, `Nordik Kayrak & Petrol`, `Orman Topo & Kum`.
  - EG `eg-gorsel-uretim` kurallarına uygun düz geometrik teknik vektör uygulama resmi (`assets/images/app_icon.png`, Android `mipmap-*` + `mipmap-anydpi-v26` adaptive icon).
- [x] **Hakkında Sekmesi (v1.4.0, `lib/features/about/about_screen.dart`):** Alt gezinmede Ayarlar'ın yanında 4. sekme; site (`muhendis.me`), katkıda bulunanlar, ürün kartı. `url_launcher` + Android `queries` (https/mailto). Metinler `AppStrings.about*`.
- [x] **Yeni Uygulama Resmi (v1.4.0):** Beyaz arka plan; `scripts/generate_icon.ps1` ile `app_icon.png`, `mipmap-*`, adaptive ön plan üretilir; `ic_launcher_background` = `#FFFFFF`.
- [x] **Kalıcı Yerel Depo & Ayarlar (`lib/core/storage/app_store.dart`, `lib/features/settings/settings_screen.dart`):** Varsayılan demo verisiz temiz başlangıç, tema/renk paleti/dil/birim/DSM ayarları kalıcı saklanır. Tarama/Proje tam CRUD.
- [x] **Gerçek Canlı Kamera Tarama & Güvenli Kuyruk İşleme (`lib/features/scan/`):** Canlı arka kamera önizlemesi, Y-düzlemi gradyan özellik çıkarımı, `Nesne Tarama` rehberi, güvenli iptal/çıkışlı `ProcessingModal` (`Kuyrukta bırak ve çık` / `İptal et ve çık`).
- [x] **Raporlama, Uygulama İçi PDF & 5 Formatlı 3D Dışa Aktarım (`lib/features/reporting/`, `lib/features/inspector/`):**
  - `ScanResultScreen`: Kil | Dokulu 3B Stüdyo ve 3D DSM etkileşimli önizleme kartı (`CrossAxisAlignment.stretch` + `SizedBox.expand()`, yatay sürükleyerek döndürme, teknik geometri şeridi, `didUpdateWidget` senkronizasyonu, ad değiştirme), ve `DashboardScreen` tarama listesinde canlı 3D/DSM küçük önizleme kartları.
  - `pdf_report_generator.dart` + `pdf_preview_screen.dart`: `assets/fonts/Roboto-Regular.ttf` ve `Roboto-Bold.ttf` Unicode fontları gömülü Tekil & Proje PDF oluşturma (tüm Türkçe karakterler %100 düzgün), Sayfa 1 için offscreen PNG 3D model önizlemesi (`_render3DPreviewPng`), cihaza kaydetme ve doğrudan uygulama içinde tek dokunuşla açma/önizleme/yazdırma/paylaşma.
  - `dsm_viewer_painter.dart` + `inspector_screen.dart`: Lambertian ışık gölgelendirmeli sürekli 3D ağ + taban eteği + küçük nesneler için `5 mm` DSM + `2/5/10 cm` küçük nesne eşyükselti döngüsü + otomatik sıkı kadraj + iki parmak pinch-to-zoom (`%75–%250`) + `2–50 cm` dinamik ölçek çubuğu.
  - `model_3d_exporter.dart`: En yaygın 5 3D veri formatı (`OBJ`, binary `STL`, RGB `PLY`, binary glTF 2.0 `GLB`, `XYZ` nokta bulutu) + JSON veri paketi + sistem paylaşımı (`share_plus`).
  - `csv_exporter.dart`: UTF-8 BOM CSV dosyası oluşturma ve doğrudan paylaşma.
- [x] **Çalışma Alanı Becerileri (`.agents/skills/` — v1.6.0):** 14 GitHub deposundan tekilleştirilmiş 44 `SKILL.md` dosyası yalnızca aktif `3DTARA` çalışma alanına kuruldu (sıfır ek bağımlılık/betik).
- [x] **Ortak Kamera Kare Çözücü & Yalın Modeller (v1.6.0):** `CameraFrameDecoder` (`lib/features/scan/camera_frame_decoder.dart`) ile `LiveScanScreen` ve `ScanScreen` kamera çözme tekrarları birleştirildi; `LocalScanRepository` (`local_database.dart`), `StockpileDeltaComparison` ve kullanılmayan model/çeviri alanları temizlendi.
- [x] **Mobil Tasarım Sertleştirmesi & Tam TR/EN Yerelleştirme (v1.6.0):** Tüm dokunma hedefleri ≥44dp, `HapticFeedback` dokunsal geri bildirim, `Semantics` erişilebilirlik, 320px dar ekran rozet/segment taşma koruması ve `ScanResultScreen`/`InspectorScreen`/`ProcessingModal`/`LiveModelViewerScreen` tam TR/EN desteği.
- [x] **Birim & Widget Testleri (`test/math_engine_test.dart`, `test/widget_test.dart`):** 18 analitik/nesne algılama/canlı 3B/regresyon/ihracat/PDF testi + 5 UI/palet/önizleme/dar-ekran/kuyruk/stüdyo akış testi (23/23 geçti).

---

## 4. Öğrenilen Teknik Dersler & Kritik Notlar

1. **Duvar Kenarında Yarı-Açık Kova (Bin-Centering) Sapması:**
   - Standart `floor((x - originX) / step)` kovalaması asimetrik sınırlarda hücre ortalamasını kaydırarak yarım konide `%1.24` sapmaya yol açıyordu. Hücre merkezine göre simetrik 3×3 IDW + medyan aykırı bastırma ile hata `<%1` altına indirildi (`ADR-003`).
2. **İşleme Modalı (`ProcessingModal`) Navigasyon Yarış Koşulu (v1.1.0 Düzeltmesi):**
   - `StreamBuilder` içinde `addPostFrameCallback` ile `Navigator.of(dialogCtx).pop()` çağrılması, hemen ardından `Navigator.of(context).push(ScanResultScreen)` ile yarışınca `ScanResultScreen`'i kapatıp `ProcessingModal`'ı ekranda kilitli bırakabiliyordu.
   - **Çözüm:** Dialog kapanışı tamamen `_runProcessingAndOpenResult` içindeki `try/finally` bloğuna alındı; `ProcessingModal` kuyruktan başlatıldığında (`isFromQueue: true`) `Kuyrukta bırak ve çık` + üst kapatma düğmesi + geri tuşu (`PopScope`) ile her zaman güvenle çıkılabilir hale getirildi.
3. **Windows Geliştirme & Android Derleme Ortamı:**
   - Flutter `3.50.3`, Android SDK `API 36`, Gradle `9.5.0`, Android Gradle Plugin `9.3.1`, Kotlin Gradle Plugin `2.4.20`, JDK: Android Studio `jbr` (`25`). (v1.6.1+12 ve öncesi: Flutter `3.27.1`, Gradle `8.3`, AGP `8.1.0`, Kotlin `2.1.20`.)
   - Türkçe dizin adları (`Yeni klasör\Masaüstü`) için `android/gradle.properties` (`android.overridePathCheck=true`) ve `scripts/build_app.ps1` geçici ASCII NTFS junction (`%TEMP%\tara3d_ascii_build`) otomasyonu kullanılır.
   - Gereksiz bağımlılıklar (`drift`, `sqlite3_flutter_libs`) ve kullanılmayan dosyalar (`app_theme.dart`, eski `ic_launcher.xml`, `.idea/`, `tara3d.iml`, eski `.apk` sürümleri) temizlenerek APK boyutu 57.98 MB'den 55.74 MB'ye düşürüldü.
4. **Widget Testlerinde `SharedPreferences` & Disk Yükleme:**
   - `test/widget_test.dart` içinde `SharedPreferences.setMockInitialValues({})` ve `Tara3DApp(store: store, loadFromDiskOnStart: false)` kullanılmalıdır.
5. **3B Projeksiyon El Yönü (Right-Handedness) & Gerçek Kamera Hareket Kapısı (v1.2.1 Düzeltmesi):**
   - `Live3DMeshPainter` sağ-el kamera uzayı (`kamera (0, -D, 0)` → `+Y`, `towardCam = -ry*cosP + lz*sinP`, `upScreen = lz*cosP + ry*sinP`) ile dışa dönük CCW üçgenlerin `cross2d < 0` koşuluyla ön yüz çizimi doğrulandı (ters iç-duvar çizimi giderildi).
   - `ScanScreen` ve `Live3DReconstructionEngine` sabit kamerada sahte açı ilerletmesini kapattı; yalnızca gerçek optik akış / kare değişimi algılandığında yeni açı kaydedilir ve `ScanReconstructionPipeline` doğrudan kameradan toplanan gerçek `CapturedFrameObservation` siluet/RGB verilerini işler.
6. **CIE-Lab Gölge Değişmezliği, `BoxFit.cover` 1:1 Hizalama & Pozlama Bağışıklığı (v1.3.0 Düzeltmesi):**
   - CIE-Lab uzayında doğrusal gölge faktörü `s`, `(L* + 16)`, `a*` ve `b*` değerlerini aynı `s^(1/3)` oranında küçültür. `ratio = (L* + 16) / (bgL* + 16)` için `(a* - bgA*·ratio, b* - bgB*·ratio) ≈ (0, 0)` koşuluyla renkli ahşap/masa gölgeleri nesneden %100 temiz ayrılır.
   - `CameraPreview` içindeki `FittedBox(fit: BoxFit.cover)` ekran oranına göre sol/sağ veya üst/alt kırpma yaptığından `LiveRgbFrame.computeCoverCrop` ile kamera örneklemesi görünür dikdörtgene 1:1 hizalandı; aksi hâlde HUD konturu ve dokunarak seçim gerçek nesneden %10–20 kayıyordu.
   - 3 yatay bantta ortalama-çıkarılmış (DC-sıfırlanmış) profillerle optik akış hesaplanarak telefon kamerasının otomatik pozlama (AE) dalgalanmalarının sahte hareket üretmesi engellendi.
7. **v1.4.0+9 Proje Temizliği & Önbellek Arındırması:**
   - Kullanılmayan `flutter_riverpod` (`ProviderScope`) ve gereksiz `test` dev bağımlılığı `pubspec.yaml` + `pubspec.lock` içinden (`32` geçişli paketle birlikte) kaldırıldı (`test/math_engine_test.dart` -> `flutter_test`).
   - Hiç kullanılmayan `InMemoryOfflineRepository` sınıfı (`lib/core/storage/local_database.dart`), IDE artığı `android/tara3d_android.iml`, `android/.kotlin/` hata logları ile `build/`, `.dart_tool/flutter_build/`, `android/.gradle/` derleme önbellekleri temizlenerek proje disk boyutu `717.46 MB` -> `57.68 MB` düzeyine düşürüldü (`~659.78 MB` tasarruf).
8. **v1.5.0+10 Boş 3D Önizleme Düzeltmesi, Genel Uygulama İyileştirmeleri & Ölü Native Temizliği:**
   - `ScanResultScreen` içindeki `Row(children: [Expanded(child: CustomPaint(...))])` yapısının `CrossAxisAlignment.center` altında `CustomPaint` yüksekliğini `0.0` piksel çözmesi nedeniyle tarama önizleme kartının boş görünmesi hatası `CrossAxisAlignment.stretch` + `Stack(fit: StackFit.expand)` + `SizedBox.expand()` ile giderildi.
   - Ölü native iskeletler (`native/`, `lib/core/native/`, `ARScanPlugin.kt`, `ARScanPlugin.swift`, `com.google.ar:core`, `ffi`, `LaunchImage.imageset/README.md`) kaldırılarak saf Dart modelleri `processing_progress.dart` ve `scan_telemetry.dart` altına taşındı; APK boyutu `56.29 MB` -> `55.63 MB` düzeyine indirildi.
   - `AppStore` içine atomik `.tmp` → `rename` yazma ve tarama/proje silindiğinde diskteki fotoğraf/ham paket/PDF artıklarını otomatik temizleme eklendi; `LiveMesh3D` sınır/normal hesapları `Expando` ile önbelleklendi; `LiveModelViewerScreen` ve `InspectorScreen` iki parmak pinch-to-zoom kazandı.
9. **v1.6.0+11 Beceri Kurulumu, Kod Tekilleştirme, Mobil Sertleştirme & Widget Testi Çıkarımları:**
   - 14 GitHub deposundan 44 adet tekilleştirilmiş `SKILL.md` yalnızca `.agents/skills/` altına kuruldu.
   - `ponytail-audit` / `code-simplifier` ile tek implementasyonlu `local_database.dart`, ölü `StockpileDeltaComparison` / `glbModelPath` / `usdzModelPath` ve yinelenen kamera YUV/BGRA çözme mantığı (`CameraFrameDecoder`) ile `extractZeroMeanBands` tekilleştirildi.
   - `mobile-design` ve 320px dar ekran testi sonucunda `ScanResultScreen._badge` satırında `Ahem` / dar cihaz taşması yakalanıp `Expanded(Wrap)` + `Flexible(Text)` ile giderildi; `AppStore(persistToDisk: false)` seçeneğiyle widget testlerinde `path_provider` platform kanalı askıda kalması önlendi.
10. **v1.6.2+13 Flutter 3.50 Geçişi:**
   - Flutter `3.50.3` en az Gradle `9.3.1`, AGP `9.1.1`, Kotlin `2.4.10` ve JDK `17` ister; eski Gradle `8.3` ise JDK `25` ile çalışmaz. `flutter doctor` JDK bulamazsa derlemeden önce `JAVA_HOME` Android Studio `jbr` klasörüne ayarlanmalıdır.
   - Yeni Flutter, arka planı boyalı `Container` içindeki `ListTile` için hata verir. Çözüm: araya `Material(type: MaterialType.transparency)` koymak.
   - `flutter analyze` bilgi notlarında da `1` koduyla çıktığından `build_app.ps1` testlerden önce durur. Bu sürümde testler ve `flutter analyze --no-fatal-infos` ayrıca çalıştırıldı, betik `-SkipTests` ile kullanıldı.
   - Release APK'lar her bilgisayarın kendi debug anahtarıyla imzalanıyor. `v1.6.1+12` ile `v1.6.2+13` imzaları farklıdır; yeni APK eskisinin üzerine güncelleme olarak kurulamaz. Eski uygulamayı kaldırmak yerel verileri siler.
