#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [Parameter(Mandatory=$true,ParameterSetName='Local')][string]$MsiPath,
    [Parameter(Mandatory=$true,ParameterSetName='Download')][switch]$Download,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
if (-not [Environment]::Is64BitProcess) {throw 'Use x64 Windows PowerShell.'}
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2') {throw 'Expected Windows 10 22H2.'}
function InspectMsi([string]$Path) {
    $signature=Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -ne 'Google LLC') {throw 'Expected valid Google LLC Authenticode signature.'}
    $installer=New-Object -ComObject WindowsInstaller.Installer
    $db=$null;$view=$null;$record=$null;$summary=$null
    try {
        $db=$installer.GetType().InvokeMember('OpenDatabase','InvokeMethod',$null,$installer,@($Path,0))
        $view=$db.GetType().InvokeMember('OpenView','InvokeMethod',$null,$db,@("SELECT Value FROM Property WHERE Property = 'ProductName'"))
        $view.GetType().InvokeMember('Execute','InvokeMethod',$null,$view,$null) | Out-Null
        $record=$view.GetType().InvokeMember('Fetch','InvokeMethod',$null,$view,$null)
        $name=$record.GetType().InvokeMember('StringData','GetProperty',$null,$record,@(1))
        $summary=$db.GetType().InvokeMember('SummaryInformation','GetProperty',$null,$db,@(0))
        $template=$summary.GetType().InvokeMember('Property','GetProperty',$null,$summary,@(7))
        if ($name -ne 'Google Chrome' -or ($template -split ';')[0] -ne 'x64') {throw 'Expected Google Chrome x64 MSI metadata.'}
        [pscustomobject]@{name=$name;template=$template;signer=$signature.SignerCertificate.Subject;sha256=(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
    } finally {
        foreach ($obj in @($record,$view,$summary,$db,$installer)) {if ($null -ne $obj) {[Runtime.InteropServices.Marshal]::FinalReleaseComObject($obj) | Out-Null}}
    }
}
$url='https://dl.google.com/edgedl/chrome/install/GoogleChromeStandaloneEnterprise64.msi'
if ($Download) {
    Write-Host "Official Google x64 MSI source: $url"
} else {
    $file=Get-Item -LiteralPath $MsiPath
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Extension -ne '.msi') {throw 'Select regular MSI from https://chromeenterprise.google/download/ .'}
    $before=InspectMsi $file.FullName
    $before | Format-List | Out-Host
}
if (-not $Apply) {Write-Host 'Preview only. No installation.';return}
if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Install verified Google Chrome x64')) {return}
if ((Read-Host 'Type INSTALL CHROME') -cne 'INSTALL CHROME') {throw 'Cancelled.'}
$dir=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('OsamkaOS-chrome-'+[Guid]::NewGuid().ToString('N'))
$acl=New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
$acl.SetOwner([System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
    $identity=[System.Security.Principal.SecurityIdentifier]::new($sid)
    $rule=[System.Security.AccessControl.FileSystemAccessRule]::new($identity,[System.Security.AccessControl.FileSystemRights]::FullControl,([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),[System.Security.AccessControl.PropagationFlags]::None,[System.Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
}
[IO.Directory]::CreateDirectory($dir,$acl) | Out-Null
$staged=Join-Path $dir 'Chrome-x64.msi'
if ($Download) {
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    Write-Host 'Downloading Chrome from Google. No unsigned fallback.'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $staged -MaximumRedirection 0
    $received=Get-Item -LiteralPath $staged
    if ($received.Length -le 0 -or $received.Length -gt 500MB) {throw 'Unexpected download size.'}
} else {Copy-Item -LiteralPath $file.FullName -Destination $staged}
$check=InspectMsi $staged
if (-not $Download -and $check.sha256 -ne $before.sha256) {throw 'MSI changed during staging.'}
$check | Format-List | Out-Host
$log=Join-Path $dir 'msi.log'
$process=Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList @('/i',('"{0}"' -f $staged),'/passive','/norestart','/L*v',('"{0}"' -f $log)) -Wait -PassThru
$chrome=Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'
$installed=Test-Path -LiteralPath $chrome -PathType Leaf
$report=[pscustomobject]@{schema=1;operation='chrome-install';msiSha256=$check.sha256;exitCode=$process.ExitCode;chromeFileDetected=$installed;restartRequired=($process.ExitCode -in @(1641,3010));createdUtc=[DateTime]::UtcNow.ToString('o')}
$report | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $dir 'CHROME-REPORT.json') -Encoding UTF8
$report | Format-List | Out-Host
if ($process.ExitCode -notin @(0,1641,3010) -or -not $installed) {throw "Installation not verified. See $log"}
Write-Host 'Chrome file detected after MSI installation. Browser launch and version testing remain required. Google update components are preserved.'
Remove-Item -LiteralPath $staged -ErrorAction Continue
