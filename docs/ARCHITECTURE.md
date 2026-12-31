# 3DTARA — Sistem ve Yazılım Mimarisi

## 1. Katmanlı Mimari (Clean Architecture + Feature-First)

```mermaid
flowchart TD
    UI["Flutter Endüstriyel Arayüz\n(Dashboard, Live Scan HUD, Live 3D Studio, Inspector, Projects)"] --> STATE["AppStore\n(ChangeNotifier / Atomik Local JSON)"]
    UI --> MATH["Dart Çekirdek Matematik Motoru\n(CIE-Lab Segmentasyon, RANSAC+OLS, DSM, Live 3D Visual Hull+RGB, OBB, Marching Squares)"]
    UI --> REPORT["Raporlama & İhracat Katmanı\n(2 Sayfalık Vektörel PDF + 3D PNG, Proje PDF, CSV, OBJ/STL/PLY/GLB/XYZ)"]
    UI --> CAM["Canlı Kamera Akışı & Ortak Çözücü\n(camera + CameraFrameDecoder + BoxFit.cover 1:1 Hizalama)"]
```

## 2. Hesaplama Boru Hattı (Deterministik & Test Edilebilir)

1. **Ham Nokta Bulutu Girişi (`List<MeasuredPoint3D>`):** Her nokta $(x, y, z)$, gözlem sayısı, üçgenleme açısı, derinlik standart sapması, kamera mesafesi ve RGB rengini taşır.
2. **Duvar Kilidi Doğrulaması:** `againstWall` (1), `inCorner` (2), `inBay` (3) duvar kısıtları ($n_x x + n_y y + n_z z + d \ge 0$) eksik veya düşük güvenliyse ölçüm reddedilir.
3. **Referans Taban Düzlemi:** Etek dışındaki `0.5–1.5 m` zemin halkasından RANSAC + merkezlenmiş OLS ile $z_{\text{base}}(x,y) = ax + by + c$ çözülür; RMSE ve $\Delta V_{1\text{cm}}$ hesaplanır.
4. **2.5D DSM Izgarası (10 cm):** Hücre merkezine göre simetrik IDW kot tahmini + görünmeyen hücreler için IDW enterpolasyon (`unmeasured` etiketli).
5. **Hacim, Boyut & Güvenilirlik:**
   - $V_{\text{fill}} = \sum_{\Delta h > 0} \Delta h \cdot \Delta A$, $V_{\text{cut}} = \sum_{\Delta h < 0} |\Delta h| \cdot \Delta A$, $V_{\text{net}} = V_{\text{fill}} - V_{\text{cut}}$
   - Rotating Calipers ile Minimum Alanlı Çevreleyen Dikdörtgen (`lengthMeters × widthMeters`)
   - Hata yayılımı ile $\pm \Delta V$ ve 4 sınıflı güvenilirlik haritası
   - Marching Squares ile `0.25 / 0.50 / 1.0 m` eşyükselti eğrileri

## 3. Sürümleme & Derleme Otomasyonu

- Tek kaynak sürüm: `pubspec.yaml` (`version: X.Y.Z+N`) ve senkronize `lib/core/config/app_version.dart`.
- Derleme betiği: `scripts/build_app.ps1` → analiz + test + sürüm güncelleme + derleme + `releases/` klasörüne versiyonlu paket kopyalama.
