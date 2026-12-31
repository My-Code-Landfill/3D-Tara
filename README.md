# 3DTARA — Mobil 3D Yığın ve Kazı Hacim Ölçüm Uygulaması

Tamamen cihaz üzerinde (offline) çalışan, Flutter/Dart tabanlı gerçek zamanlı 3B tarama, DSM haritacılık, hacim, boyut ve tonaj ölçüm uygulaması.

## Hızlı Komutlar

```powershell
# Bağımlılıkları yükle
flutter pub get

# Statik analiz ve birim testleri
flutter analyze
flutter test

# Otomatik sürüm artır + test et + APK derle (releases/ altına kaydeder)
powershell -ExecutionPolicy Bypass -File .\scripts\build_app.ps1 -Bump build
```

## Proje Dokümantasyonu ve Hafıza

- [Proje Hafızası (MEMORY.md)](docs/MEMORY.md) — Güncel versiyon, son derlenen APK yolu ve teknik özet
- [Değişiklik Günlüğü (CHANGELOG.md)](docs/CHANGELOG.md) — Sürüm geçmişi
- [Sistem Mimarisi (ARCHITECTURE.md)](docs/ARCHITECTURE.md) — Katmanlar ve haritacılık boru hattı
- [Mimari Kararlar (DECISIONS.md)](docs/DECISIONS.md) — ADR kayıtları
- [Yol Haritası (TODO.md)](docs/TODO.md) — Planlanan özellikler
- [Otomatik Geliştirme Kuralları (AGENTS.md)](AGENTS.md) — Her değişiklik sonrası zorunlu iş akışı
