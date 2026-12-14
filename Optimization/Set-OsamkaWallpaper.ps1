#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$Apply)
$ErrorActionPreference='Stop'
if (-not [Environment]::UserInteractive) {throw 'Interactive session required.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
if (-not $Apply) {Write-Host 'Preview only: generate original OsamkaOS wallpaper and set it for the current desktop user.';return}
if (-not $PSCmdlet.ShouldProcess('Current desktop user','Set OsamkaOS wallpaper')) {return}
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OsamkaWallpaper {
 [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
 public static extern bool SystemParametersInfo(uint action, uint param, string file, uint flags);
}
'@
$dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('OsamkaOS-wallpaper-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$file=Join-Path $dir 'OsamkaOS-Gaming.bmp'
$reportPath=Join-Path $dir 'WALLPAPER-REPORT.json'
$before=(Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name WallPaper -ErrorAction SilentlyContinue).WallPaper
$report=[pscustomobject]@{schema=1;operation='wallpaper';createdUtc=[DateTime]::UtcNow.ToString('o');previousWallpaper=$before;newWallpaper=$file;status='started';restoreNote='Select previous wallpaper in Windows Personalization.'}
$report | ConvertTo-Json | Set-Content -LiteralPath $reportPath -Encoding UTF8
$bmp=[Drawing.Bitmap]::new(1920,1080)
$g=[Drawing.Graphics]::FromImage($bmp)
$brushes=New-Object 'System.Collections.Generic.List[System.IDisposable]'
try {
    $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint=[Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $bounds=[Drawing.Rectangle]::new(0,0,1920,1080)
    $gradient=[Drawing.Drawing2D.LinearGradientBrush]::new($bounds,[Drawing.Color]::FromArgb(7,12,25),[Drawing.Color]::FromArgb(22,52,81),35.0)
    $brushes.Add($gradient);$g.FillRectangle($gradient,$bounds)
    $line=[Drawing.Pen]::new([Drawing.Color]::FromArgb(56,74,175,226),2)
    $brushes.Add($line)
    for($i=-800;$i -lt 2500;$i+=96){$g.DrawLine($line,$i,1080,($i+720),0)}
    $blue=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(67,195,255))
    $white=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(232,242,255))
    $muted=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(135,175,202))
    $brushes.Add($blue);$brushes.Add($white);$brushes.Add($muted)
    $g.FillRectangle($blue,160,425,8,212)
    $big=[Drawing.Font]::new('Segoe UI',90,[Drawing.FontStyle]::Bold,[Drawing.GraphicsUnit]::Pixel)
    $small=[Drawing.Font]::new('Segoe UI',28,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Pixel)
    $brushes.Add($big);$brushes.Add($small)
    $g.DrawString('OSAMKAOS',$big,$white,190,420)
    $g.DrawString('G A M I N G   E D I T I O N',$small,$blue,196,540)
    $g.DrawString('WINDOWS 10  /  22H2',$small,$muted,196,596)
    $bmp.Save($file,[Drawing.Imaging.ImageFormat]::Bmp)
} finally {
    foreach($b in $brushes){$b.Dispose()}
    $g.Dispose();$bmp.Dispose()
}
if (-not [OsamkaWallpaper]::SystemParametersInfo(20,0,$file,3)) {throw 'Wallpaper API failed.'}
$report.status='api-applied'
$report | ConvertTo-Json | Set-Content -LiteralPath $reportPath -Encoding UTF8
Write-Host "Wallpaper saved: $file"
