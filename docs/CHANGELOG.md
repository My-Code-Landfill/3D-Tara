# 3DTARA — Değişiklik Günlüğü (CHANGELOG)

Bu dosya [Keep a Changelog](https://keepachangelog.com/tr/1.1.0/) ve [Semantic Versioning](https://semver.org/) ilkelerine göre her kod/sürüm değişikliğinde güncellenir.

---

## [1.6.2+13] - 2026-12-31

### Düzeltilenler (Fixed)
- **Görünmeyen Dokunma Efekti (`ScanResultScreen`, `SettingsScreen`, `ProjectsScreen`):** Arka planı boyalı kutulardaki `ListTile` satırları saydam `Material` ile sarıldı. Flutter `3.50` ile başarısız olan 3 widget testi yeniden geçiyor (`24/24`).

### Değiştirilenler (Changed)
- **Android Derleme Araçları:** Gradle `8.3` → `9.5.0`, Android Gradle Plugin `8.1.0` → `9.3.1`, Kotlin `2.1.20` → `2.4.20`, Java hedefi `1.8` → `17`, `compileSdk` `35` → `36`. Derleme için artık Flutter `3.50` ve en az JDK `17` gerekir.
- **Bağımlılık Kilidi & Analiz Ayarı:** `pubspec.lock` Flutter `3.50.3` ile yenilendi; `analysis_options.yaml` platform ve `build/` klasörlerini analiz dışı bırakır.

### Bilinen Sorunlar (Known Issues)
- Bu APK, `v1.6.1+12` ile farklı bir debug anahtarıyla imzalıdır ve onun üzerine güncelleme olarak kurulamaz.

---

## [1.6.1+12] - 2026-12-17

### Düzeltilenler (Fixed)
- **Kamera Yaşam Döngüsü Kurtarma (`ScanScreen`, `LiveScanScreen`):** Uygulama arka plana alınıp geri dönüldüğünde veya izin ayarlarından dönüldüğünde `_cameraController == null` nedeniyle kameranın kalıcı olarak kapalı kalması giderildi.
- **"Tahmin Yapmama" Koruması Sertleştirmesi (`DsmVolumeEngine`, `ScanReconstructionPipeline`, `DashboardScreen`):**
  - `explicitGroundPlane` (etek düzenleme) akışında zemin halkası boşken kapsamın `%100` sayılması düzeltildi (`0.0` döner).
  - Gerçek kamera gözlemi olmayan (`observations.isEmpty`) ham paketlerde yapay koni üretmek yerine doğrudan `ScanVerdict.insufficientData` dönmesi sağlandı; taranmamış veya zemin özelliği olmayan sektörlerde sahte zemin noktası üretimi engellendi.
  - Kuyruktaki taramanın diskteki ham paketi eksikse sahte 24-karelik paket uydurulması kaldırıldı; kullanıcıya uyarı gösterilip işlem durdurulur.
- **Canlı 3B Yavaş Yörünge & Ağırlıklandırma (`Live3DReconstructionEngine`):** `_prevBandProfiles` referansının hareketsiz karelerde üzerine yazılması giderilerek yavaş 360° yörüngede alt-piksel hareket birikimi sağlandı; sabit karelerde yükseklik ve taban rengi güncellemesi `weightScale` ile ağırlıklandırıldı.
- **Çekirdek Geometri & Sınır Durumları:**
  - `DsmVolumeEngine._interpolateFromNeighbors` sınır hücrelerinde tekrarlı ağırlık birikimi Chebyshev mesafe kontrolüyle düzeltildi.
  - `GeometryUtils.extractAutoToePolygon` `< 3` köşe yedeğinde duvar kırpma eklendi; `computeOrientedBoundingBox` çakışık noktalarda `(0, 0)` yerine gerçek merkezi korur.
  - `WallPlaneConstraint.signedDistance` birim olmayan normalde `d` ölçeklemesi düzeltildi; `MarchingSquaresContourGenerator` `0/NaN` adımda çökmeden boş döner; `MaterialCatalogService` `NaN` yoğunluğu reddeder.
  - `LiveMesh3D.computeBounds` eksik 3'lü koordinatta `RangeError` koruması ve `LiveMesh3D.fromJson` güvenli `num`/`null` dönüşümleri eklendi.
- **Atomik Depolama & Başlangıç Yarış Koşulları (`AppStore`, `Tara3DApp`):**
  - `_persistData()` artık hedef JSON'ı önce silmeden doğrudan `tmp.rename(file.path)` ile atomik değiştirir ve `_loadFuture` bitişini bekler.
  - `loadFromDisk()` kayıtları tek tek `try/catch` ile okuyarak tek bozuk kaydın tüm veriyi kaybetmesini önler; başlangıçta eklenen yeni kayıtları ezmez (`putIfAbsent`).
  - `updateSettings()` `persistToDisk: false` iken diske yazmaz ve sıralı kuyrukla yarış koşulunu önler; `saveScan()` değiştirilen eski ham paket/fotoğraf dosyalarını temizler; `_Tara3DAppState.dispose()` store'u güvenle kapatır.
- **UI Çökme, Diyalog Yaşam Döngüsü & PDF Sayfalama Düzeltmeleri:**
  - `CoverageMinimapPainter` boş sektör listesinde `RangeError` düzeltildi ve sektör açı yönü harita/kullanıcı okuyla hizalandı.
  - `InspectorScreen` etek sürükleme sırasında duvar kırpmasıyla köşe sayısı azalınca oluşan `RangeError` ve `< 20` nokta `ArgumentError` korumaları eklendi; kaynak nokta yoksa "Eteği Düzenle" düğmesi gizlendi.
  - `DashboardScreen`, `ScanResultScreen`, `ProjectsScreen`, `SettingsScreen` içindeki 5 diyalogda kapanış animasyonu sırasında `TextEditingController` erken `dispose` hatası (`State.dispose()` yönetimli diyalog bileşenleriyle) giderildi; özel malzeme diyaloğu `SingleChildScrollView` ile klavye taşmasına karşı korundu.
  - `ScanResultScreen` bottom sheet dönüşlerine `mounted` koruması, `DashboardScreen` "Şimdi işle" düğmesine çift tıklama kilidi, `ScanScreen`/`LiveScanScreen` durum çiplerine dar ekran `Flexible` taşma koruması ve `PdfReportGenerator.generateProjectSummaryReport` için `pw.MultiPage` çoklu sayfa desteği eklendi.

### Eklenenler (Added)
- **Regresyon Testi (`test/math_engine_test.dart`, `test/widget_test.dart`):** Sınır durumu ve "Tahmin Yapmama" regresyon testleri eklendi (`24/24` test geçti).

### Kaldırılanlar (Removed)
- **Geçici Derleme & Önbellek Temizliği:** `build/`, `.dart_tool/flutter_build/`, `android/.gradle/` ve `android/.kotlin/` klasörleri temizlenerek `529.17 MB` disk alanı açıldı (`586.69 MB` → `57.52 MB`; APK hariç kaynak proje boyutu `1.76 MB`).

---

## [1.6.0+11] - 2026-12-17

### Eklenenler (Added)
- **Çalışma Alanı Becerileri (`.agents/skills/`):** 14 GitHub deposundan (`caveman`, `mattpocock/skills`, `ponytail`, `code-conductor`, `figma/mcp-server-guide`, `superpowers`, `graphify`, `claude-mem`, `claude-code-router`, `archify`, `expo/skills`, `mobile-design`, `supabase/agent-skills`, `supabase-community/supabase-plugin`) tekilleştirilmiş 44 adet `SKILL.md` dosyası yalnızca aktif çalışma alanına eklendi (sıfır ek bağımlılık/betik).
- **Ortak Kamera Kare Çözücü (`lib/features/scan/camera_frame_decoder.dart`):** `LiveScanScreen` ve `ScanScreen` içindeki yinelenen `BoxFit.cover` + `YUV420`/`BGRA8888` çözme mantığı `CameraFrameDecoder.decodeCameraImage` altında birleştirildi; `Live3DReconstructionEngine.extractZeroMeanBands` ortak kullanıma açıldı.
- **Mobil Dokunsal Geri Bildirim & Erişilebilirlik:** `LiveScanScreen`, `ScanScreen`, `LiveModelViewerScreen` ve `InspectorScreen` etkileşimlerine `HapticFeedback.mediumImpact` / `selectionClick` eklendi; önizleme kartına `Semantics(button: true)` etiketi konuldu; küçük dokunma hedefleri `≥44dp` standardına çıkarıldı.
- **Tam TR/EN Yerelleştirme & Dar Ekran Testi (`test/widget_test.dart`):** `ScanResultScreen`, `InspectorScreen`, `ProcessingModal`, `LiveModelViewerScreen`, `LiveScanScreen`, `ScanScreen` ve `SettingsScreen` içindeki kalan sabit Türkçe metinler `AppStrings` üzerinden iki dilli hale getirildi; 320×640 dar ekranda İngilizce taşma ve `AppStore` CRUD yaşam döngüsü testi eklendi (`23/23` test geçti).

### Düzeltilenler (Fixed)
- **320px Dar Ekran Rozet Taşması (`ScanResultScreen`):** Dar cihazlarda durum rozeti satırının sağa taşması `Expanded(child: Wrap(...))` ve `_badge` içinde `Flexible(Text(...))` ile giderildi; `LiveScanScreen` bölünmüş stüdyo başlık çubuğu `Expanded` ile taşma korumasına alındı.
- **Test Ortamında `AppStore` Kalıcılık Kilidi:** `AppStore({bool persistToDisk = true})` parametresi eklenerek widget testlerinde `path_provider` platform kanalı beklemesi olmadan deterministik çalışma sağlandı.

### Kaldırılanlar (Removed)
- **Ölü Arayüzler & Kullanılmayan Alanlar:** Tek implementasyonlu `lib/core/storage/local_database.dart` (`LocalScanRepository`), kullanılmayan `StockpileDeltaComparison` (`getScansInStockpileGroup`, `getLatestStockpileDelta`), `ScanRecord.glbModelPath`/`usdzModelPath`, `LiveScanTelemetry` içindeki ölü alanlar (`groundElevationY`, `loopClosed`, `canFinishAndMeasure`) ve kullanılmayan `AppStrings` getter'ları temizlendi.

---

## [1.5.0+10] - 2026-12-17

### Düzeltilenler (Fixed)
- **Sonuç Ekranında Boş 3D Önizleme Kartı (`ScanResultScreen`):** `Row` içindeki `Expanded(child: CustomPaint(...))` düzeninin varsayılan `CrossAxisAlignment.center` nedeniyle `CustomPaint` yüksekliğini `0.0` piksel çözüp yalnızca ortadaki dikey ayırıcı çizgiyi göstermesi hatası `CrossAxisAlignment.stretch` + `Stack(fit: StackFit.expand)` + `SizedBox.expand()` ile tamamen giderildi. Ayrıca `ScanResultScreen.didUpdateWidget` eklenerek kayıt güncellemelerinde durum senkronizasyonu sağlandı.
- **Küçük Nesne Haftalık Özet & Eşyükselti Döngüsü:** `DashboardScreen` haftalık özetinde `< 0.1 m³` küçük nesne taramalarının `0.0 m³ / 0 t` görünmesi yerine `L` / `kg` gösterimi eklendi; `InspectorScreen` küçük nesne modunda `2 / 5 / 10 cm` eşyükselti aralığı döngüsü sağlandı; `LiveScanScreen` ve `ScanScreen` dar ekran HUD taşmaları `Expanded` + `Flexible` ile giderildi.
- **Diyalog Denetleyici & Bellek Sızıntıları:** `ProjectsScreen`, `SettingsScreen`, `DashboardScreen` ve `ScanResultScreen` diyaloglarındaki tüm `TextEditingController` nesneleri `.whenComplete(dispose)` ile temizlendi.

### Eklenenler (Added)
- **Etkileşimli 3D Önizleme, PDF 3D Render & Liste Küçük Resimleri:** `ScanResultScreen` önizleme kartına yatay sürükleyerek 360° döndürme, `Kil Model` / `Dokulu 3B` / `3D DSM` etiketleri, alt teknik geometri şeridi (`yüzey alanı / üçgen / kapsam` veya `taban alanı / DSM adımı / zemin RMSE`), başlık ad değiştirme düğmesi ve tekil PDF Sayfa 1 için offscreen PNG 3D önizleme (`_render3DPreviewPng`) eklendi. `DashboardScreen` tarama satırlarında referans fotoğrafı olmayan taramalar için canlı `Live3DMeshPainter` / `DsmViewerPainter` küçük önizlemeleri gösterilir.
- **Pinch-to-Zoom, Ekran Açık Tutma & Performans İyileştirmeleri:** `LiveModelViewerScreen` ve `InspectorScreen` ekranlarına iki parmakla yakınlaştırma/uzaklaştırma (pinch-to-zoom) eklendi; `LiveMesh3D` sınır/normal hesapları `Expando` ile önbelleklendi; `DsmViewerPainter.shouldRepaint` alan karşılaştırmasına geçirildi; `ScanScreen` için `WakelockPlus` desteği eklendi.
- **Atomik Depolama & Artık Dosya Temizliği (`AppStore`):** `.tmp` → `rename` sıralı atomik JSON yazımı eklendi; tarama/proje/tüm veriler silindiğinde diskteki referans fotoğraf, ham paket ve PDF dosyaları otomatik temizlenir.
- **Widget Regresyon Testi (`test/widget_test.dart`):** `ScanResultScreen` Canlı 3B ve DSM önizleme kartlarının sıfır olmayan boyutta çizildiğini ve yatay sürüklemeyi doğrulayan yeni test eklendi (`22/22` test geçti).

### Kaldırılanlar (Removed)
- **Ölü Native İskeletler & Kullanılmayan Paketler:** Hiçbir çalışan akışa bağlı olmayan `native/`, `lib/core/native/` (`ArPlatformBridge`, `NativePhotogrammetryFfi`), `android/.../ARScanPlugin.kt`, `ios/Runner/ARScanPlugin.swift`, `ios/.../LaunchImage.imageset/README.md`, `android/app/build.gradle` içindeki `com.google.ar:core:1.45.0` bağımlılığı ve `pubspec.yaml` içindeki doğrudan `ffi` bağımlılığı kaldırıldı; saf Dart modelleri `lib/core/models/processing_progress.dart` ve `lib/core/models/scan_telemetry.dart` altına taşındı (`APK: 56.29 MB → 55.63 MB`).

---

## [1.4.0+9] - 2026-12-17

### Kaldırılanlar (Removed)
- **Kullanılmayan Bağımlılıklar (`pubspec.yaml`, `pubspec.lock`):** Hiçbir provider/tüketici kullanılmayan `flutter_riverpod` (`ProviderScope` sarmalayıcıları `lib/main.dart` ve `test/widget_test.dart` içinden kaldırıldı) ve `flutter_test` tarafından zaten sağlanan `test` dev bağımlılığı çıkarılarak `pubspec.lock` üzerinden 32 gereksiz geçişli paket temizlendi.
- **Ölü Kod (`lib/core/storage/local_database.dart`):** Hiçbir yerde çağrılmayan `InMemoryOfflineRepository` sınıfı ve kullanılmayan `scan_mode.dart` importu kaldırıldı.
- **Gereksiz Proje & Önbellek Klasörleri:** IDE artığı `android/tara3d_android.iml`, Kotlin derleyici oturum/hata logları (`android/.kotlin/`), eski `sqlite3_flutter_libs` artıkları dahil `build/`, `.dart_tool/flutter_build/` ve `android/.gradle/` geçici derleme önbellekleri silinerek toplam disk kullanımı `717.46 MB` -> `57.68 MB` düzeyine indirildi.

### Değiştirilenler (Changed)
- `test/math_engine_test.dart`: `package:test/test.dart` yerine `package:flutter_test/flutter_test.dart` kullanacak şekilde güncellendi.
- `docs/ARCHITECTURE.md`: Durum yönetimi katmanı `Riverpod` yerine gerçek `AppStore (ChangeNotifier / Local JSON)` mimarisini yansıtacak şekilde güncellendi.

---

## [1.4.0+8] - 2026-12-12

### Eklenenler (Added)
- **Hakkında Sekmesi (`lib/features/about/about_screen.dart`):** Alt gezinmede `Ayarlar` sekmesinin yanına `Hakkında` sekmesi eklendi. İçerik: internet sitesi (`muhendis.me`, dış tarayıcıda açılır), katkıda bulunanlar (Erdem GÜNEŞ – Harita Mühendisi, Ersin GÜNEŞ – Bilgisayar Mühendisi, dokunulabilir e-posta) ve `3DTARA bir EG ARGE MÜHENDİSLİK ürünüdür.` kartı. TR/EN metinler `AppStrings` içinde.
- `url_launcher` bağımlılığı ve Android `queries` (`https`, `mailto`) eklendi.
- `scripts/generate_icon.ps1`: Uygulama resmini deterministik üreten betik.

### Değiştirilenler (Changed)
- **Yeni Uygulama Resmi:** Arka plan beyaz yapıldı; canlı 3B tarama temasına uygun yeni tasarım (tarama vizör köşeleri + üçgen ağlı küp + eşyükselti elipsleri). `assets/images/app_icon.png`, Android `mipmap-*`, adaptive icon ön planı ve `ic_launcher_background` (`#FFFFFF`) güncellendi.

---

## [1.3.0+7] - 2026-12-08

### Eklenenler (Added)
- **Algısal CIE-Lab Nesne Algılama & Segmentasyon Motoru (`ObjectSegmentationEngine`):** Eski sabit-eşikli RGB kenar farkı ve sahte oval yedeklemesi tamamen kaldırıldı. Yerine CIE-Lab algısal renk uzayı, `L*`-oranlı analitik gölge bastırma (`a* - bgA*·(L*+16)/(bgL*+16)`), `K=6` deterministik çok-prototipli arka plan + sahneye uyarlamalı gürültü tabanı, GrabCut-benzeri `K=4` ön plan renk modeli + 2 geçişli kenar-korumalı Potts MRF düzgünleştirme, 2B 4-komşulu BFS bağlantılı bileşen izolasyonu (raf/klavye/kablo eleme) ve dıştan BFS ile iç parlama deliği doldurma motoru eklendi.
- **İki Aşamalı "Önce Nesneyi Algıla & Kilitle → Sonra Tara" Akışı (`ObjectDetectionTracker`, `LiveScanScreen`, `ScanScreen`):** Tarama başlamadan önce hedef nesne 4 ardışık kararlı karede (`IoU ≥ 0.52`) doğrulanarak renk ve konum modeli (`LockedObjectModel`) kilitlenir. `LiveScanScreen`'de nesne henüz kilitlenmeden kayıt düğmesine basılırsa önce nesneyi kilitler ve kilitlendiği anda taramayı otomatik başlatır; `ScanScreen` (`Nesne Tarama`) hazırlık adımında zeminle birlikte nesne kilidini doğrular.
- **Dokunarak Nesne Seçme & Canlı Köşe Kilit Çerçevesi:** Her iki tarama ekranında kullanıcı doğrudan kamera görüntüsü üzerindeki herhangi bir nesneye dokunarak algılama odağını ve donanım oto-odağını o nesneye yönlendirebilir; canlı kapalı siluet konturu, köşe kilit çerçevesi, kilit ilerleme halkası ve `Yeniden algıla` kontrolü eklendi.

### Değiştirilenler (Changed)
- **2×2 Anti-Aliased Kamera Örnekleme & 1:1 `BoxFit.cover` Hizalama (`LiveRgbFrame`):** Örnekleme çözünürlüğü `64×80` ve 2×2 kutu-ortalamalı gürültü süzgeçli hâle getirildi; `LiveRgbFrame.computeCoverCrop` + `LayoutBuilder` ile kamera önizlemesi, algılanan nesne konturu ve dokunma koordinatı ekran oranından bağımsız birebir (0 piksel sapma) hizalandı.
- **Asimetrik Görsel Kabuk Oyması (`Live3DReconstructionEngine`):** Ön yarımküreye tek ortalama yarıçap yazan eski füzyon yerine sol/sağ asimetrik siluet teğet yarıçapı ve görsel kabuk oyma üst sınırı (`r(θ)·|sin(θ-φ)| ≤ sideRadius`) uygulanarak kutu, kulp ve asimetrik nesne formlarının korunması sağlandı.

### Düzeltilenler (Fixed)
- **Boş Masada Sahte Oval Üretme Hatası:** `extractSilhouette` içindeki `fgCount < 4%` sahte elips yedeği ve `ScanScreen`'de nesne yokken `CapturedFrameObservation` içindeki sahte koni profili kaydı kaldırıldı; nesne kadrajdan çıkarsa 3B füzyon geçici duraklatılarak modelin bozulması önlenir.
- **Otomatik Pozlama (AE) Sahte Hareket Hatası:** Optik akış, 3 yatay bantta ortalama-çıkarılmış (DC-sıfırlanmış) alt-piksel parabolik çapraz-korelasyona geçirilerek sabit kameradaki parlaklık/pozlama dalgalanmalarının sahte yörünge dönüşü üretmesi giderildi.
- **Sektör Ağırlık Kayması & Güvenli Kamera Kapanışı:** `ScanReconstructionPipeline` içinde tamsayı `sectorCounts` yerine kayan noktalı `sectorWeights` ortalaması kullanıldı; `LiveScanScreen` ve `ScanScreen` yaşam döngüsü (`inactive` / `dispose`) içinde görüntü akışı `dispose` öncesi güvenle durdurulur; `fromYuv420Planes` ayrı `vRowStride` / `vPixelStride` desteğiyle Android cihaz uyumluluğu artırıldı.

---

## [1.2.1+6] - 2026-12-08

### Düzeltilenler (Fixed)
- **3B Model Ters Yüz (Inside-Out) Çizim Hatası (`Live3DMeshPainter`):** Kamera projeksiyonunun sol-el aynalanması yüzünden ön yüzlerin ayıklanıp yalnızca karanlık iç duvarın çizilmesine yol açan projeksiyon ve normal yönü hatası giderildi; gerçek sağ-el perspektif kamera uzayı (`towardCam = -ry*cosP + lz*sinP`) ve uyumlu 3 noktalı stüdyo aydınlatması uygulandı.
- **Sabit Kamerada Sahte Tarama & 90° Sensör Yönü Hatası (`ScanScreen` & `Live3DReconstructionEngine`):** Telefon hiç hareket ettirilmediği halde sektörlerin kendiliğinden %100 dolmasına yol açan minimum açı adımı kaldırıldı; artık yalnızca gerçek yatay optik akış/hareket algılandığında yeni açı kaydedilir ve sabit durulduğunda kullanıcı uyarılır. `ScanScreen` içinde `sensorOrientation` (90° dikleştirme) ve gerçek YUV→RGB renk çözümü uygulanarak özellik noktaları, alt zemin tespiti ve yüzey renkleri ekranla birebir hizalandı.
- **Gerçek Gözlemlerle İşleme & Sahte %68 Kapsam Kaldırıldı (`ScanReconstructionPipeline`):** İşleme aşamasında rastgele/sabit sentetik şekil üreten eski kod kaldırıldı; her anahtar karede kameradan ölçülen gerçek `CapturedFrameObservation` (siluet genişliği, yükseklik profili, gerçek RGB doku ve zemin rengi) verileri işlenecek şekilde yenilendi. `math.max(68.0, ...)` sahte kapsam tabanı kaldırılarak eksik taramalarda dürüstçe `ScanVerdict.insufficientData` dönmesi sağlandı; duvar modlarında yığın kilitli duvarların geçerli tarafına doğru yerleştirildi.
- **İki Tonlu Gerçek Oda Arka Plan Ayrımı (`Live3DReconstructionEngine`):** Tek ortalama arka plan rengi yerine satır-uyarlamalı sol/sağ/üst kenar arka plan ayrımı + dikey medyan yumuşatma uygulanarak duvar + masa gibi çok renkli gerçek ortamlarda tüm karenin ön plan sayılması engellendi.
- **Kuyruk Kalıcılığı, DSM Çökme Koruması ve Kenar Durumları:** "Sonra işle" kuyruğundaki ham gözlem paketleri diske (`raw_bundles/*.json`) kalıcı kaydedilir; `DsmVolumeEngine` yetersiz yükseklikte `StateError` ile çökmek yerine güvenli kabukla `insufficientData` döner; `DsmViewerPainter` hendek/çukur derinlik etiketini doğru kota yerleştirir; `ProjectsScreen` küçük nesne projelerini `0.0 m³` yerine `L` / `kg` gösterir; `AppStore` çok yoğun nokta bulutlarını `3200` nokta ile sınırlandırarak disk performansını korur.

---

## [1.2.0+5] - 2026-12-08

### Eklenenler (Added)
- **Canlı Tarama Modu (`ScanMode.liveScan`):** Yeni Tarama menüsünde `Nesne Tarama` seçeneğinin hemen altına **Canlı Tarama** (`CANLI 3B`) modu eklendi.
- **Gerçek Zamanlı Canlı 3B Rekonstrüksiyon Motoru (`Live3DReconstructionEngine` & `LiveMesh3D`):** Canlı kamera karelerinden (`YUV420_888` / `BGRA8888`) sensör yönüne göre dik gerçek RGB piksel çözümü, adaptif kenar arka plan segmentasyonu + Sobel siluet çıkarımı, yatay optik akış yörünge takibi, 360° silindirik-radyal görsel kabuk + fotometrik kabartma + gerçek RGB renk füzyonu ve Diverjans Teoremi ile anlık kapalı-ağ hacim (`L`/`cm³`), boyut (`U×G×Y cm`), yüzey alanı (`cm²`) ve 360° kapsam hesabı eklendi (`<%35` kapsamda "Tahmin Yapmama" -> `ScanVerdict.insufficientData`).
- **Stüdyo Kalitesinde Kil & Dokulu 3B Çizici (`Live3DMeshPainter`):** GPU hızlandırmalı (`ui.Vertices.raw`) pürüzsüz Gouraud köşe gölgelendirmesi, 3 noktalı stüdyo ışığı, taban AO ve temas gölgesiyle **Kil Model** (mat gri), **Dokulu 3B** (gerçek kamera renkleri), **Yan Yana (Kil | Dokulu)** senkron karşılaştırma ve **Tel Kafes** modları eklendi.
- **Canlı Tarama Ekranı (`LiveScanScreen`) & 3B Stüdyo İnceleyici (`LiveModelViewerScreen`):** Kırmızı kayıt/durdur düğmeli stüdyo kamera ekranı, canlı siluet/360° yörünge halkası HUD'ı, sağ üstte yüzen canlı 3B model önizleme kartı, tek dokunuşla **Kamera + Yan Yana (Kil | Dokulu)** bölünmüş canlı görünüm, tam ekran 360° döndürülebilir stüdyo görüntüleyici (otomatik döner tabla + açık/koyu stüdyo ışığı + yakınlaştırma).
- **Tam 3B Ağ İhracatı & Sonuç Entegrasyonu:** `ScanResultScreen` canlı taramalarda yan yana Kil|Dokulu 3B önizleme kartı gösterir; `Model3DExporter` canlı taramaların kapalı RGB `LiveMesh3D` modelini doğrudan 5 formatta (`OBJ`, binary `STL`, RGB `PLY`, binary glTF 2.0 `GLB`, `XYZ`) dışa aktarır.

---

## [1.1.1+4] - 2026-12-08

### Düzeltilenler (Fixed)
- **PDF Türkçe Karakter Bozulması:** `assets/fonts/Roboto-Regular.ttf` ve `Roboto-Bold.ttf` Unicode TrueType fontları projeye ve `PdfReportGenerator` içine gömülerek `ğ, Ğ, ş, Ş, ı, İ, ö, Ö, ü, Ü, ç, Ç` karakterlerinin tüm PDF görüntüleyicilerde kusursuz çizilmesi sağlandı; küçük nesne PDF birimleri (`L`, `cm³`, `cm`, `5 mm`) ve tablo sarmalama düzeni iyileştirildi.
- **Küçük Nesne 3D Görünümü ve Ölçüm Hassasiyeti:** `DsmViewerPainter` içindeki yapay `1.0 m` alt ölçek sınırı kaldırılarak küçük nesnelerin 3D ve Yan Kesit görünümlerinde ekranı tam doldurması sağlandı; Lambertian ışık gölgelendirmeli sürekli 3D yüzey ağı, taban eteği, `2/5/10/20 cm` dinamik ölçek çubuğu, `InspectorScreen` yakınlaştırma (`%75–%250`) ve `smallObject` için **`5 mm` (`0.005 m`) yüksek çözünürlüklü DSM** örneklemesi eklendi.
- **Arayüz Metin Çakışmaları & Türkçe Yazım Temizliği:** `ScanResultScreen` 3D önizleme kartındaki alt bilgi çubuğu çizim alanından ayrılarak `"İncelemek için dokunun"` + boyut metni ve ölçek çubuğu çakışması tamamen giderildi; `InspectorScreen`, `DashboardScreen`, `ScanResultScreen` satırlarına `Expanded`/`Flexible` + `TextOverflow.ellipsis` koruyucuları eklendi; `"Kırmataş / Road Base"` → `"Kırmataş / Temel Malzemesi"`, `"H:"` → `"Y:"`, CSV başlıkları `m³`/`m²` olarak düzeltildi.

---

## [1.1.0+3] - 2026-12-08

### Eklenenler (Added)
- **Küçük Nesne Tarama Modu (`ScanMode.smallObject`):** Yeni Tarama menüsüne küçük cisimler (5 cm – 1.5 m) için özel `Nesne Tarama` modu eklendi; `DsmVolumeEngine` içinde 1 cm DSM adımı ve 4–35 cm dar masa/zemin halkası, `ScanScreen` içinde 30–60 cm yakın çekim rehberi, sonuç ekranında litre (`L`) / `cm³` ve santimetre (`U×G×Y`) ölçü gösterimi ile `DsmViewerPainter` dinamik `10/20/50 cm` ölçek çubuğu eklendi.
- **5 Yaygın 3D Veri Formatında Dışa Aktarım (`Model3DExporter`):** Her tamamlanan tarama için çevrimdışı kapalı 3D ağ ve nokta bulutu üretimi: **OBJ** (Wavefront), **STL** (ikili CAD/3D yazıcı), **PLY** (RGB renkli mesh), **GLB** (ikili glTF 2.0) ve **XYZ** (`X Y Z R G B` nokta bulutu).
- **Tarama Verilerini Paylaşma:** `ScanResultScreen`, `DashboardScreen` ve `ProjectsScreen` üzerinden PDF, JSON veri paketi, 5 formatlı 3D dosyaları, CSV tablosu ve özet metnin sistem paylaşım menüsü (`share_plus`) ile tek dokunuşla paylaşılması.
- **Doğrudan Uygulama İçi PDF Görüntüleyici (`PdfPreviewScreen`):** Proje PDF ve tekil tarama PDF'leri oluşturulduğunda cihaza kaydedilip anında uygulama içinde açılır; proje kartındaki **PDF raporunu aç** satırına sonradan tıklandığında da doğrudan açılır, yazdırılır ve paylaşılır.
- **EG Tasarım ve Renk Skill — 4 Resmi Renk Paleti:** Ayarlar ekranına `Obsidyen & Kehribar`, `İsviçre & Vermilion`, `Nordik Kayrak & Petrol` ve `Orman Topo & Kum` (her biri Koyu + Açık modlu) canlı palet seçici eklendi ve kalıcı saklandı.
- **EG Skill Uyumlu Uygulama Resmi & İkonu:** `eg-gorsel-uretim` kurallarına uygun düz geometrik teknik vektör 3DTARA uygulama görseli üretildi (`assets/images/app_icon.png`, Android `mipmap-*` + `mipmap-anydpi-v26` uyarlanabilir ikon) ve üst çubuk ile ayarlar kartına yerleştirildi.
- **Otomatik Eski Sürüm Temizliği:** `scripts/build_app.ps1`, `AGENTS.md` ve `docs/MEMORY.md` güncellenerek her yeni derlemede `releases/` klasöründeki eski `.apk` sürümlerinin otomatik silinmesi sağlandı.

### Düzeltilenler (Fixed)
- **Bekleyen Taramalar ("Şimdi işle") Kilitlenme Hatası:** `ProcessingModal` ile `ScanResultScreen` arasındaki dialog kapanış yarış koşulu giderildi; modal kapanışı deterministik `try/finally` yönetimine alındı. Kuyruktan başlatılan işlemlerde `"Kuyrukta bırak ve çık"`, üst kapatma düğmesi (`X`) ve donanım geri tuşu desteği eklenerek kullanıcının ekranda sıkışması tamamen ortadan kaldırıldı.

### Kaldırılanlar (Removed)
- Kullanılmayan `lib/core/theme/app_theme.dart`, eski `android/app/src/main/res/drawable/ic_launcher.xml`, kullanılmayan `drift` / `sqlite3_flutter_libs` bağımlılıkları, `.idea/`, `tara3d.iml` ve eski APK sürümleri (`v1.0.0+1`, `v1.0.1+2`) temizlendi.

---

## [1.0.1+2] - 2026-12-08

### Eklenenler (Added)
- **Gerçek Canlı Kamera Bağlantısı:** `camera` ve `permission_handler` entegrasyonu ile `ScanScreen` içinde canlı arka kamera görüntüsü (`CameraPreview`), kamera izni akışı, canlı Y-düzlemi kenar/özellik noktası çıkarımı, hareket tabanlı kapsam takibi ve saha referans fotoğrafı kaydı.
- **Uçtan Uca Tarama → İşleme → Kalıcı Kayıt → İnceleme Akışı:** `ScanReconstructionPipeline` + `ProcessingModal` (`Sonra işle` destekli) + `AppStore` yerel JSON kalıcılığı ile yapılan her tarama anında cihazda saklanır, listede görünür ve 3D/Üst/Yan inceleyicide (Manuel Etek Düzenleyici dahil) açılabilir.
- **Tam Proje & Tarama CRUD:** Proje oluşturma, düzenleme, silme (bağlı taramaları koruma veya birlikte silme seçeneği), tarama yeniden adlandırma, projeye atama ve silme.
- **Ayarlar Bölümü (`SettingsScreen`):** Tema (`Koyu / Açık / Sistem`), dil (`Türkçe / English`), hacim/ağırlık birimleri, DSM ızgara çözünürlüğü (`5 cm / 10 cm`), eşyükselti aralığı, varsayılan malzeme, özel tedarikçi malzemesi ekleme/silme, wakelock tercihi, PDF imza varsayılanları ve yerel veri temizleme.
- **EG Çoklu Platform Tasarım Sistemi (`eg-tasarim/v3` — `obsidyen-kehribar`):** `Tasarım ve Renk Skill/design-tokens.json` kaynağından üretilen `EgTema`, `EgRenkler` (koyu + açık mod), `EgBosluk`, `EgYaricap` ve sade nötr Türkçe cümle düzeni (`AppStrings`).

### Değiştirilenler (Changed)
- Android uygulama ikonu (`ic_launcher.xml`) EG `obsidyen-kehribar` renk paletine hizalandı.
- PDF paylaşımı `Printing.sharePdf` ile gerçek sistem paylaşım menüsüne ve çekilen referans fotoğrafa bağlandı.

### Kaldırılanlar (Removed)
- `DemoDataSeeder` (`lib/core/storage/demo_data_seeder.dart`) kaldırıldı; uygulama artık varsayılan hazır dosyalar olmadan tamamen temiz açılır.

---

## [1.0.0+1] - 2026-12-08

### Eklenenler (Added)
- **Çekirdek Haritacılık Motoru:** RANSAC + OLS taban düzlemi (`BestFitPlaneCalculator`), 10 cm DSM hacim ve güvenilirlik motoru (`DsmVolumeEngine`), Rotating Calipers OBB ve Sutherland-Hodgman duvar kırpma (`GeometryUtils`), Marching Squares eşyükselti üreteci (`MarchingSquaresContourGenerator`), 16 yerleşik malzeme + özel yoğunluk ve birim dönüştürücü (`MaterialCatalogService`).
- **Native Köprüler:** `com.tara3d/ar_session` ve `com.tara3d/ar_telemetry` kanal sözleşmeleri, Swift ARKit/LiDAR eklentisi, Kotlin ARCore/Depth eklentisi ve C++ Dart FFI başlık/iskelet dosyaları.
- **Flutter Koyu Endüstriyel Arayüz:** Dashboard (haftalık KPI'lar + demo veri yükleyici), Canlı AR Tarama HUD'ı (2D mini harita, 10 sn manuel yedek, `3-2-1 HAZIRLAN`), 4 aşamalı işleme modalı (`wakelock_plus` + `SONRA İŞLE`), Sonuç Özeti, Etkileşimli 3D/ÜST/YAN İnceleyici + Manuel Etek Düzenleyici, Proje Yönetimi.
- **Raporlama:** 2 sayfalık vektörel PDF raporu, Toplu Proje PDF ve UTF-8 BOM Excel uyumlu CSV dışa aktarıcısı.
- **Doğrulama:** 5 analitik geometri şekli dahil 10 birim testi (`<%1` hata toleransı).
- **Proje Otomasyonu & Hafıza Sistemi:** `docs/` dokümantasyon seti (`MEMORY.md`, `CHANGELOG.md`, `ARCHITECTURE.md`, `DECISIONS.md`, `TODO.md`), `AGENTS.md` otomatik kural dosyası, `scripts/build_app.ps1` otomatik sürümleme ve APK derleme betiği (Türkçe klasör yolları için otomatik ASCII NTFS junction destekli), `releases/LATEST_BUILD.json`.
- **Android/iOS Runner & İlk Release APK:** `com.google.ar:core:1.45.0` bağlı Android runner, özel 3DTARA vektör uygulama ikonu (`ic_launcher.xml`), `AppVersion` sürüm göstergesi, gerçek `DsmVolumeEngine` ile hesaplanmış açılış demo verileri (`DemoDataSeeder`), `test/widget_test.dart` ve ilk kurulum paketi `releases/3DTARA-v1.0.0+1-release.apk` (`48.57 MB`).

### Düzeltilenler (Fixed)
- Asimetrik duvar sınırlarında (Duvara Yaslı Yarım Koni) yarı-açık ızgara kovası kaynaklı `%1.24` sapma, hücre merkezli simetrik IDW kot tahminiyle `<%1` altına indirildi.
