# Crea LiveTools\LiveTools.ico e LiveTools\LiveTools.exe (avvio della GUI con icona).
# Usa solo strumenti gia' presenti in Windows (System.Drawing e il compilatore C# di .NET 4).
# Uso: powershell -NoProfile -ExecutionPolicy Bypass -File build\crea-exe.ps1

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$here = $PSScriptRoot
$out  = Join-Path (Split-Path $here -Parent) 'LiveTools'
$ico  = Join-Path $out 'LiveTools.ico'
$exe  = Join-Path $out 'LiveTools.exe'

# ------------------------------------------------------------------ disegno icona
function New-IconBitmap([int]$s) {
    $bmp = New-Object Drawing.Bitmap($s, $s, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::Transparent)
    $f = $s / 256.0
    # fondo: quadrato arrotondato scuro
    $r = 48 * $f; $m = 8 * $f; $w = $s - 2 * $m
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddArc($m, $m, $r, $r, 180, 90); $path.AddArc($m + $w - $r, $m, $r, $r, 270, 90)
    $path.AddArc($m + $w - $r, $m + $w - $r, $r, $r, 0, 90); $path.AddArc($m, $m + $w - $r, $r, $r, 90, 90)
    $path.CloseFigure()
    $bg = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.PointF(0, 0)), (New-Object Drawing.PointF(0, $s)),
        [Drawing.Color]::FromArgb(48, 52, 62), [Drawing.Color]::FromArgb(22, 24, 30))
    $g.FillPath($bg, $path)
    # tastiera: 5 tasti bianchi + 3 neri
    $kx = 36 * $f; $ky = 112 * $f; $kw = 184 * $f; $kh = 108 * $f
    $n = 5; $ww = $kw / $n
    $white = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(245, 245, 240))
    $gap = [math]::Max(1, 4 * $f)
    for ($i = 0; $i -lt $n; $i++) { $g.FillRectangle($white, [float]($kx + $i * $ww + $gap / 2), [float]$ky, [float]($ww - $gap), [float]$kh) }
    $black = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(22, 24, 30))
    $bw = $ww * 0.6; $bh = $kh * 0.6
    foreach ($i in 1, 2, 4) { $g.FillRectangle($black, [float]($kx + $i * $ww - $bw / 2), [float]$ky, [float]$bw, [float]$bh) }
    # spia LIVE verde in alto
    $green = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(46, 204, 113))
    $d = 52 * $f
    $g.FillEllipse($green, [float](128 * $f - $d / 2), [float](42 * $f), [float]$d, [float]$d)
    if ($s -ge 48) {
        $ring = New-Object Drawing.Pen([Drawing.Color]::FromArgb(110, 46, 204, 113), [float](8 * $f))
        $d2 = 80 * $f
        $g.DrawArc($ring, [float](128 * $f - $d2 / 2), [float](28 * $f), [float]$d2, [float]$d2, 200, 140)
    }
    $g.Dispose()
    return $bmp
}

# ICO: BMP 32 bit per 16-48 px (compatibile con tutto), PNG per 256 px
function Get-DibBytes($bmp) {
    $s = $bmp.Width
    $ms = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter($ms)
    $bw.Write([int]40); $bw.Write([int]$s); $bw.Write([int]($s * 2)); $bw.Write([int16]1); $bw.Write([int16]32)
    $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0)
    for ($y = $s - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $s; $x++) { $c = $bmp.GetPixel($x, $y); $bw.Write([byte]$c.B); $bw.Write([byte]$c.G); $bw.Write([byte]$c.R); $bw.Write([byte]$c.A) } }
    $maskRow = [int]([math]::Ceiling($s / 32.0) * 4)
    $bw.Write((New-Object byte[] ($maskRow * $s)))
    $bw.Flush(); return ,$ms.ToArray()
}
$sizes = 16, 24, 32, 48, 256
$images = foreach ($s in $sizes) {
    $b = New-IconBitmap $s
    if ($s -eq 256) { $ms = New-Object IO.MemoryStream; $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png); , $ms.ToArray() }
    else { , (Get-DibBytes $b) }
    if ($s -eq 256) { $b.Save((Join-Path $here 'anteprima-icona.png'), [Drawing.Imaging.ImageFormat]::Png) }
    $b.Dispose()
}
$fs = [IO.File]::Create($ico); $bw = New-Object IO.BinaryWriter($fs)
$bw.Write([int16]0); $bw.Write([int16]1); $bw.Write([int16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $len = $images[$i].Length
    $bw.Write([byte]($s % 256)); $bw.Write([byte]($s % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([int16]1); $bw.Write([int16]32); $bw.Write([int]$len); $bw.Write([int]$offset)
    $offset += $len
}
foreach ($img in $images) { $bw.Write([byte[]]$img) }
$bw.Close()
Write-Host "Icona: $ico"

# ------------------------------------------------------------------ compilazione
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ "/out:$exe" "/win32icon:$ico" "/win32manifest:$(Join-Path $here 'LiveTools.manifest')" /reference:System.Windows.Forms.dll "$(Join-Path $here 'LiveToolsLauncher.cs')"
if ($LASTEXITCODE -ne 0) { throw "compilazione fallita ($LASTEXITCODE)" }
Write-Host "Eseguibile: $exe"
