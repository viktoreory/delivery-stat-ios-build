Add-Type -AssemblyName System.Drawing

$size = 1024
$bmp = New-Object System.Drawing.Bitmap($size, $size)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

# Background gradient
$bgRect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
$bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $bgRect,
    [System.Drawing.Color]::FromArgb(255, 17, 19, 16),
    [System.Drawing.Color]::FromArgb(255, 31, 39, 25),
    45.0
)
$g.FillRectangle($bgBrush, $bgRect)
$bgBrush.Dispose()

# Soft green glow
$glowPath = New-Object System.Drawing.Drawing2D.GraphicsPath
$glowPath.AddEllipse(470, -150, 760, 760)
$glowBrush = New-Object System.Drawing.Drawing2D.PathGradientBrush($glowPath)
$glowBrush.CenterColor = [System.Drawing.Color]::FromArgb(70, 155, 212, 74)
$glowBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 155, 212, 74))
$g.FillPath($glowBrush, $glowPath)
$glowBrush.Dispose()
$glowPath.Dispose()

# Subtle grid
$gridPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(16, 255, 255, 255), 2)
for ($i = 0; $i -le $size; $i += 96) {
    $g.DrawLine($gridPen, $i, 0, $i, $size)
    $g.DrawLine($gridPen, 0, $i, $size, $i)
}
$gridPen.Dispose()

# Route glow
$route = New-Object System.Drawing.Drawing2D.GraphicsPath
$route.StartFigure()
$route.AddBezier(184, 760, 300, 585, 375, 655, 470, 566)
$route.AddBezier(470, 566, 584, 453, 560, 386, 675, 342)
$route.AddBezier(675, 342, 754, 312, 792, 292, 842, 248)

$glowPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(44, 155, 212, 74), 100)
$glowPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$glowPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$glowPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$g.DrawPath($glowPen, $route)
$glowPen.Dispose()

$routePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 155, 212, 74), 38)
$routePen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$routePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$routePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$g.DrawPath($routePen, $route)
$routePen.Dispose()

# Start pin
$amber = [System.Drawing.Color]::FromArgb(255, 240, 180, 74)
$dark = [System.Drawing.Color]::FromArgb(255, 17, 19, 16)
$startHalo = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(55, 240, 180, 74))
$g.FillEllipse($startHalo, 112, 688, 144, 144)
$startHalo.Dispose()

$g.FillEllipse((New-Object System.Drawing.SolidBrush($dark)), 146, 722, 76, 76)
$amberPen = New-Object System.Drawing.Pen($amber, 14)
$g.DrawEllipse($amberPen, 146, 722, 76, 76)
$amberPen.Dispose()
$g.FillEllipse((New-Object System.Drawing.SolidBrush($amber)), 172, 748, 24, 24)

# Destination pin
$green = [System.Drawing.Color]::FromArgb(255, 155, 212, 74)
$destHalo = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(50, 155, 212, 74))
$g.FillEllipse($destHalo, 770, 176, 176, 176)
$destHalo.Dispose()
$g.FillEllipse((New-Object System.Drawing.SolidBrush($dark)), 806, 212, 104, 104)
$greenPen = New-Object System.Drawing.Pen($green, 16)
$g.DrawEllipse($greenPen, 806, 212, 104, 104)
$greenPen.Dispose()
$g.FillEllipse((New-Object System.Drawing.SolidBrush($green)), 838, 244, 40, 40)

# Midpoint pin
$g.FillEllipse((New-Object System.Drawing.SolidBrush($dark)), 434, 532, 68, 68)
$greenPen2 = New-Object System.Drawing.Pen($green, 12)
$g.DrawEllipse($greenPen2, 434, 532, 68, 68)
$greenPen2.Dispose()
$g.FillEllipse((New-Object System.Drawing.SolidBrush($green)), 456, 554, 24, 24)

$route.Dispose()
$g.Dispose()

# Flatten to an opaque 24-bit image so App Store validation does not reject an alpha channel.
$final = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$finalGraphics = [System.Drawing.Graphics]::FromImage($final)
$finalGraphics.DrawImageUnscaled($bmp, 0, 0)
$finalGraphics.Dispose()
$bmp.Dispose()

$output = Join-Path $PSScriptRoot '..\DeliveryStat\Assets.xcassets\AppIcon.appiconset\AppIcon.png'
$output = [System.IO.Path]::GetFullPath($output)
$final.Save($output, [System.Drawing.Imaging.ImageFormat]::Png)
$final.Dispose()

Write-Output "Wrote $output"
