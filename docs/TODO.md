# 3DTARA — Yol Haritası ve Yapılacaklar (TODO)

## Tamamlananlar (v1.1.0)
- [x] Clean Architecture + Feature-First klasör yapısı
- [x] Çekirdek Haritacılık & Küçük Nesne Matematik Motoru (RANSAC+OLS, 1–10 cm DSM, OBB, Marching Squares, 16 Malzeme)
- [x] Küçük Nesne Tarama Modu (`ScanMode.smallObject` — santimetre & litre hassasiyeti)
- [x] Native ARKit (Swift), ARCore (Kotlin) ve C++ FFI köprü sözleşmeleri
- [x] EG Tasarım Sistemi — 4 Resmi Renk Paleti (`Obsidyen & Kehribar`, `İsviçre & Vermilion`, `Nordik Kayrak & Petrol`, `Orman Topo & Kum`) × Koyu & Açık tema
- [x] EG `eg-gorsel-uretim` kurallarına uygun uygulama görseli & uyarlanabilir Android ikonu (`assets/images/app_icon.png`, `mipmap-*`)
- [x] Gerçek canlı arka kamera önizlemesi (`camera` + `permission_handler`) ve uçtan uca tarama → işleme → inceleme akışı
- [x] Bekleyen taramalar ("Şimdi işle") güvenli iptal / kuyrukta bırakma ve yarış koşulu düzeltmesi
- [x] Uygulama içi doğrudan PDF görüntüleyici (`PdfPreviewScreen`) + Proje PDF tek dokunuşla açma
- [x] En çok kullanılan 5 3D veri formatında çevrimdışı dışa aktarım (`OBJ`, `STL`, `PLY`, `GLB`, `XYZ`) ve tarama verisi paylaşımı (`share_plus`)
- [x] Ayarlar ekranı (tema, 4 renk paleti, dil, birimler, DSM çözünürlüğü, özel malzemeler, imza varsayılanları, depolama)
- [x] Varsayılan hazır verisiz temiz başlangıç, kalıcı yerel depolama (`AppStore`) ve tam Tarama/Proje CRUD
- [x] 12 analitik/3D ihracat birim testi (`<%1` hata) + 2 UI/palet/kuyruk widget testi (14/14 geçti)
- [x] Proje hafıza sistemi (`docs/`), gereksiz dosya temizliği ve eski APK sürümlerini otomatik silen derleme hattı (`scripts/build_app.ps1`)
- [x] **Türkçe PDF Yazı Tipi Gömme:** `assets/fonts/Roboto-Regular.ttf` ve `Roboto-Bold.ttf` gömülerek tüm PDF görüntüleyicilerde `ğ, Ğ, ş, Ş, ı, İ, ö, Ö, ü, Ü, ç, Ç` karakterlerinin %100 kusursuz çizilmesi sağlandı.
- [x] **Yüksek Hassasiyetli Küçük Nesne 3D Motoru:** `5 mm` DSM çözünürlüğü, Lambertian gölgelendirmeli sürekli 3D ağ, otomatik yakın kadraj ve `InspectorScreen` yakınlaştırma kontrolleri.
- [x] **Canlı 3B Tarama (`ScanMode.liveScan` — v1.2.0+5):** `Nesne Tarama` altında gerçek zamanlı kamera RGB/siluet füzyonu, canlı hacim/boyut/alan hesabı, Kil (Clay) + Dokulu (Textured) + Yan Yana + Kafes 3B stüdyo görüntüleyici ve `LiveMesh3D` üzerinden doğrudan 5 format 3D ihracat.
- [x] **Genel Kod Denetimi & Tarama/İşleme Mantık Düzeltmeleri (v1.2.1+6):** Sağ-el 3B projeksiyon/backface culling düzeltmesi, gerçek kamera gözlemiyle işleme (`CapturedFrameObservation`), sabit kamera sahte dönme engeli, satır-uyarlamalı oda arka plan ayrımı, kuyruk disk kalıcılığı ve DSM/UI kenar durumu korumaları.
- [x] **Algısal CIE-Lab Nesne Algılama & İki Aşamalı Önce-Algıla-Sonra-Tara Motoru (v1.3.0+7):** Gölge-değişmez CIE-Lab segmentasyonu, `K=6` arka plan + GrabCut-benzeri `K=4` ön plan MRF, 2B bağlantılı bileşen izolasyonu + delik doldurma, dokunarak nesne seçme, `BoxFit.cover` 1:1 hizalama, DC-sıfırlanmış optik akış, asimetrik görsel kabuk oyması ve sahte oval/koni koruması.
- [x] Android Release APK (`v1.3.0+7`)

## Tamamlananlar (v1.4.0)
- [x] `Hakkında` sekmesi (site, katkıda bulunanlar, ürün bilgisi) eklendi.
- [x] Uygulama resmi beyaz arka planlı yeni tasarımla yenilendi.
- [x] **Proje Temizliği & Disk Arındırması (v1.4.0+9):** Kullanılmayan `flutter_riverpod`/`test` bağımlılıkları (32 geçişli paket), ölü `InMemoryOfflineRepository` sınıfı, `android/tara3d_android.iml`, `android/.kotlin/` ve geçici `build/` + `.dart_tool/flutter_build/` + `android/.gradle/` önbellekleri temizlendi (`717.46 MB` -> `57.68 MB`).

## Tamamlananlar (v1.5.0)
- [x] **Boş 3D Önizleme Kartı Düzeltmesi & Görsel Zenginleştirme (`ScanResultScreen`, `DashboardScreen`):** Sıfır yükseklikli `CustomPaint` düzen hatası düzeltildi; yatay döndürülebilir Kil|Dokulu ve DSM önizleme, teknik geometri şeridi, tarama listesi 3D küçük resimleri ve tekil PDF offscreen 3D görseli eklendi.
- [x] **Kapsamlı Uygulama Denetimi & İyileştirmeler:** `LiveMesh3D` önbellekleme, `DsmViewerPainter.shouldRepaint`, pinch-to-zoom, küçük nesne `2/5/10 cm` eşyükselti döngüsü, HUD taşma koruması, `AppStore` atomik kayıt + dosya temizliği ve diyalog `dispose` düzeltmeleri tamamlandı.
- [x] **Ölü Native İskelet & Gereksiz Dosya Temizliği:** `native/`, `lib/core/native/`, `ARScanPlugin.kt`, `ARScanPlugin.swift`, `com.google.ar:core` ve doğrudan `ffi` bağımlılığı kaldırıldı; `build/`, `.dart_tool/flutter_build/`, `android/.gradle/`, `android/.kotlin/` önbellekleri temizlendi (`APK: 55.63 MB`).

## Tamamlananlar (v1.6.0 – v1.6.1)
- [x] **Çalışma Alanı Becerileri (`.agents/skills/`):** 14 GitHub deposundan tekilleştirilmiş 44 `SKILL.md` dosyası yalnızca proje çalışma alanına kuruldu.
- [x] **Beceri Odaklı Kod Sadeleştirme (`ponytail-audit` / `code-simplifier`):** `local_database.dart`, ölü model/çeviri alanları ve yinelenen kamera/optik akış kodu (`CameraFrameDecoder` + `extractZeroMeanBands`) temizlendi.
- [x] **Mobil Tasarım Sertleştirmesi (`mobile-design`):** Tüm dokunma hedefleri ≥44dp, `HapticFeedback`, `Semantics`, 320px dar ekran taşma düzeltmesi, tam TR/EN yerelleştirme ve `23/23` test doğrulaması tamamlandı (`APK: 55.65 MB`).
- [x] **Kapsamlı Hata Denetimi & Çalışma Zamanı Sertleştirmesi (v1.6.1+12):** Kamera yaşam döngüsü kurtarma, "Tahmin Yapmama" koruması açıklarının kapatılması, yavaş yörünge alt-piksel hareket birikimi, `AppStore` atomik/yarış-güvenli kalıcılık, `CoverageMinimapPainter`/`InspectorScreen` `RangeError` korumaları, 5 diyalog `TextEditingController` yaşam döngüsü düzeltmesi, `MultiPage` proje PDF ve `24/24` test doğrulaması tamamlandı (`APK: 55.76 MB`).

## Tamamlananlar (v1.6.2)
- [x] **Flutter 3.50 Geçişi (v1.6.2+13):** Android derleme araçları yükseltildi, `ListTile` dokunma efekti hatası düzeltildi (`24/24` test, `APK: 58.13 MB`).

## Sıradaki Mühendislik Adımları (v1.6.2+)
- [ ] **Kalıcı Release İmza Anahtarı:** APK'lar debug anahtarıyla imzalanıyor; farklı bilgisayarlarda derlenen sürümler birbirinin üzerine kurulamıyor.
- [ ] **Flutter 3.50 Bilgi Notları:** Kullanımdan kalkan API kullanımlarını (21 not) gidermek; `build_app.ps1` bu notlar yüzünden `-SkipTests` olmadan duruyor.
- [ ] **Eklenti Güncellemeleri:** `camera_android_camerax`, `package_info_plus`, `share_plus`, `shared_preferences_android`, `wakelock_plus` için Built-in Kotlin destekli sürümlere geçmek.
- [ ] **Gerçek Donanım Derinlik Sensörü Entegrasyonu (İsteğe Bağlı):** İleride fiziksel LiDAR / ARCore Depth cihaz testleriyle donanım derinlik tamponlarının canlı kamera akışına entegre edilmesi.
- [ ] **SQLite Kalıcılık Geçişi (Büyük Nokta Bulutları):** Çok yüksek nokta sayılı (>100k nokta) taramalar için JSON yerine ikili/SQLite depolama optimizasyonu.
