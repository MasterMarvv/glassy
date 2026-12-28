# The Glassy window: checks GitHub for a new version, installs it, switches between dark and light, removes Glassy.
# Started by the start menu entry, or with -Setup by the setup EXE to install the files next to it.
# Runs on Windows PowerShell 5.1. Keep this file ASCII only (texts: strings.json).
param([switch]$Setup)

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'scripts\common.ps1')
. (Join-Path $root 'scripts\update.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Paths = Get-GlassyPath
$script:Info = Read-JsonFile (Join-Path $root 'glassy.json')
$script:Found = $null         # the last answer from GitHub
$script:Busy = $false
$script:Installing = $false   # closing the window now would leave a half finished installation unnoticed
$script:Installed = $false    # only with -Setup
$script:Mode = 'Dark'
$script:Problem = ''         # the last error, for "Report a problem"
$all = Read-JsonFile (Join-Path $PSScriptRoot 'strings.json')
$script:Strings = $all.en
if ((Get-UICulture).TwoLetterISOLanguageName -eq 'de') { $script:Strings = $all.de }

$title = $(if ($Setup) { 'Glassy Setup' } else { 'Glassy' })
$mutex = New-Object System.Threading.Mutex($false, $(if ($Setup) { 'Local\Glassy.Setup' } else { 'Local\Glassy.App' }))
$first = try { $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $true }
if (-not $first) { [void](New-Object -ComObject WScript.Shell).AppActivate($title); exit 0 }

# ---- window -------------------------------------------------------------------------------------------

$script:Window = [Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'window.xaml')))
$Window.Title = $title
$script:Ui = @{}
foreach ($name in 'Logo', 'VersionText', 'StatusTitle', 'StatusText', 'Progress', 'NotesBox', 'NotesText', 'UpdateButtons', 'UpdateButton', 'CheckButton', 'ModeLabel', 'DarkChoice', 'LightChoice', 'RemoveButton', 'PageButton', 'ReportButton') {
    $Ui[$name] = $Window.FindName($name)
}

function Get-Text([string]$Key, $Value0, $Value1) { return ($Strings.$Key -f $Value0, $Value1) }
function Set-Visible($Element, [bool]$Visible) { $Element.Visibility = $(if ($Visible) { 'Visible' } else { 'Collapsed' }) }

function Initialize-WindowApi {
    if ('Glassy.AppWindow' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Glassy {
    public static class AppWindow {
        [StructLayout(LayoutKind.Sequential)] struct Margins { public int Left, Right, Top, Bottom; }
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
        [DllImport("dwmapi.dll")] static extern int DwmExtendFrameIntoClientArea(IntPtr window, ref Margins margins);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        // Without its own id the window would share the taskbar button of PowerShell.
        public static void SetId() { SetCurrentProcessExplicitAppUserModelID("Glassy.App"); }
        public static void SetDark(IntPtr window, bool dark) { int on = dark ? 1 : 0; DwmSetWindowAttribute(window, 20, ref on, 4); }
        // Acrylic behind the whole window. False if this Windows does not offer it.
        public static bool SetGlass(IntPtr window) {
            int acrylic = 3;
            if (DwmSetWindowAttribute(window, 38, ref acrylic, 4) != 0) return false;
            Margins all = new Margins(); all.Left = all.Right = all.Top = all.Bottom = -1;
            return DwmExtendFrameIntoClientArea(window, ref all) == 0;
        }
    }
}
'@
}

# .psobject.BaseObject: WPF refuses the wrapper PowerShell puts around new objects.
function ConvertTo-Brush([string]$Color) { return , (New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($Color))).psobject.BaseObject }

function Set-WindowColor {
    $dark = [string](Get-RegistryValue $PersonalizeKey 'AppsUseLightTheme') -eq '0'
    if ($dark) { $colors = @{ Solid = '#FF17202B'; Text = '#FFF2F7FA'; Muted = '#FFB4C2CC'; Card = '#A6101A24'; Line = '#30FFFFFF'; Control = '#24FFFFFF'; Accent = '#FF4CC3D9'; OnAccent = '#FF06222A' } }
    else { $colors = @{ Solid = '#FFEAF3F6'; Text = '#FF10222B'; Muted = '#FF405660'; Card = '#CCFFFFFF'; Line = '#26000000'; Control = '#14000000'; Accent = '#FF00708A'; OnAccent = '#FFFFFFFF' } }
    foreach ($key in $colors.Keys) { $Window.Resources[$key] = ConvertTo-Brush $colors[$key] }
    $handle = (New-Object Windows.Interop.WindowInteropHelper $Window).Handle
    if ($handle -eq [IntPtr]::Zero) { return }
    [Glassy.AppWindow]::SetDark($handle, $dark)
    if ([string](Get-RegistryValue $PersonalizeKey 'EnableTransparency') -eq '1' -and [Glassy.AppWindow]::SetGlass($handle)) {
        [Windows.Interop.HwndSource]::FromHwnd($handle).CompositionTarget.BackgroundColor = [Windows.Media.Colors]::Transparent
        $Window.Background = ConvertTo-Brush $(if ($dark) { '#8017202B' } else { '#99EAF3F6' })
    } else { $Window.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'Solid') }
}

function Show-Status([string]$Title, [string]$Text = '', [string]$Notes = '') {
    $script:Problem = ''
    $Ui.StatusTitle.Text = $Title
    $Ui.StatusText.Text = $Text
    Set-Visible $Ui.StatusText ([bool]$Text)
    $Ui.NotesText.Text = $Notes
    Set-Visible $Ui.NotesBox ([bool]$Notes)
}

function Show-Problem([string]$Title, [string]$Text = '', [string]$Notes = '') {
    Show-Status $Title $Text $Notes
    $script:Problem = (@($Title, $Text, $Notes) | Where-Object { $_ }) -join "`n"
}

function Set-Busy([bool]$Value) {
    $script:Busy = $Value
    Set-Visible $Ui.Progress $Value
    Set-Visible $Ui.UpdateButtons (-not $Value)
    foreach ($name in 'DarkChoice', 'LightChoice', 'RemoveButton') { $Ui[$name].IsEnabled = -not $Value }
}

# GitHub notes are Markdown. Headings, bullets and emphasis are enough to make them readable as plain text.
function ConvertFrom-ReleaseNote([string]$Text) {
    $Text = $Text -replace "`r", '' -replace '(?s)<!--.*?-->', '' -replace '(?m)^#{1,6}\s*', '' -replace '(?m)^(\s*)[*-]\s+', ('$1' + [char]0x2022 + ' ')
    return ($Text -replace '\*\*(.+?)\*\*', '$1' -replace '`([^`]+)`', '$1' -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace "\n{3,}", "`n`n").Trim()
}

# ---- work without freezing the window ------------------------------------------------------------------

function Start-Timer([scriptblock]$Tick, $Data) {
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(200)
    $timer.Tag = $Data
    $timer.Add_Tick($Tick)
    $timer.Start()
}

# Runs a function from update.ps1 on another thread, then $Done with its result or the error text.
function Start-Background([string]$Command, [object[]]$Arguments, [scriptblock]$Done) {
    $shell = [powershell]::Create()
    [void]$shell.AddScript('param($Folder, $Command, $Arguments) . (Join-Path $Folder "common.ps1"); . (Join-Path $Folder "update.ps1"); & $Command @Arguments')
    [void]$shell.AddArgument((Join-Path $root 'scripts')).AddArgument($Command).AddArgument($Arguments)
    Start-Timer -Data @{ Shell = $shell; Handle = $shell.BeginInvoke(); Done = $Done } -Tick {
        param($timer)
        $job = $timer.Tag
        if (-not $job.Handle.IsCompleted) { return }
        $timer.Stop()
        $result = $null; $problem = $null
        try { $result = @($job.Shell.EndInvoke($job.Handle))[-1] }
        catch { $problem = $_.Exception.GetBaseException().Message }
        $job.Shell.Dispose()
        & $job.Done $result $problem
    }
}

function Start-Installer([string]$Script, [string]$Arguments, [scriptblock]$Done) {
    $log = Join-Path ([System.IO.Path]::GetTempPath()) ("glassy-" + [guid]::NewGuid().ToString('N') + '.log')
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $start.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $Script, $Arguments
    $start.WorkingDirectory = [System.IO.Path]::GetTempPath()      # never the folder that gets replaced or removed
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.EnvironmentVariables['GLASSY_LOG'] = $log
    $process = [System.Diagnostics.Process]::Start($start)
    $script:Installing = $true
    Start-Timer -Data @{ Process = $process; Log = $log; Done = $Done } -Tick {
        param($timer)
        $job = $timer.Tag
        $ended = $job.Process.HasExited
        $lines = @(Read-InstallLog $job.Log)
        $step = @($lines | Where-Object { $_.Kind -eq 'step' })
        if ($step.Count) { $Ui.StatusText.Text = Get-StepText $step[-1].Text; Set-Visible $Ui.StatusText $true }
        if (-not $ended) { return }
        $timer.Stop()
        $script:Installing = $false
        Remove-Item $job.Log -Force -ErrorAction SilentlyContinue
        $notes = @($lines | Where-Object { $_.Kind -in 'note', 'error' } | ForEach-Object { [char]0x2022 + ' ' + $_.Text })
        if ($job.Process.ExitCode -ne 0 -and -not $notes) { $notes = @("Code $($job.Process.ExitCode)") }
        & $job.Done $job.Process.ExitCode ($notes -join "`n")
    }
}

function Read-InstallLog([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    try {
        $stream = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } catch { return }
    foreach ($line in $text -split "`n") { if ($line -match '^(\w+)\|(.+)$') { [pscustomobject]@{ Kind = $Matches[1]; Text = $Matches[2].Trim() } } }
}

function Get-StepText([string]$Step) {
    foreach ($p in $Strings.steps.PSObject.Properties) { if ($Step.StartsWith($p.Name)) { return $p.Value } }
    return $Step
}

# ---- actions -------------------------------------------------------------------------------------------

function Show-Version {
    $script:Info = Read-JsonFile (Join-Path $root 'glassy.json')
    $Ui.VersionText.Text = Get-Text 'version' $Info.version
}

function Show-Mode {
    if (Test-Path $Paths.Settings) { $script:Mode = (Read-JsonFile $Paths.Settings).mode }
    $Ui.DarkChoice.IsChecked = ($Mode -ne 'Light')
    $Ui.LightChoice.IsChecked = ($Mode -eq 'Light')
}

function Start-Check {
    if ($Busy) { return }
    Set-Busy $true
    Set-Visible $Ui.UpdateButton $false
    Show-Status $Strings.checking
    Start-Background 'Find-GlassyUpdate' @(, $Info) {
        param($found, $problem)
        Set-Busy $false
        $script:Found = $found
        if ($problem) { Show-Problem $Strings.offline $problem; return }
        switch ($found.State) {
            'Current' { Show-Status $Strings.current (Get-Text 'currentText' $Info.version (Get-Date -Format 't')) }
            'NoRelease' { Show-Status $Strings.noRelease $Strings.noReleaseText }
            'Limit' { Show-Status $Strings.limit $Strings.limitText }
            'Available' {
                $text = $(if ($found.Url) { $Strings.availableText } else { $Strings.availableManual })
                Show-Status (Get-Text 'available' $found.Version) $text (ConvertFrom-ReleaseNote $found.Notes)
                $Ui.UpdateButton.Content = $(if ($found.Url) { $Strings.update } else { $Strings.open })
                Set-Visible $Ui.UpdateButton $true
            }
        }
    }
}

function Start-Update {
    if ($Busy -or -not $Found) { return }
    if (-not $Found.Url) { Start-Process $Found.Page; return }
    Set-Busy $true
    Show-Status (Get-Text 'downloading' $Found.Version)
    Start-Background 'Save-GlassyUpdate' @($Found, $Paths.Update) {
        param($folder, $problem)
        if ($problem) {
            Remove-Item $Paths.Update -Recurse -Force -ErrorAction SilentlyContinue
            Set-Busy $false; Show-Problem $Strings.failed $problem; return
        }
        Show-Status (Get-Text 'installing' $Found.Version)
        # Without -Mode and -Skip the installer uses the saved choice.
        Start-Installer (Join-Path $folder 'install.ps1') '' {
            param($code, $notes)
            Remove-Item $Paths.Update -Recurse -Force -ErrorAction SilentlyContinue
            if ($code -ne 0) { Set-Busy $false; Show-Problem $Strings.failed '' $notes; return }
            # The files on disk are new now, so let the new version of this window take over.
            if (-not $notes -and (Test-Path $Paths.Shortcut)) { Restart-App; return }
            Complete-Work (Get-Text 'updated' $Found.Version) $notes
        }
    }
}

function Complete-Work([string]$Title, [string]$Notes) {
    Set-Busy $false
    Set-Visible $Ui.UpdateButton $false
    Set-WindowColor
    Show-Version
    Show-Mode
    if ($Notes) { Show-Problem $Strings.partly "$Title. $($Strings.details)" $Notes } else { Show-Status $Title }
}

function Restart-App {
    $mutex.ReleaseMutex(); $mutex.Dispose()
    Start-Process $Paths.Shortcut
    $Window.Close()
}

function Start-Mode([string]$NewMode) {
    if ($Setup -or $Busy -or $NewMode -eq $Mode) { return }      # the setup reads the choice when it starts
    Set-Busy $true
    Show-Status $Strings.switching
    Start-Installer (Join-Path $root 'install.ps1') "-Mode $NewMode -ModeOnly" {
        param($code, $notes)
        if ($code -eq 0) { Complete-Work $Strings.switched $notes; return }
        Set-Busy $false; Show-Mode; Show-Problem $Strings.failed '' $notes
    }
}

# The two steps of the setup EXE: the button installs first and opens the installed app afterwards.
function Show-Setup {
    Show-Status (Get-Text 'setup' $Info.version) $Strings.setupText
    $Ui.UpdateButton.Content = $Strings.install
    Set-Visible $Ui.UpdateButton $true
}

function Start-Setup {
    if ($Busy) { return }
    if ($Installed) { Restart-App; return }
    Set-Busy $true
    Show-Status (Get-Text 'installing' $Info.version)
    $choice = $(if ($Ui.LightChoice.IsChecked) { 'Light' } else { 'Dark' })
    # Without -Skip the installer leaves out the same parts as last time.
    Start-Installer (Join-Path $root 'install.ps1') "-Mode $choice" {
        param($code, $notes)
        if ($code -ne 0) { Set-Busy $false; Show-Problem $Strings.failed '' $notes; return }
        $script:Installed = $true
        Complete-Work (Get-Text 'updated' $Info.version) $notes
        if (-not $notes) { Show-Status $Ui.StatusTitle.Text $Strings.setupDone }
        foreach ($name in 'DarkChoice', 'LightChoice') { $Ui[$name].IsEnabled = $false }
        $Ui.UpdateButton.Content = $Strings.openApp
        Set-Visible $Ui.UpdateButton $true
    }
}

function Start-Removal {
    if ($Busy) { return }
    if ([Windows.MessageBox]::Show($Window, $Strings.removeAsk, 'Glassy', 'YesNo', 'Question', 'No') -ne 'Yes') { return }
    Set-Busy $true
    Show-Status $Strings.removing
    Start-Installer (Join-Path $root 'uninstall.ps1') '' {
        param($code, $notes)
        Set-Busy $false
        Set-WindowColor
        if ($code -ne 0 -or (Test-Path $Paths.State)) { Show-Problem $Strings.failed '' $notes; return }
        Show-Status $Strings.removed $(if (-not $notes) { $Strings.removedText }) $notes
        Set-Visible $Ui.UpdateButtons $false
        foreach ($name in 'DarkChoice', 'LightChoice', 'RemoveButton') { $Ui[$name].IsEnabled = $false }
    }
}

# ---- start ---------------------------------------------------------------------------------------------

Initialize-WindowApi
[Glassy.AppWindow]::SetId()
$icon = New-Object Windows.Media.Imaging.BitmapImage
$icon.BeginInit()
$icon.CacheOption = 'OnLoad'            # do not keep the file open, an update replaces it
$icon.UriSource = New-Object Uri (Join-Path $PSScriptRoot 'glassy.png')
$icon.EndInit()
$Window.Icon = $icon
$Ui.Logo.Source = $icon
$Ui.CheckButton.Content = $Strings.check
$Ui.ModeLabel.Text = $Strings.look
$Ui.DarkChoice.Content = $Strings.dark
$Ui.LightChoice.Content = $Strings.light
$Ui.RemoveButton.Content = $Strings.remove
$Ui.PageButton.Content = $Strings.page
$Ui.ReportButton.Content = $Strings.report
foreach ($name in 'CheckButton', 'RemoveButton') { Set-Visible $Ui[$name] (-not $Setup) }
Show-Version
Show-Mode
Set-WindowColor

$Ui.CheckButton.Add_Click({ Start-Check })
$Ui.UpdateButton.Add_Click({ if ($Setup) { Start-Setup } else { Start-Update } })
$Ui.DarkChoice.Add_Click({ Start-Mode 'Dark' })
$Ui.LightChoice.Add_Click({ Start-Mode 'Light' })
$Ui.RemoveButton.Add_Click({ Start-Removal })
$Ui.PageButton.Add_Click({ Start-Process "$GitHubWeb/$($Info.repository)" })
$Ui.ReportButton.Add_Click({
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $windows = '{0} ({1}.{2})' -f (Get-RegistryValue $key 'DisplayVersion'), (Get-RegistryValue $key 'CurrentBuildNumber'), (Get-RegistryValue $key 'UBR')
    Start-Process (Get-ProblemUrl $Info $windows $Problem)
})
$Window.Add_SourceInitialized({ Set-WindowColor })
$Window.Add_ContentRendered({
    # Started through conhost, Windows may open the window behind the others.
    $Window.Topmost = $true; $Window.Topmost = $false
    [void]$Window.Activate()
    if ($Setup) { Show-Setup } else { Start-Check }
})
$Window.Add_Closing({ param($source, $e) if ($Installing) { $e.Cancel = $true } })
[void]$Window.ShowDialog()
exit 0
