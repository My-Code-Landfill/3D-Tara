# 3DTARA — Mimari Karar Kayıtları (ADR)

## ADR-001: %100 Çevrimdışı (Offline-First) Cihaz İçi İşleme
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Şantiye, maden ve hafriyat sahalarında mobil internet bağlantısı kesintili veya yoktur; müşteri verilerinin buluta yüklenmesi gizlilik/maliyet engeli çıkarır.
- **Karar:** Tüm AR yakalama, C++ FFI fotogrametri, Dart DSM hacim hesabı, yerel SQLite/Drift depolama ve PDF/CSV raporlama tamamen cihaz üzerinde ve hesap zorunluluğu olmadan çalışır.

## ADR-002: RANSAC + Merkezlenmiş Ordinary Least Squares Taban Düzlemi
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Yığın eteği çevresinde taş, ot, kova veya ekipman kaynaklı aykırı noktalar bulunur ve arazi çoğunlukla eğimlidir.
- **Karar:** Etek dışındaki `0.5–1.5 m` zemin halkası deterministik tohumlu RANSAC ile temizlenir; kalan iç noktalara sayısal kararlılık için ortalama etrafında merkezlenmiş OLS uygulanır.

## ADR-003: Hücre Merkezli Simetrik IDW Kot Tahmini (Duvar Sınırı Sapma Düzeltmesi)
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Yarım açık `[x0, x0 + Δx)` ızgara kovalarının düz ortalaması, duvar (`x = 0`) gibi asimetrik sınırlarda sistematik yarım-örneklem kaymasına (`%1.24` hacim şişmesi) yol açtı.
- **Karar:** Yalnızca en az bir doğrudan nokta alan (`bucket.isNotEmpty`) hücrelerde, 3×3 komşuluktan `0.75 * Δx` yarıçapı içindeki noktalarla hücre merkezine `(cx, cy)` göre ters mesafe ağırlıklı (IDW) + medyan aykırı bastırmalı kot hesaplanır. Boş hücreler ise kesinlikle `unmeasured` kalır ve enterpolasyon aşamasına aktarılır.

## ADR-004: "Tahmin Yapmama" Koruması (Yetersiz Veri Reddi)
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Saha stok ve hakediş kararlarında eksik veriden uydurma hacim üretmek maddi zarar doğurur.
- **Karar:** Gerekli duvar kilidi eksikse, zemin halkası kapsama oranı `<%35` ise veya taranmamış yüzey `>%45` ise `ScanVerdict.insufficientData` döndürülür ve eksikliğin nedeni kullanıcıya açıkça raporlanır.

## ADR-005: EG Tasarım Sistemi (`obsidyen-kehribar`) ve Canlı Kamera Akışı
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Kullanıcının `Tasarım ve Renk Skill` klasöründeki `design-tokens.json` tek doğru kaynak olarak tanımlandı; ayrıca sahada tarama yapılırken gerçek kamera görüntüsünün görülmesi ve hazır demo dosyalarının kaldırılması istendi.
- **Karar:** Tüm arayüz bileşenleri `EgTema`/`EgRenkler` (koyu + açık mod), `EgBosluk` ve `EgYaricap` tokenlarına taşındı; `DemoDataSeeder` kaldırılarak kalıcı `AppStore` eklendi; `ScanScreen` gerçek `CameraPreview` + canlı Y-düzlemi gradyan özellik çıkarımı ve tam tarama → işleme → inceleme akışına bağlandı.

## ADR-006: Küçük Nesne Tarama, 5 Formatlı 3D Dışa Aktarım, Uygulama İçi PDF ve Otomatik Eski APK Temizliği
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Büyük yığın/kazı ölçümlerine ek olarak masaüstü/atölye ölçeğinde küçük nesnelerin taranması, 3D modellerin evrensel CAD/3D yazılımlarına aktarılması, proje PDF'lerinin uygulama içinden tek dokunuşla açılması, tüm EG renk paletlerinin sunulması ve `releases/` klasöründe eski APK yığılmasının önlenmesi istendi.
- **Karar:** `ScanMode.smallObject` (`1 cm` DSM, dar zemin halkası, L/cm gösterimi) eklendi; `Model3DExporter` ile %100 çevrimdışı kapalı üçgen ağı/nokta bulutu üretilerek 5 format (`OBJ`, binary `STL`, RGB `PLY`, binary glTF 2.0 `GLB`, `XYZ`) ve `share_plus` paylaşımı sağlandı; `PdfPreviewScreen` ile doğrudan uygulama içi PDF görüntüleme eklendi; `EgPaletteId` ile 4 resmi EG renk paleti ve `eg-gorsel-uretim` kurallı uygulama ikonu entegre edildi; `scripts/build_app.ps1` her başarılı derlemede önceki `.apk` sürümlerini otomatik silecek şekilde güncellendi.

## ADR-007: Gerçek Zamanlı Canlı 3B Tarama (Kil + Renkli Dokulu Kapalı Üçgen Ağı)
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Kullanıcı, `Nesne Tarama` modunun hemen altında, kamera ile nesneyi tararken gerçek zamanlı 3B hesaplama yapan ve hem mat gri Kil (Clay) hem de gerçek kamera renkleriyle Dokulu (Textured) 3B model oluşturan canlı bir tarama deneyimi istedi. 2.5D üstten yükseklik haritası (`z(x, y)`) dikey yan yüzlere ve 360° dikey renklendirmeye sahip heykelsi nesneleri tam temsil edemez.
- **Karar:** `ScanMode.liveScan` altında `Live3DReconstructionEngine` ve kapalı manifold `LiveMesh3D` veri modeli oluşturuldu. Motor, canlı `YUV420`/`BGRA8888` kamera karelerinden gerçek RGB ve ön plan siluetini çıkarır, yatay optik akışla 360° silindirik-radyal görsel kabuk + fotometrik kabartma + gerçek RGB doku füzyonu yapar ve her karede Diverjans Teoremi ile kesin kapalı-ağ hacmini hesaplar. `Live3DMeshPainter`, `ui.Vertices.raw` ile GPU hızlandırmalı Gouraud gölgelendirme sunarak Kil, Dokulu, Yan Yana (Kil | Dokulu) ve Kafes görünümlerini 60 FPS çizer; `<%35` 360° kapsamda "Tahmin Yapmama" kuralı gereği `ScanVerdict.insufficientData` döner.

## ADR-008: İki Aşamalı Algısal CIE-Lab Nesne Algılama & Kilitli Takip Hattı
- **Durum:** Kabul Edildi (2026-12-08)
- **Bağlam:** Tek-eşikli RGB kenar farkı yöntemi masa gölgelerini nesneye ekliyor, dağınık odalardaki raf/klavye gibi parçaları satır bazında nesneyle birleştiriyor, düşük kontrastta sahte elips üretiyor ve `CameraPreview`'daki `BoxFit.cover` kırpması nedeniyle HUD konturunu ekrandaki nesneden kaydırıyordu. Ayrıca nesne doğrulanmadan 3B işlemeye başlamak başlangıç açısını arka planla kirletiyordu.
- **Karar:** Sınıf-bağımsız (her türlü bilinmeyen nesne için çalışan) %100 çevrimdışı `ObjectSegmentationEngine` + `ObjectDetectionTracker` oluşturuldu: (1) 2×2 kutu-ortalamalı + `BoxFit.cover` 1:1 görünür kırpmalı `64×80` kare çözümü, (2) CIE-Lab renk uzayında `ratio = (L*+16)/(bgL*+16)` ölçekli kroma değişmezliğiyle masa gölgesi eleme, (3) `K=6` arka plan + GrabCut-benzeri `K=4` ön plan MRF + 2B 4-komşulu BFS bağlantılı bileşen izolasyonu ve iç delik doldurma, (4) 4 ardışık kararlı karede (`IoU ≥ 0.52`) nesne kilidi ve tarama boyunca takip-kaybı koruması (`trackingLost` anında 3B füzyon duraklatılır), (5) DC-sıfırlanmış 3-bantlı optik akış ve asimetrik sol/sağ görsel kabuk oyması.

## ADR-009: Etkileşimli 3D Önizleme Düzeltmesi, Offscreen PDF 3D Render ve Ölü Native İskelet Temizliği
- **Durum:** Kabul Edildi (2026-12-17)
- **Bağlam:** `ScanResultScreen` içindeki `CustomPaint` önizleme kartı `Row` içinde sıkı yükseklik almadığı için boş görünüyordu; ayrıca kullanıcı tarama listesinde görsel önizleme, sonuç kartında döndürülebilir 3D görünüm ve projede kullanılmayan iskelet kodların tamamen kaldırılmasını istedi.
- **Karar:** `ScanResultScreen` önizleme kartı `CrossAxisAlignment.stretch` + `Stack(fit: StackFit.expand)` + `SizedBox.expand()` ile düzeltildi, yatay sürükleme ile döndürme, teknik geometri özeti ve tekil PDF Sayfa 1 için offscreen PNG 3D render eklendi. `DashboardScreen` kartlarına canlı 3D/DSM küçük önizlemeleri eklendi. Çalışan uygulama akışına bağlı olmayan `native/`, `lib/core/native/`, `ARScanPlugin.kt`, `ARScanPlugin.swift` ve `com.google.ar:core` / `ffi` bağımlılıkları tamamen kaldırılarak saf Dart modelleri `processing_progress.dart` ve `scan_telemetry.dart` dosyalarına taşındı.

## ADR-010: Çalışma Alanı Becerileri (`.agents/skills/`) ve Beceri Tabanlı Kod/Mobil Sertleştirme
- **Durum:** Kabul Edildi (2026-12-17)
- **Bağlam:** Geliştirme kalitesini standartlaştırmak için seçilen 14 GitHub beceri deposunun yalnızca bu çalışma alanına kurulması ve kod tabanının bu beceriler (`ponytail-audit`, `code-simplifier`, `simplify-codebase`, `mobile-design`, `test-value`) ışığında sadeleştirilip sertleştirilmesi istendi.
- **Karar:** 44 adet tekilleştirilmiş `SKILL.md` yalnızca `.agents/skills/` altına yerleştirildi (harici proxy/bağımlılık kurulmadı). Tek implementasyonlu `local_database.dart` ve ölü model/çeviri sembolleri silindi, yinelenen kamera/optik akış kodu `CameraFrameDecoder` ve `Live3DReconstructionEngine.extractZeroMeanBands` içinde birleştirildi, dokunma hedefleri ≥44dp + `HapticFeedback` + `Semantics` + tam TR/EN yerelleştirme + 320px dar ekran koruması uygulandı.

## ADR-011: Flutter 3.50 ve Gradle 9 Derleme Hattına Geçiş
- **Durum:** Uygulandı (2026-12-31)
- **Bağlam:** Derleme bilgisayarında Flutter `3.50.3` ve JDK `25` kurulu. Bu Flutter sürümü Gradle `8.3` / AGP `8.1.0` / Kotlin `2.1.20` ile derlemeyi reddediyor.
- **Karar:** Flutter `3.50.3` şablonundaki sürümlere geçildi: Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`, Java `17`. Flutter `3.27.1` ile derleme artık desteklenmez.
