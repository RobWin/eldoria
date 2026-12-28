# Batch resize for the asset overview page (Windows only, System.Drawing, nothing to install).
# -List: tab-separated file, one "source<TAB>target" per line. Longest side -> -Max px, JPEG quality -Quality,
# transparency flattened onto a neutral grey. Existing targets are skipped (cache).
param(
  [Parameter(Mandatory = $true)][string]$List,
  [int]$Max = 240,
  [int]$Quality = 68
)
Add-Type -AssemblyName System.Drawing
$jpeg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$params = New-Object System.Drawing.Imaging.EncoderParameters(1)
$params.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$Quality)
$grey = [System.Drawing.Color]::FromArgb(74, 77, 82)
$ok = 0; $bad = 0
foreach ($line in [System.IO.File]::ReadAllLines($List)) {
  if (-not $line) { continue }
  $parts = $line -split "`t"
  $src = $parts[0]; $dst = $parts[1]
  if (Test-Path -LiteralPath $dst) { continue }
  try {
    $img = [System.Drawing.Image]::FromFile($src)
    $scale = [Math]::Min(1.0, $Max / [Math]::Max($img.Width, $img.Height))
    $w = [Math]::Max(1, [int][Math]::Round($img.Width * $scale)); $h = [Math]::Max(1, [int][Math]::Round($img.Height * $scale))
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear($grey)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.DrawImage($img, 0, 0, $w, $h)
    $g.Dispose(); $img.Dispose()
    New-Item -ItemType Directory -Force -Path ([System.IO.Path]::GetDirectoryName($dst)) | Out-Null
    $bmp.Save($dst, $jpeg, $params)
    $bmp.Dispose()
    $ok++
  } catch {
    $bad++
    [Console]::Error.WriteLine("FAIL $src : $($_.Exception.Message)")
  }
}
Write-Output "resized=$ok failed=$bad"
