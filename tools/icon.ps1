# Rebuild the iOS app icon from the supplied source. The original JPEG is excluded from the app target.
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
$assets = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..\Assets")).Path
$source = Join-Path $assets "AppIcon-source.jpg"
$target = Join-Path $assets "Art.xcassets\AppIcon.appiconset\Icon.png"
$image = [System.Drawing.Image]::FromFile($source)
$bitmap = [System.Drawing.Bitmap]::new(1024, 1024, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
try {
    if ($image.Width -ne $image.Height) { throw "Expected a square app icon" }
    $graphics.Clear([System.Drawing.Color]::White)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.DrawImage($image, 0, 0, 1024, 1024)
    $bitmap.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
    $graphics.Dispose()
    $bitmap.Dispose()
    $image.Dispose()
}
