# Rebuild the iOS app icon from the supplied source. The original JPEG is excluded from the app target.
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
$assets = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..\Assets")).Path
$source = Join-Path $assets "AppIcon-source.jpg"
$target = Join-Path $assets "Art.xcassets\AppIcon.appiconset\Icon.png"
$image = [System.Drawing.Image]::FromFile($source)
$bitmap = [System.Drawing.Bitmap]::new(1024, 1024, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$edges = [System.Drawing.Imaging.ImageAttributes]::new()
try {
    if ($image.Width -ne $image.Height) { throw "Expected a square app icon" }
    $graphics.Clear([System.Drawing.Color]::White)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    # Sample the full source regardless of its DPI. Mirror edge pixels during bicubic resampling.
    $edges.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)
    $bounds = [System.Drawing.Rectangle]::new(0, 0, $bitmap.Width, $bitmap.Height)
    $graphics.DrawImage($image, $bounds, 0, 0, $image.Width, $image.Height,
        [System.Drawing.GraphicsUnit]::Pixel, $edges)
    $bitmap.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
    $edges.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
    $image.Dispose()
}
