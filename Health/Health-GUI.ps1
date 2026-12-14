#Requires -Version 5.1
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
[xml]$x=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="OsamkaOS Health" Width="860" Height="610" MinWidth="680" MinHeight="480" WindowStartupLocation="CenterScreen" Background="#091321" Foreground="#E8F3FF" FontFamily="Segoe UI" FontSize="15">
 <Window.Resources><Style TargetType="Button"><Setter Property="Margin" Value="0,5"/><Setter Property="Padding" Value="14,10"/><Setter Property="Background" Value="#17334D"/><Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#38749C"/><Setter Property="HorizontalContentAlignment" Value="Left"/></Style></Window.Resources>
 <Grid Margin="24"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel><TextBlock Text="OSAMKAOS / HEALTH" Foreground="#63D7FF" FontSize="30" FontWeight="Bold"/><TextBlock Text="Automatyczna diagnostyka i konserwacja Windows 10" Foreground="#A1B8CE" Margin="0,4,0,20"/></StackPanel>
  <Grid Grid.Row="1"><Grid.ColumnDefinitions><ColumnDefinition Width="220"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
   <StackPanel Margin="0,0,16,0">
    <TextBlock Text="MONITOR CO 5 MINUT" Foreground="#63D7FF" FontSize="13" FontWeight="Bold"/>
    <TextBlock Text="Reakcja na zmiany plikow systemowych; naprawy w bezczynnosci" TextWrapping="Wrap" Foreground="#A1B8CE" Margin="0,6,0,12"/>
    <Button x:Name="Install" Content="Zainstaluj automatyke"/><Button x:Name="ScanNow" Content="Diagnostyka teraz"/><Button x:Name="Disable" Content="Wstrzymaj przyszle kontrole"/><Button x:Name="Enable" Content="Wznow automatyke"/><Button x:Name="Uninstall" Content="Usun zadania automatyczne"/><Button x:Name="Refresh" Content="Odswiez stan"/>
   </StackPanel>
   <TextBox Grid.Column="1" x:Name="Report" Background="#101E31" Foreground="#E8F3FF" BorderBrush="#2B4965" Padding="12" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="13"/>
  </Grid>
  <TextBlock Grid.Row="2" x:Name="Status" TextWrapping="Wrap" Foreground="#63D7FF" Margin="0,14,0,0"/>
 </Grid>
</Window>
'@
$window=[Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
$root=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'OsamkaOS Health'
$report=$window.FindName('Report');$status=$window.FindName('Status')
function Refresh {
    $text=@()
    foreach($name in @('OsamkaOS Health Monitor','OsamkaOS Health Repair')){
        try {
            $task=Get-ScheduledTask -TaskPath '\' -TaskName $name -ErrorAction Stop
            $info=Get-ScheduledTaskInfo -InputObject $task -ErrorAction Stop
            $text+= "$name : $($task.State) | Ostatni start: $($info.LastRunTime) | Nastepny: $($info.NextRunTime) | Kod: $($info.LastTaskResult)"
        }catch{$text+="$name : brak dostepnego stanu"}
    }
    foreach($mode in @('Monitor','Repair')){
        $p=Join-Path $root "Last-$mode.json"
        if(Test-Path -LiteralPath $p -PathType Leaf){
            try{
                $f=Get-Item -LiteralPath $p
                if($f.Length -gt 256KB -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Invalid report'}
                $text+= "=== $mode ==="+[Environment]::NewLine+(Get-Content -LiteralPath $p -Raw)
            }catch{$text+="Report unavailable: $mode"}
        }
    }
    $report.Text=$text -join ([Environment]::NewLine+[Environment]::NewLine)
    $status.Text='Ostatnie raporty; status nie gwarantuje braku wszystkich bledow. Automatyczne kontrole dzialaja po zamknieciu okna.'
}
function Manage([string]$Action) {
    try{
        $script=if($Action -eq 'Install'){Join-Path $PSScriptRoot 'Health-Manage.ps1'}else{Join-Path $root 'Health-Manage.ps1'}
        $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        if(-not (Test-Path -LiteralPath $script -PathType Leaf)){throw 'Najpierw zainstaluj aplikacje.'}
        Start-Process -FilePath $ps -Verb RunAs -ArgumentList @('-NoLogo','-NoProfile','-NoExit','-File',('"{0}"' -f $script),'-Action',$Action)
        $status.Text='Potwierdz operacje w konsoli, nastepnie odswiez stan.'
    }catch{$status.Text=$_.Exception.Message}
}
$window.FindName('Install').Add_Click({Manage 'Install'})
$window.FindName('ScanNow').Add_Click({Manage 'ScanNow'})
$window.FindName('Disable').Add_Click({Manage 'Disable'})
$window.FindName('Enable').Add_Click({Manage 'Enable'})
$window.FindName('Uninstall').Add_Click({Manage 'Uninstall'})
$window.FindName('Refresh').Add_Click({Refresh})
Refresh
$window.ShowDialog() | Out-Null
