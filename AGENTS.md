---
description: 3DTARA projesi için zorunlu geliştirme, hafıza güncelleme, otomatik sürümleme ve APK derleme kuralları.
---

# 3DTARA Proje Otomasyon ve Hafıza Kuralları (ALWAYS ON)

Bu çalışma alanında (`3DTARA`) yapılan **HER kod veya konfigürasyon değişikliğinden sonra** aşağıdaki adımlar eksiksiz uygulanmalıdır:

## 1. Oturum Başlangıcı (Bağlam Yükleme)
- Çalışmaya başlamadan önce güncel durumu görmek için [docs/MEMORY.md](docs/MEMORY.md) ve gerekirse [docs/TODO.md](docs/TODO.md) dosyalarını oku.

## 2. Her Değişiklikten Sonra Zorunlu Kontrol Listesi
Her anlamlı özellik, hata düzeltmesi veya refactor işlemi tamamlandığında sırasıyla şunları yap:

1. **Kod Kalitesi & Testler:**
   - `flutter analyze` çalıştır — **0 hata ve 0 uyarı** olmadan devam etme.
   - `flutter test` çalıştır — tüm haritacılık ve geometri testleri (`<%1` hata toleransı) geçmelidir.
2. **Otomatik Versiyon Artırma, Eski Sürüm Temizliği ve App (APK) Derleme:**
   - `scripts/build_app.ps1` betiğini çalıştır (`-Bump build` veya özellik eklendiyse `-Bump patch` / `-Bump minor`):
     ```powershell
     powershell -ExecutionPolicy Bypass -File .\scripts\build_app.ps1 -Bump build
     ```
   - Bu betik `pubspec.yaml` ve `lib/core/config/app_version.dart` sürümlerini senkronize artırır, `flutter analyze` + `flutter test` çalıştırır, Android APK derler, `releases/3DTARA-v<VERSION>+<BUILD>-release.apk` yoluna kopyalar ve **`releases/` klasöründeki tüm önceki `.apk` sürümlerini otomatik olarak siler** (yalnızca en güncel sürüm saklanır).
3. **Hafıza ve Dokümantasyon Güncellemesi (ZORUNLU):**
   - `docs/MEMORY.md`: Güncel versiyonu, son derlenen app dosya yolunu, tarihini, silinen eski sürümleri, eklenen modülleri ve yeni öğrenilen teknik notları güncelle.
   - `docs/CHANGELOG.md`: Yeni versiyon başlığı altına yapılan değişiklikleri (`Added` / `Changed` / `Fixed`) ekle.
   - `docs/TODO.md`: Tamamlanan maddeleri `[x]` işaretle, ortaya çıkan yeni görevleri ekle.
   - Mimari veya algoritma kararı değiştiyse `docs/ARCHITECTURE.md` ve `docs/DECISIONS.md` (yeni ADR) dosyalarını güncelle.
4. **Kullanıcıya Sonuç Raporu:**
   - Yanıtının sonunda **mutlaka** şu 3 bilgiyi açıkça ve tıklanabilir linkle göster:
     - **Yeni App Versiyonu:** `vX.Y.Z+N`
     - **Derlenen App Dosyası Yolu:** `[3DTARA-vX.Y.Z+N.apk](file:///.../releases/3DTARA-vX.Y.Z+N.apk)` (boyut ve SHA256 ile)
     - **Güncellenen Hafıza Dosyaları:** `docs/MEMORY.md`, `docs/CHANGELOG.md`, `docs/TODO.md`

## 3. Kod Standartları
- Tüm matematik algoritmaları deterministik, null-safe ve unit testli olmalıdır.
- "Tahmin Yapmama" koruması asla gevşetilmemelidir (eksik duvar/zemin verisinde `ScanVerdict.insufficientData`).
- Uygulama %100 çevrimdışı (offline) kalmalıdır; zorunlu bulut/hesap bağımlılığı eklenmez.
