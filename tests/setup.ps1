# Runs the finished setup EXE, without a window and with a click on its button. Changes the current user's
# installation, so it is meant for the test machines on GitHub:
#   powershell -ExecutionPolicy Bypass -File tests\setup.ps1 -Exe dist\glassy-<version>-setup.exe
# -Skip leaves out parts of Glassy. By default everything but the app itself.
param([Parameter(Mandatory)][string]$Exe, [string]$Skip = 'Theme,AutoHide,Terminal,Widgets,Windhawk', [string]$Screenshots)

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\common.ps1')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$Exe = (Resolve-Path $Exe).Path
$version = (Read-JsonFile (Join-Path (Split-Path $PSScriptRoot -Parent) 'glassy.json')).version
$paths = Get-GlassyPath
$script:failures = 0
. (Join-Path $PSScriptRoot 'window-watch.ps1')
function Assert-Equal($Actual, $Expected, [string]$What) {
    if ("$Actual" -ceq "$Expected") { Write-Host "  ok    $What" }
    else { $script:failures++; Write-Host "  FAIL  $What`n        expected: $Expected`n        actual:   $Actual" -ForegroundColor Red }
}
function Get-Leftover { return @(Get-ChildItem ([System.IO.Path]::GetTempPath()) -Filter 'glassy-*').Count }
function Save-Screenshot([string]$Name) {
    if (-not $Screenshots) { return }
    New-Item -ItemType Directory -Force -Path $Screenshots | Out-Null
    $area = [Windows.Forms.SystemInformation]::VirtualScreen
    $picture = New-Object Drawing.Bitmap $area.Width, $area.Height
    [Drawing.Graphics]::FromImage($picture).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $picture.Save((Join-Path $Screenshots "$Name.png"))
}
function Find-Element($Parent, $Property, [string]$Value, [string]$Scope) {
    return $Parent.FindFirst($Scope, (New-Object Windows.Automation.PropertyCondition $Property, $Value))
}
# Hidden elements are found as well, only off screen.
function Find-Visible($Parent, [string]$Id) {
    $e = Find-Element $Parent ([Windows.Automation.AutomationElement]::AutomationIdProperty) $Id 'Descendants'
    if ($e -and -not $e.Current.IsOffscreen) { return $e }
    return $null
}
function Wait-For([int]$Seconds, [scriptblock]$Test) {
    for ($i = 0; $i -lt $Seconds * 2; $i++) { $r = & $Test; if ($r) { return $r }; Start-Sleep -Milliseconds 500 }
    return $null
}

Write-Host 'Without a window'
Start-WindowWatch
$p = Start-Process $Exe -ArgumentList '-Mode', 'Light', '-Skip', $Skip -PassThru
$null = $p.Handle      # otherwise the exit code is lost
if (-not $p.WaitForExit(900000)) { throw 'The setup did not finish.' }
Assert-NoConsole 'no console or Windhawk window'
Assert-Equal $p.ExitCode 0 'exit code'
Assert-Equal ((Get-Content $paths.Log -Raw) -match "start Install $([regex]::Escape($version))") 'True' 'the log is written'
Assert-Equal (Read-JsonFile (Join-Path $paths.App 'glassy.json')).version $version 'the app is installed'
Assert-Equal (Test-Path $paths.Shortcut) 'True' 'start menu entry'
$saved = Read-JsonFile $paths.Settings
Assert-Equal "$($saved.mode) $(@($saved.skip) -join ',')" "Light $($Skip -replace '^None$', '')" 'arguments reach the installer'
Assert-Equal (Get-Leftover) 0 'temporary files are gone'
$p = Start-Process $Exe -ArgumentList '-Mode', 'Pink' -PassThru -Wait
Assert-Equal ($p.ExitCode -ne 0) 'True' 'a wrong value fails'
$p = Start-Process $Exe -ArgumentList '"a;b"' -PassThru -Wait
Assert-Equal $p.ExitCode 2 'anything else is refused'

Write-Host 'With its window'
$ids = [Windows.Automation.AutomationElement]
Remove-Item $paths.App -Recurse -Force
Start-WindowWatch
$p = Start-Process $Exe -PassThru
$null = $p.Handle
$window = Wait-For 60 { Find-Element $ids::RootElement $ids::NameProperty 'Glassy Setup' 'Children' }
if (-not $window) { Save-Screenshot 'no-window'; throw 'The setup window did not open.' }
$button = Wait-For 20 { Find-Visible $window 'UpdateButton' }
Start-Sleep -Seconds 1
Save-Screenshot 'setup-1-start'
Assert-Equal ([bool]$button) 'True' 'install button'
Assert-Equal ([bool](Find-Visible $window 'CheckButton')) 'False' 'no update check'
Assert-Equal ([bool](Find-Visible $window 'RemoveButton')) 'False' 'no removal'
(Find-Visible $window 'DarkChoice').GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
$button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
Start-Sleep -Milliseconds 1500
Save-Screenshot 'setup-2-running'
$text = Get-Content (Join-Path (Split-Path $PSScriptRoot -Parent) 'app\strings.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$text = $(if ((Get-UICulture).TwoLetterISOLanguageName -eq 'de') { $text.de } else { $text.en })
$done = Wait-For 900 {
    $b = Find-Visible $window 'UpdateButton'
    if ($b) { $b.Current.Name }
}
Start-Sleep -Seconds 1
Save-Screenshot 'setup-3-done'
Assert-Equal $done $text.openApp 'installation finishes and offers to open Glassy'
Assert-Equal (Find-Visible $window 'StatusTitle').Current.Name ($text.updated -f $version) 'and reports no problem'
Assert-Equal (Read-JsonFile (Join-Path $paths.App 'glassy.json')).version $version 'the app is installed'
Assert-Equal (Read-JsonFile $paths.Settings).mode 'Dark' 'the choice in the window counts'
$window.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close()
Assert-Equal ($p.WaitForExit(30000)) 'True' 'the setup ends with its window'
Assert-NoConsole 'no console or Windhawk window'
Assert-Equal $p.ExitCode 0 'exit code'
Assert-Equal (Get-Leftover) 0 'temporary files are gone'

if ($script:failures) { Write-Host "$($script:failures) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All passed' -ForegroundColor Green
