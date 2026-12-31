# 3DTARA uygulama resmi üretici (beyaz zemin, canlı 3B tarama teması).
# Kullanım: powershell -ExecutionPolicy Bypass -File .\scripts\generate_icon.ps1
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot

function New-Icon([int]$size, [double]$art, [bool]$transparent) {
  $bmp = New-Object System.Drawing.Bitmap $size, $size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'
  $g.PixelOffsetMode = 'HighQuality'
  if ($transparent) { $g.Clear([System.Drawing.Color]::Transparent) }
  else { $g.Clear([System.Drawing.Color]::White) }
  $k = $size / 1024.0
  $g.TranslateTransform([single]($size / 2), [single]($size / 2))
  $g.ScaleTransform([single]($k * $art), [single]($k * $art))
  $g.TranslateTransform(-512, -512)

  $orange = [System.Drawing.Color]::FromArgb(232, 130, 28)
  $orangeD = [System.Drawing.Color]::FromArgb(196, 104, 16)
  $grey = [System.Drawing.Color]::FromArgb(120, 134, 150)
  $green = [System.Drawing.Color]::FromArgb(38, 160, 90)
  $dark = [System.Drawing.Color]::FromArgb(24, 28, 34)

  function P($x, $y) { New-Object System.Drawing.PointF ([single]$x), ([single]$y) }

  # Tarama vizör köşeleri
  $penV = New-Object System.Drawing.Pen $dark, 34
  $penV.StartCap = 'Round'; $penV.EndCap = 'Round'
  $a = 90; $b = 934; $l = 170
  foreach ($c in @(@($a,$a,1,1), @($b,$a,-1,1), @($a,$b,1,-1), @($b,$b,-1,-1))) {
    $g.DrawLine($penV, (P $c[0] ($c[1] + $c[3]*$l)), (P $c[0] $c[1]))
    $g.DrawLine($penV, (P $c[0] $c[1]), (P ($c[0] + $c[2]*$l) $c[1]))
  }

  # Eşyükselti elipsleri (taban)
  $penE = New-Object System.Drawing.Pen $grey, 18
  $g.DrawEllipse($penE, 190, 560, 644, 230)
  $g.DrawEllipse($penE, 285, 600, 454, 150)

  # Küp yüzleri (hafif dolgu) + kafes
  $top = @((P 512 215), (P 770 360), (P 512 505), (P 254 360))
  $left = @((P 254 360), (P 512 505), (P 512 805), (P 254 660))
  $right = @((P 770 360), (P 512 505), (P 512 805), (P 770 660))
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(40, 232, 130, 28))), $top)
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(70, 232, 130, 28))), $left)
  $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(105, 196, 104, 16))), $right)

  # Üst yüzde üçgen ağ (canlı 3B tarama)
  $penM = New-Object System.Drawing.Pen $orange, 7
  $g.DrawLine($penM, (P 383 287), (P 641 432))
  $g.DrawLine($penM, (P 641 287), (P 383 432))
  $g.DrawLine($penM, (P 512 215), (P 512 505))
  $g.DrawLine($penM, (P 254 360), (P 770 360))

  # Küp kenarları
  $penC = New-Object System.Drawing.Pen $orange, 34
  $penC.LineJoin = 'Round'; $penC.StartCap = 'Round'; $penC.EndCap = 'Round'
  $g.DrawPolygon($penC, @((P 512 215), (P 770 360), (P 770 660), (P 512 805), (P 254 660), (P 254 360)))
  $penC2 = New-Object System.Drawing.Pen $orangeD, 30
  $penC2.StartCap = 'Round'; $penC2.EndCap = 'Round'
  $g.DrawLine($penC2, (P 254 360), (P 512 505))
  $g.DrawLine($penC2, (P 770 360), (P 512 505))
  $g.DrawLine($penC2, (P 512 505), (P 512 805))

  # Köşe noktaları ve merkez
  $dotBrush = New-Object System.Drawing.SolidBrush $dark
  foreach ($pt in @((P 512 215), (P 770 360), (P 254 360))) {
    $g.FillEllipse($dotBrush, $pt.X - 22, $pt.Y - 22, 44, 44)
  }
  $g.FillEllipse((New-Object System.Drawing.SolidBrush $green), 512 - 34, 505 - 34, 68, 68)
  $g.Dispose()
  return $bmp
}

function Save-Png($bmp, $path) {
  $dir = Split-Path -Parent $path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

Save-Png (New-Icon 1024 1.0 $false) (Join-Path $root 'assets\images\app_icon.png')
$res = Join-Path $root 'android\app\src\main\res'
$sizes = @{ 'mdpi' = 48; 'hdpi' = 72; 'xhdpi' = 96; 'xxhdpi' = 144; 'xxxhdpi' = 192 }
foreach ($d in $sizes.Keys) {
  Save-Png (New-Icon $sizes[$d] 1.0 $false) (Join-Path $res "mipmap-$d\ic_launcher.png")
}
# Adaptive ön plan: güvenli alan için %62 ölçek, şeffaf
Save-Png (New-Icon 432 0.62 $true) (Join-Path $res 'drawable-xxxhdpi\ic_launcher_foreground.png')
Write-Host 'Uygulama resimleri üretildi.'
