# Converts the private concept sheets (webp, gitignored in .local/concept/robelior) to PNG next to the renders
# (.local/robelior-compare/sheet-<name>.png, also gitignored) so robelior_compose.ps1 can crop them. Run from the repo root.
Add-Type -AssemblyName PresentationCore
New-Item -ItemType Directory -Force .local/robelior-compare | Out-Null
foreach ($n in 'mountain', 'volcano', 'overview') {
  $in = (Resolve-Path ".local/concept/robelior/landscape-$n.webp").Path
  $fs = [System.IO.File]::OpenRead($in)
  $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create($fs, 'PreservePixelFormat', 'OnLoad')
  $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
  $enc.Frames.Add($dec.Frames[0])
  $out = Join-Path (Get-Location) ".local/robelior-compare/sheet-$n.png"
  $o = [System.IO.File]::Create($out); $enc.Save($o); $o.Close(); $fs.Close()
}
