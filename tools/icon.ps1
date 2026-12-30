# Original open-book / last light icon. Render in 24-bit RGB for the iOS asset catalog.
Add-Type -AssemblyName System.Drawing
$canvas = [System.Drawing.Bitmap]::new(1024,1024,[System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [System.Drawing.Graphics]::FromImage($canvas)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
function Get-InkColor([string] $code) { return [System.Drawing.ColorTranslator]::FromHtml($code) }
function New-IconWash([string] $top,[string] $base) {
    return [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        [System.Drawing.Rectangle]::new(0,0,1024,1024),(Get-InkColor $top),(Get-InkColor $base),90.0)
}
$g.FillRectangle((New-IconWash '#112534' '#00606A'),0,0,1024,1024)
$sun = [System.Drawing.SolidBrush]::new((Get-InkColor '#FF6641'))
$g.FillEllipse($sun,310,166,404,404)
function Add-Page([int] $y, [int] $edge, [string] $color) {
    $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $p.StartFigure()
    $p.AddBezier(170,$edge,306,($edge-15),424,($y-70),512,$y)
    $p.AddBezier(512,$y,600,($y-70),718,($edge-15),854,$edge)
    $p.AddLine(854,$edge,854,($edge+110))
    $p.AddBezier(854,($edge+110),722,($edge+98),599,($y+40),512,($y+111))
    $p.AddBezier(512,($y+111),425,($y+40),302,($edge+98),170,($edge+110))
    $p.CloseFigure()
    $g.FillPath([System.Drawing.SolidBrush]::new((Get-InkColor $color)),$p)
    $p.Dispose()
}
Add-Page 717 566 '#5AC6C0'
Add-Page 570 419 '#FFF4D8'
$g.Dispose()
$canvas.Save((Join-Path $PSScriptRoot '../Assets/Art.xcassets/AppIcon.appiconset/Icon.png'),[System.Drawing.Imaging.ImageFormat]::Png)
$canvas.Dispose()
