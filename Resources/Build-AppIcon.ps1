#Requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
# Original OsamkaOS icon: a blue open O and a fast diagonal stroke.
# Multiple resolutions for Explorer, title bar and taskbar.
$sizes=@(16,24,32,48,64,128,256)
$images=@()
foreach ($size in $sizes) {
    $bmp=New-Object System.Drawing.Bitmap($size,$size,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g=[Drawing.Graphics]::FromImage($bmp)
    $stream=New-Object IO.MemoryStream
    $ring=$null;$stroke=$null;$bg=$null;$outline=$null;$shape=$null
    try {
        $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.ScaleTransform($size/256.0,$size/256.0)
        $shape=New-Object Drawing.Drawing2D.GraphicsPath
        $shape.AddArc(8,8,56,56,180,90)
        $shape.AddArc(192,8,56,56,270,90)
        $shape.AddArc(192,192,56,56,0,90)
        $shape.AddArc(8,192,56,56,90,90)
        $shape.CloseFigure()
        $bg=New-Object Drawing.Drawing2D.LinearGradientBrush([Drawing.Rectangle]::new(0,0,256,256),[Drawing.Color]::FromArgb(19,42,76),[Drawing.Color]::FromArgb(5,14,30),45)
        $g.FillPath($bg,$shape)
        $outline=New-Object Drawing.Pen([Drawing.Color]::FromArgb(65,118,180),4)
        $g.DrawPath($outline,$shape)
        $ring=New-Object Drawing.Pen([Drawing.Color]::FromArgb(32,140,255),28)
        $ring.StartCap=[Drawing.Drawing2D.LineCap]::Flat
        $ring.EndCap=[Drawing.Drawing2D.LineCap]::Flat
        $g.DrawArc($ring,49,49,158,158,37,286)
        $stroke=New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(100,224,255))
        $g.FillPolygon($stroke,[Drawing.PointF[]]@([Drawing.PointF]::new(139,47),[Drawing.PointF]::new(204,47),[Drawing.PointF]::new(156,116),[Drawing.PointF]::new(190,116),[Drawing.PointF]::new(114,211),[Drawing.PointF]::new(137,142),[Drawing.PointF]::new(102,142)))
        $bmp.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
        $images+=,[byte[]]$stream.ToArray()
    } finally {
        foreach($obj in @($outline,$shape,$bg,$ring,$stroke,$g,$bmp,$stream)){if($null -ne $obj){$obj.Dispose()}}
    }
}
$file=[IO.File]::Open($Output,[IO.FileMode]::Create)
$writer=New-Object IO.BinaryWriter($file)
try {
    $writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]$sizes.Count)
    $offset=6+16*$sizes.Count
    for($i=0;$i -lt $sizes.Count;$i++){
        $dim=if($sizes[$i] -eq 256){0}else{$sizes[$i]}
        $writer.Write([byte]$dim);$writer.Write([byte]$dim)
        $writer.Write([byte]0);$writer.Write([byte]0)
        $writer.Write([uint16]1);$writer.Write([uint16]32)
        $writer.Write([uint32]$images[$i].Length);$writer.Write([uint32]$offset)
        $offset+=$images[$i].Length
    }
    foreach($bytes in $images){$writer.Write([byte[]]$bytes)}
}finally{$writer.Dispose()}
