# Image compositing for the RobelioR sample reviews (Windows PowerShell, System.Drawing). Render outputs only;
# the concept sheets are read from .local/concept/robelior (gitignored) via a PNG conversion in .local, never committed.
#   contact  <out.png> <cols> <cellW> <cellH> <img1> <label1> [<img2> <label2> ...]
#   compare  <out.png> <mine.png> <sheet.png> <x> <y> <w> <h> <titleMine> <titleSheet>
param([string]$Mode, [string]$Out, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
Add-Type -AssemblyName System.Drawing
function Open($p) { [System.Drawing.Image]::FromFile((Resolve-Path $p).Path) }
function Fit($g, $img, $x, $y, $w, $h) {
  $r = [Math]::Min($w / $img.Width, $h / $img.Height); $nw = $img.Width * $r; $nh = $img.Height * $r
  $g.DrawImage($img, $x + ($w - $nw) / 2, $y + ($h - $nh) / 2, $nw, $nh)
}
$font = New-Object System.Drawing.Font('Segoe UI', 15, [System.Drawing.FontStyle]::Bold)
$white = [System.Drawing.Brushes]::White
$dark = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24, 28, 40))
function NewBmp($w, $h) {
  $b = New-Object System.Drawing.Bitmap($w, $h); $g = [System.Drawing.Graphics]::FromImage($b)
  $g.InterpolationMode = 'HighQualityBicubic'; $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAlias'
  $g.Clear([System.Drawing.Color]::FromArgb(24, 28, 40)); return @($b, $g)
}
$outPath = Join-Path (Get-Location) $Out
if ($Mode -eq 'contact') {
  $cols = [int]$Rest[0]; $cw = [int]$Rest[1]; $ch = [int]$Rest[2]; $items = $Rest[3..($Rest.Length - 1)]
  $n = $items.Length / 2; $rows = [Math]::Ceiling($n / $cols); $lab = 34
  $b, $g = NewBmp ($cols * $cw) ($rows * ($ch + $lab))
  for ($i = 0; $i -lt $n; $i++) {
    $cx = ($i % $cols) * $cw; $cy = [Math]::Floor($i / $cols) * ($ch + $lab)
    $img = Open $items[2 * $i]; Fit $g $img $cx ($cy + $lab) $cw $ch; $img.Dispose()
    $g.DrawString($items[2 * $i + 1], $font, $white, $cx + 8, $cy + 4)
  }
  $b.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
}
elseif ($Mode -eq 'compare') {
  $mine = Open $Rest[0]; $sheet = Open $Rest[1]
  $rect = New-Object System.Drawing.Rectangle([int]$Rest[2], [int]$Rest[3], [int]$Rest[4], [int]$Rest[5])
  $crop = ([System.Drawing.Bitmap]$sheet).Clone($rect, $sheet.PixelFormat)
  $h = 760; $lab = 36
  $wm = [int]($mine.Width * $h / $mine.Height); $wc = [int]($crop.Width * $h / $crop.Height)
  $b, $g = NewBmp ($wm + $wc + 30) ($h + $lab)
  $g.DrawImage($mine, 10, $lab, $wm, $h); $g.DrawImage($crop, 20 + $wm, $lab, $wc, $h)
  $g.DrawString($Rest[6], $font, $white, 12, 4); $g.DrawString($Rest[7], $font, $white, 22 + $wm, 4)
  $b.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
}
