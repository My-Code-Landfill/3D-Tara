/// 3DTARA uygulama sürüm bilgisi.
/// Bu dosya scripts/build_app.ps1 tarafından pubspec.yaml ile otomatik senkronize edilir.
class AppVersion {
  static const String semanticVersion = '1.6.1';
  static const int buildNumber = 12;
  static const String fullVersion = '$semanticVersion+$buildNumber';
  static const String displayTag = 'v$semanticVersion+$buildNumber';
  static const String lastBuiltAt = '2026-12-17';
}