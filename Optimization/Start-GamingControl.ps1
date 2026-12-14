#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Manual)
$ErrorActionPreference='Stop'
$os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($os.CurrentBuildNumber -ne '19045' -or $os.DisplayVersion -ne '22H2' -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {throw 'Expected installed Windows 10 22H2.'}
if (-not [Environment]::UserInteractive -or [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {throw 'Interactive STA session required.'}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($sid -in @('S-1-5-18','S-1-5-19','S-1-5-20')) {throw 'Use the intended desktop user.'}
$preferred=''
$config=Join-Path $PSScriptRoot 'SETUP-CONFIG.json'
$offer=$true
if (Test-Path -LiteralPath $config -PathType Leaf) {
    $f=Get-Item -LiteralPath $config
    if (($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -gt 16KB) {throw 'Invalid setup config.'}
    $settings=Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    if ($settings.schema -ne 1 -or $settings.optimize -isnot [bool]) {throw 'Invalid setup config schema.'}
    $preferred=[string]$settings.preferredAccount
    if ($preferred -and ($preferred.Length -gt 20 -or $preferred -ne $preferred.Trim() -or $preferred -match '["/\\\[\]:;|=,+*?<>@\x00-\x1f]' -or $preferred -match '^[. ]+$' -or $preferred.EndsWith('.'))) {throw 'Invalid preferred account.'}
    $offer=$settings.optimize
}
if (-not $offer -and -not $Manual) {return}
$accountOk=$true
if ($preferred) {
    try {
        $u=Get-LocalUser -SID $sid -ErrorAction Stop
        $accountOk=($u.Name -eq $preferred -and $u.Enabled)
    } catch {$accountOk=$false}
}
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
[xml]$markup=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="OsamkaOS / Gaming Control" WindowStyle="None" ResizeMode="NoResize" WindowState="Maximized" Background="#080D19" Foreground="#E8F2FF" FontFamily="Segoe UI" FontSize="16">
 <Window.Resources>
  <Style TargetType="Button"><Setter Property="Background" Value="#14263E"/><Setter Property="Foreground" Value="#EDF7FF"/><Setter Property="BorderBrush" Value="#386183"/><Setter Property="Padding" Value="14,10"/><Setter Property="Margin" Value="0,5,0,5"/><Setter Property="HorizontalContentAlignment" Value="Left"/><Setter Property="MinHeight" Value="44"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="Surface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="5" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Surface" Property="Background" Value="#214866"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Surface" Property="BorderBrush" Value="#5FD7FF"/></Trigger><Trigger Property="IsPressed" Value="True"><Setter TargetName="Surface" Property="Background" Value="#12669B"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="Surface" Property="Opacity" Value=".38"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#E8F2FF"/><Setter Property="Margin" Value="0,7"/><Setter Property="FontSize" Value="16"/></Style>
  <Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style>
 </Window.Resources>
 <Grid Margin="28">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <Grid.ColumnDefinitions><ColumnDefinition Width="235"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <StackPanel Grid.Row="0" Grid.ColumnSpan="2" Margin="0,0,0,18">
   <TextBlock Text="OSAMKAOS  /  GAMING EDITION" FontSize="30" FontWeight="Bold" Foreground="#59CFFF"/>
   <TextBlock x:Name="Machine" Foreground="#A5BBD0" Margin="0,5,0,0"/>
  </StackPanel>
  <Border Grid.Row="1" Background="#0E192B" CornerRadius="8" Padding="16" Margin="0,0,18,0">
   <StackPanel>
    <TextBlock Text="KONFIGURATOR" FontSize="13" Foreground="#6F9DBB" FontWeight="Bold" Margin="0,0,0,12"/>
    <Button x:Name="NavPerformance" Content="01  /  Wydajnosc"/>
    <Button x:Name="NavApps" Content="02  /  Aplikacje"/>
    <Button x:Name="NavPrivacy" Content="03  /  Prywatnosc"/>
    <Button x:Name="NavControl" Content="04  /  Diagnostyka"/>
    <Separator Margin="0,16"/>
    <Button x:Name="FullSequence" Content="Pelny kreator / konsola"/>
    <Button x:Name="CloseApp" Content="Zamknij"/>
   </StackPanel>
  </Border>
  <Border Grid.Row="1" Grid.Column="1" Background="#0E192B" CornerRadius="8" Padding="24">
   <ScrollViewer VerticalScrollBarVisibility="Auto">
    <Grid x:Name="Pages">
     <StackPanel x:Name="PerformancePage">
      <TextBlock Text="Wydajnosc" FontSize="36" FontWeight="Bold"/>
      <TextBlock Text="Profil pamieci, procesora i zasilania. Kazda operacja wymaga potwierdzenia." Foreground="#A5BBD0" Margin="0,8,0,20"/>
      <TextBlock Text="PAMIEC WIRTUALNA" Foreground="#59CFFF" FontWeight="Bold"/>
      <ComboBox x:Name="Paging" SelectedIndex="0" Margin="0,10,0,10" MaxWidth="440" HorizontalAlignment="Left" MinWidth="250"><ComboBoxItem Content="Automatycznie (Windows)"/><ComboBoxItem Content="Wlasny rozmiar (MiB)"/><ComboBoxItem Content="Bez zmian"/></ComboBox>
      <StackPanel x:Name="CustomPaging" Orientation="Horizontal" Visibility="Collapsed">
       <TextBlock Text="Min." VerticalAlignment="Center"/><TextBox x:Name="Initial" Text="4096" Width="95" Margin="8"/><TextBlock Text="Max." VerticalAlignment="Center"/><TextBox x:Name="Maximum" Text="8192" Width="95" Margin="8"/>
      </StackPanel>
      <CheckBox x:Name="Compression" Content="Kompresja pamieci" IsChecked="True"/>
      <CheckBox x:Name="Scheduling" Content="Planowanie CPU: programy" IsChecked="True"/>
      <CheckBox x:Name="Ultimate" Content="Ultimate Performance (wieksze zuzycie energii)"/>
      <Button x:Name="ApplyPerformance" Content="Uruchom modul RAM / CPU / zasilanie" Background="#155887"/>
      <Button x:Name="Visual" Content="Efekty wizualne: wydajnosc + wygladzanie czcionek"/>
      <Button x:Name="GameMode" Content="Ustawienia trybu gry Windows"/>
     </StackPanel>
     <StackPanel x:Name="AppsPage" Visibility="Collapsed">
      <TextBlock Text="Aplikacje i skladniki" FontSize="36" FontWeight="Bold"/>
      <TextBlock Text="Usuwanie Appx odbywa sie podczas przygotowania obrazu. Pozostale narzedzia dzialaja na zainstalowanym systemie." Foreground="#A5BBD0" Margin="0,8,0,20"/>
      <Button x:Name="Chrome" Content="Pobierz i zainstaluj podpisany Google Chrome"/>
      <Button x:Name="Edge" Content="Microsoft Edge: sprawdz mozliwosc odinstalowania"/>
      <Button x:Name="OneDrive" Content="OneDrive: odinstalowanie w Windows"/>
      <Button x:Name="Features" Content="Funkcje opcjonalne: przejrzyj i wylacz zbedne"/><Button x:Name="NativeFeatures" Content="Wszystkie funkcje Windows / przywracanie"/>
      <Button x:Name="BitLocker" Content="BitLocker: sprawdz stan szyfrowania"/>
      <TextBlock Text="Odszyfrowanie woluminu jest dostepne w pelnym kreatorze, po osobnym potwierdzeniu. Nie usuwamy WebView2 ani skladnikow zabezpieczen." Foreground="#A5BBD0" Margin="0,12"/>
     </StackPanel>
     <StackPanel x:Name="PrivacyPage" Visibility="Collapsed">
      <TextBlock Text="Prywatnosc i tlo" FontSize="36" FontWeight="Bold"/>
      <TextBlock Text="Ustawienia odwracalne. Bez wylaczania wszystkich procesow i bez uruchamiania obcego kodu z internetu." Foreground="#A5BBD0" Margin="0,8,0,20"/>
      <CheckBox x:Name="BackgroundApps" Content="Ogranicz aplikacje Store w tle" IsChecked="True"/>
      <CheckBox x:Name="Privacy" Content="Ogranicz reklamy i sugestie" IsChecked="True"/>
      <CheckBox x:Name="WinUtil" Content="Wybrane ustawienia prywatnosci WinUtil" IsChecked="True"/>
      <Button x:Name="ApplyPrivacy" Content="Uruchom modul prywatnosci" Background="#155887"/>
      <Button x:Name="Maintenance" Content="Punkt przywracania i wybrane uslugi opcjonalne"/><Button x:Name="Startup" Content="Przejrzyj aplikacje autostartu"/><Button x:Name="Storage" Content="Pliki tymczasowe i oczyszczanie Windows"/>
      <Button x:Name="OO" Content="O&amp;O ShutUp10++ / oficjalna strona"/>
     </StackPanel>
     <StackPanel x:Name="ControlPage" Visibility="Collapsed">
      <TextBlock Text="Diagnostyka i Control" FontSize="36" FontWeight="Bold"/>
      <TextBlock Text="Sprawdz raporty, przywroc zapisane ustawienia i skonfiguruj pulpit." Foreground="#A5BBD0" Margin="0,8,0,20"/>
      <Button x:Name="Verify" Content="Weryfikacja zainstalowanego systemu" Background="#155887"/>
      <Button x:Name="Control" Content="Otworz OsamkaOS Control"/>
      <Button x:Name="BrandWallpaper" Content="Zastosuj oryginalna tapete OsamkaOS"/><Button x:Name="Wallpaper" Content="Tapeta i personalizacja Windows"/>
      <Button x:Name="Updates" Content="Windows Update"/>
     </StackPanel>
    </Grid>
   </ScrollViewer>
  </Border>
  <Border Grid.Row="2" Grid.ColumnSpan="2" Background="#101D30" CornerRadius="5" Margin="0,18,0,0" Padding="14">
   <TextBlock x:Name="Status" Text="GOTOWY / Wybierz modul. Nic nie jest zmieniane automatycznie." Foreground="#59CFFF"/>
  </Border>
 </Grid>
</Window>
'@
$reader=New-Object System.Xml.XmlNodeReader $markup
$window=[Windows.Markup.XamlReader]::Load($reader)
function Element([string]$Name) {$window.FindName($Name)}
$script:process=$null
$script:running=''
$script:status=Element 'Status'
$ram=[math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory/1GB,1)
(Element 'Machine').Text="WINDOWS 10 22H2 / $($os.CurrentBuildNumber).$($os.UBR)  |  RAM $ram GiB  |  $env:USERNAME  |  ALPHA"
$timer=New-Object Windows.Threading.DispatcherTimer
$timer.Interval=[TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    if ($script:process -and $script:process.HasExited) {
        $code=$script:process.ExitCode
        $script:process.Dispose();$script:process=$null
        $timer.Stop()
        $script:status.Text="$($script:running) / Kod wyjscia: $code. Sprawdz raport modulu; sam kod nie potwierdza zmian."
        $window.WindowState=[Windows.WindowState]::Maximized;$window.Activate() | Out-Null
    }
})
function LaunchModule([string]$Name,[string[]]$Arguments,[bool]$Elevated=$false) {
    if ($script:process) {return}
    if ($Name -notin @('Start-FirstLogon.ps1','Set-PerformanceProfile.ps1','Set-UserProfile.ps1','Install-Chrome.ps1','Remove-SupportedApplication.ps1','Manage-BitLocker.ps1','Verify-InstalledSystem.ps1','Set-OptionalFeatures.ps1','Set-OsamkaWallpaper.ps1','Set-MaintenanceProfile.ps1')) {throw 'Unsupported module.'}
    $file=Join-Path $PSScriptRoot $Name
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {$script:status.Text="Brak modulu: $Name";return}
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p=@{FilePath=$exe;ArgumentList=@('-NoLogo','-NoProfile','-File',('"{0}"' -f $file))+$Arguments;PassThru=$true}
    if ($Elevated) {$p.Verb='RunAs'}
    try {
        $script:process=Start-Process @p
        $script:running=$Name
        $script:status.Text="Uruchomiono: $Name"
        $window.WindowState=[Windows.WindowState]::Minimized
        $timer.Start()
    } catch {$script:status.Text="Nie uruchomiono: $($_.Exception.Message)"}
}
function OpenPage([string]$Name) {
    foreach ($n in @('PerformancePage','AppsPage','PrivacyPage','ControlPage')) {
        (Element $n).Visibility=if ($n -eq $Name) {'Visible'} else {'Collapsed'}
    }
}
function OpenExternal([string]$Target) {
    try {Start-Process -FilePath $Target -ErrorAction Stop}
    catch {$script:status.Text=$_.Exception.Message}
}
(Element 'NavPerformance').Add_Click({OpenPage 'PerformancePage'})
(Element 'NavApps').Add_Click({OpenPage 'AppsPage'})
(Element 'NavPrivacy').Add_Click({OpenPage 'PrivacyPage'})
(Element 'NavControl').Add_Click({OpenPage 'ControlPage'})
(Element 'CloseApp').Add_Click({$window.Close()})
(Element 'Paging').Add_SelectionChanged({(Element 'CustomPaging').Visibility=if ((Element 'Paging').SelectedIndex -eq 1) {'Visible'} else {'Collapsed'}})
(Element 'ApplyPerformance').Add_Click({
    $argsList=@()
    switch ((Element 'Paging').SelectedIndex) {
        0 {$argsList+='-SystemManagedPagefile'}
        1 {
            $min=0;$max=0
            if (-not [int]::TryParse((Element 'Initial').Text,[ref]$min) -or -not [int]::TryParse((Element 'Maximum').Text,[ref]$max) -or $min -lt 256 -or $max -lt $min -or $max -gt 262144) {$script:status.Text='Nieprawidlowy rozmiar: 256-262144 MiB, max >= min.';return}
            $argsList+=@('-PagefileInitialMB',[string]$min,'-PagefileMaximumMB',[string]$max)
        }
    }
    if ((Element 'Compression').IsChecked) {$argsList+='-MemoryCompression'}
    if ((Element 'Scheduling').IsChecked) {$argsList+='-ProgramsScheduling'}
    if ((Element 'Ultimate').IsChecked) {$argsList+='-UltimatePerformance'}
    if ($argsList.Count) {LaunchModule 'Set-PerformanceProfile.ps1' ($argsList+@('-Apply')) $true}
})
(Element 'Visual').Add_Click({LaunchModule 'Set-UserProfile.ps1' @('-VisualPerformance','-Apply')})
(Element 'ApplyPrivacy').Add_Click({
    $a=@()
    if ((Element 'BackgroundApps').IsChecked) {$a+='-LimitBackgroundApps'}
    if ((Element 'Privacy').IsChecked) {$a+='-Privacy'}
    if ((Element 'WinUtil').IsChecked) {$a+='-WinUtilPrivacy'}
    if ($a.Count) {LaunchModule 'Set-UserProfile.ps1' ($a+@('-Apply'))}
})
(Element 'Chrome').Add_Click({LaunchModule 'Install-Chrome.ps1' @('-Download','-Apply') $true})
(Element 'Edge').Add_Click({
    if (-not (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe') -PathType Leaf)) {$script:status.Text='Najpierw zainstaluj Chrome.';return}
    LaunchModule 'Remove-SupportedApplication.ps1' @('-Application','Edge','-Apply')
})
(Element 'OneDrive').Add_Click({LaunchModule 'Remove-SupportedApplication.ps1' @('-Application','OneDrive','-Apply')})
(Element 'BitLocker').Add_Click({LaunchModule 'Manage-BitLocker.ps1' @('-PauseAfterInventory') $true})
(Element 'FullSequence').Add_Click({LaunchModule 'Start-FirstLogon.ps1' @('-Manual')})
(Element 'Verify').Add_Click({LaunchModule 'Verify-InstalledSystem.ps1' @()})
(Element 'Control').Add_Click({OpenExternal (Join-Path $PSScriptRoot 'OsamkaOSControl.exe')})
(Element 'Features').Add_Click({LaunchModule 'Set-OptionalFeatures.ps1' @('-Apply') $true})
(Element 'NativeFeatures').Add_Click({OpenExternal (Join-Path $env:SystemRoot 'System32\OptionalFeatures.exe')})
(Element 'GameMode').Add_Click({OpenExternal 'ms-settings:gaming-gamemode'})
(Element 'Maintenance').Add_Click({LaunchModule 'Set-MaintenanceProfile.ps1' @('-Apply') $true})
(Element 'Storage').Add_Click({OpenExternal 'ms-settings:storagesense'})
(Element 'Startup').Add_Click({OpenExternal 'ms-settings:startupapps'})
(Element 'OO').Add_Click({OpenExternal 'https://www.oo-software.com/en/shutup10'})
(Element 'BrandWallpaper').Add_Click({LaunchModule 'Set-OsamkaWallpaper.ps1' @('-Apply')})
(Element 'Wallpaper').Add_Click({OpenExternal 'ms-settings:personalization-background'})
(Element 'Updates').Add_Click({OpenExternal 'ms-settings:windowsupdate'})
if (-not $accountOk) {
    foreach ($n in @('ApplyPerformance','Visual','ApplyPrivacy','Chrome','Edge','OneDrive','BitLocker','Features','NativeFeatures','GameMode','Maintenance','Storage','Startup','Verify','Control','BrandWallpaper','Wallpaper','Updates')) {(Element $n).IsEnabled=$false}
    $script:status.Text='Zaloguj sie na wybrane konto lokalne lub otworz pelny kreator, aby je skonfigurowac.'
}
$window.Add_Closing({param($sender,$eventArgs) if ($script:process) {$eventArgs.Cancel=$true}})
if ([Windows.SystemParameters]::ClientAreaAnimation) {
    $window.Opacity=0.0
    $window.Add_Loaded({
        $animation=[Windows.Media.Animation.DoubleAnimation]::new(0.0,1.0,[Windows.Duration]::new([TimeSpan]::FromMilliseconds(320)))
        $window.BeginAnimation([Windows.UIElement]::OpacityProperty,$animation)
    })
}
$window.ShowDialog() | Out-Null
$timer.Stop()
