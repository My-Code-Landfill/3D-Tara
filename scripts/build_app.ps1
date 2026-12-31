<#
.SYNOPSIS
    3DTARA Otomatik Sürüm Artırma, Test, Analiz ve APK Derleme Betiği.

.DESCRIPTION
    Her değişiklik sonrası:
      1. pubspec.yaml ve lib/core/config/app_version.dart sürümünü artırır (isteğe bağlı: none | build | patch | minor | major)
      2. flutter analyze ve flutter test çalıştırır
      3. Android Release APK derler (flutter build apk --release)
      4. APK dosyasını releases/3DTARA-v<VERSION>+<BUILD>.apk olarak kopyalar
      5. Tam dosya yolunu, boyutunu (MB) ve SHA256 özetini ekrana ve releases/LATEST_BUILD.json dosyasına yazar.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\build_app.ps1 -Bump build
    powershell -ExecutionPolicy Bypass -File .\scripts\build_app.ps1 -Bump patch
    powershell -ExecutionPolicy Bypass -File .\scripts\build_app.ps1 -Bump none
#>
param(
    [ValidateSet("none", "build", "patch", "minor", "major")]
    [string]$Bump = "build",

    [switch]$SkipTests,

    [ValidateSet("release", "debug")]
    [string]$BuildMode = "release",

    [switch]$KeepPrevious
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $ProjectRoot

$PubspecPath = Join-Path $ProjectRoot "pubspec.yaml"
$AppVersionDartPath = Join-Path $ProjectRoot "lib\core\config\app_version.dart"
$ReleasesDir = Join-Path $ProjectRoot "releases"

# 1. Mevcut sürümü pubspec.yaml içinden oku
$pubspecContent = Get-Content -Path $PubspecPath -Raw -Encoding UTF8
if ($pubspecContent -notmatch "(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$") {
    throw "pubspec.yaml içinde 'version: X.Y.Z+N' biçimi bulunamadı."
}

$major = [int]$Matches[1]
$minor = [int]$Matches[2]
$patch = [int]$Matches[3]
$build = [int]$Matches[4]

switch ($Bump) {
    "build" { $build += 1 }
    "patch" { $patch += 1; $build += 1 }
    "minor" { $minor += 1; $patch = 0; $build += 1 }
    "major" { $major += 1; $minor = 0; $patch = 0; $build += 1 }
    "none"  { }
}

$semVer = "$major.$minor.$patch"
$fullVersion = "$semVer+$build"
$today = Get-Date -Format "yyyy-MM-dd"

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host " 3DTARA Derleme Boru Hattı — v$fullVersion" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

# 2. pubspec.yaml ve lib/core/config/app_version.dart senkronizasyonu
if ($Bump -ne "none") {
    $updatedPubspec = [regex]::Replace(
        $pubspecContent,
        "(?m)^version:\s*\d+\.\d+\.\d+\+\d+",
        "version: $fullVersion"
    )
    [System.IO.File]::WriteAllText($PubspecPath, $updatedPubspec, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[1/4] pubspec.yaml sürümü güncellendi -> $fullVersion" -ForegroundColor Green
} else {
    Write-Host "[1/4] Mevcut sürüm korunuyor -> $fullVersion" -ForegroundColor Yellow
}

$appVersionDart = @"
/// 3DTARA uygulama sürüm bilgisi.
/// Bu dosya `scripts/build_app.ps1` tarafından `pubspec.yaml` ile otomatik senkronize edilir.
class AppVersion {
  static const String semanticVersion = '$semVer';
  static const int buildNumber = $build;
  static const String fullVersion = '`$semanticVersion+`$buildNumber';
  static const String displayTag = 'v`$semanticVersion+`$buildNumber';
  static const String lastBuiltAt = '$today';
}
"@
[System.IO.File]::WriteAllText($AppVersionDartPath, $appVersionDart, (New-Object System.Text.UTF8Encoding($false)))

# 3. Statik analiz & Birim testleri
if (-not $SkipTests) {
    Write-Host "[2/4] flutter analyze çalıştırılıyor..." -ForegroundColor Cyan
    flutter analyze
    if ($LASTEXITCODE -ne 0) { throw "flutter analyze başarısız oldu." }

    Write-Host "[2/4] flutter test çalıştırılıyor..." -ForegroundColor Cyan
    flutter test
    if ($LASTEXITCODE -ne 0) { throw "flutter test başarısız oldu." }
} else {
    Write-Host "[2/4] Testler atlandı (-SkipTests)." -ForegroundColor Yellow
}

# 4. Android APK Derleme
# Not: Proje yolunda Türkçe/non-ASCII karakter varsa (örn. "Yeni klasör\Masaüstü"),
# Flutter gen_snapshot/impellerc ve Kotlin aynı-sürücü önbelleği için
# aynı sürücüde (C:\) geçici ASCII NTFS junction oluşturulur.
Write-Host "[3/4] Android APK ($BuildMode) derleniyor..." -ForegroundColor Cyan

$needsAsciiPath = $ProjectRoot -match "[^\x00-\x7F]"
$junctionPath = $null
$buildWorkDir = $ProjectRoot

if ($needsAsciiPath) {
    $junctionPath = Join-Path $env:TEMP "tara3d_ascii_build"
    if (Test-Path $junctionPath) {
        cmd /c "rmdir `"$junctionPath`"" | Out-Null
    }
    Write-Host "  -> Türkçe yol tespit edildi; geçici ASCII junction bağlanıyor: $junctionPath" -ForegroundColor DarkCyan
    cmd /c "mklink /J `"$junctionPath`" `"$ProjectRoot`"" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "ASCII junction oluşturulamadı: $junctionPath" }
    $buildWorkDir = $junctionPath
}

try {
    Push-Location $buildWorkDir
    if ($BuildMode -eq "release") {
        flutter build apk --release
        $sourceApk = Join-Path $ProjectRoot "build\app\outputs\flutter-apk\app-release.apk"
    } else {
        flutter build apk --debug
        $sourceApk = Join-Path $ProjectRoot "build\app\outputs\flutter-apk\app-debug.apk"
    }
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk başarısız oldu." }
} finally {
    Pop-Location
    if ($null -ne $junctionPath -and (Test-Path $junctionPath)) {
        cmd /c "rmdir `"$junctionPath`"" | Out-Null
    }
}
if (-not (Test-Path $sourceApk)) { throw "Derlenen APK dosyası bulunamadı: $sourceApk" }

# 5. releases/ klasörüne versiyonlu kopya ve meta veri üretimi
if (-not (Test-Path $ReleasesDir)) {
    New-Item -ItemType Directory -Path $ReleasesDir | Out-Null
}

$targetApkName = "3DTARA-v$fullVersion-$BuildMode.apk"
$targetApkPath = Join-Path $ReleasesDir $targetApkName
Copy-Item -Path $sourceApk -Destination $targetApkPath -Force

# Önceki app sürümlerini (.apk) otomatik temizle (yalnızca en güncel derleme kalır)
if (-not $KeepPrevious) {
    $oldApks = Get-ChildItem -Path $ReleasesDir -Filter "3DTARA-*.apk" -File |
        Where-Object { $_.FullName -ne $targetApkPath }
    foreach ($old in $oldApks) {
        Remove-Item -Path $old.FullName -Force
        Write-Host "  -> Eski sürüm silindi: $($old.Name)" -ForegroundColor DarkYellow
    }
}

$fileInfo = Get-Item $targetApkPath
$sizeMb = [math]::Round($fileInfo.Length / 1MB, 2)
$sha256 = (Get-FileHash -Path $targetApkPath -Algorithm SHA256).Hash

$latestMeta = [ordered]@{
    appName     = "3DTARA"
    version     = $fullVersion
    buildMode   = $BuildMode
    builtAt     = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    apkFileName = $targetApkName
    apkPath     = $targetApkPath
    sizeMB      = $sizeMb
    sha256      = $sha256
} | ConvertTo-Json -Depth 3

$metaPath = Join-Path $ReleasesDir "LATEST_BUILD.json"
[System.IO.File]::WriteAllText($metaPath, $latestMeta, (New-Object System.Text.UTF8Encoding($false)))

Write-Host ""
Write-Host "[4/4] DERLEME TAMAMLANDI!" -ForegroundColor Green
Write-Host "  Versiyon : v$fullVersion ($BuildMode)" -ForegroundColor White
Write-Host "  APK Yolu : $targetApkPath" -ForegroundColor Yellow
Write-Host "  Boyut    : $sizeMb MB" -ForegroundColor White
Write-Host "  SHA256   : $sha256" -ForegroundColor DarkGray
Write-Host "  Meta     : $metaPath" -ForegroundColor DarkGray
