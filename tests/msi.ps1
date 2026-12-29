# Installs and removes the finished MSI, without a window and with the Glassy window. Changes the current user's
# installation, so it is meant for the test machines on GitHub:
#   powershell -ExecutionPolicy Bypass -File tests\msi.ps1 -Msi dist\glassy-<version>.msi
# -Skip leaves out parts of Glassy. By default everything but the app itself.
param([Parameter(Mandatory)][string]$Msi, [string]$Skip = 'Theme,AutoHide,Terminal,Widgets,Windhawk', [string]$Logs = 'msi-logs')

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\common.ps1')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$Msi = (Resolve-Path $Msi).Path
New-Item -ItemType Directory -Force -Path $Logs | Out-Null
$Logs = (Resolve-Path $Logs).Path
$version = (Read-JsonFile (Join-Path (Split-Path $PSScriptRoot -Parent) 'glassy.json')).version
$paths = Get-GlassyPath
$folder = Join-Path $env:LOCALAPPDATA 'Programs\Glassy Setup'
$script:failures = 0
. (Join-Path $PSScriptRoot 'window-watch.ps1')
function Assert-Equal($Actual, $Expected, [string]$What) {
    if ("$Actual" -ceq "$Expected") { Write-Host "  ok    $What" }
    else { $script:failures++; Write-Host "  FAIL  $What`n        expected: $Expected`n        actual:   $Actual" -ForegroundColor Red }
}
function Invoke-Msi([string]$Name, [string]$Arguments) {
    $p = Start-Process msiexec.exe -ArgumentList ('{0} /l*v "{1}"' -f $Arguments, (Join-Path $Logs "$Name.log")) -PassThru
    $null = $p.Handle      # otherwise the exit code is lost
    if (-not $p.WaitForExit(600000)) { throw "msiexec did not finish ($Name)." }
    return $p.ExitCode
}
# Windows writes the entry to one of these places, depending on the rights of the account.
function Get-Entry {
    foreach ($root in 'HKCU:', 'HKLM:') {
        Get-ChildItem "$root\Software\Microsoft\Windows\CurrentVersion\Uninstall" -ErrorAction SilentlyContinue | Where-Object { $_.GetValue('DisplayName') -eq 'Glassy' }
    }
}
# Windows Installer keeps its products in a different place for one user and for the whole PC.
function Get-ProductCount([string]$Path) {
    return @(Get-ChildItem $Path -ErrorAction SilentlyContinue | Where-Object { $_.GetValue('ProductName') -eq 'Glassy' }).Count
}
function Get-SetupWindow {
    $name = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty), 'Glassy Setup'
    return [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $name)
}

Write-Host 'Without a window'
Start-WindowWatch
Assert-Equal (Invoke-Msi 'quiet-install' "/i `"$Msi`" /quiet MODE=Light SKIP=$Skip") 0 'exit code'
$saved = Read-JsonFile $paths.Settings
Assert-Equal "$($saved.mode) $(@($saved.skip) -join ',')" "Light $($Skip -replace '^None$', '')" 'properties reach the installer'
Assert-Equal (Read-JsonFile (Join-Path $paths.App 'glassy.json')).version $version 'the app is installed'
$entry = @(Get-Entry)
Assert-Equal $entry.Count 1 'listed under installed apps'
Assert-Equal "$($entry[0].GetValue('DisplayVersion')) $($entry[0].GetValue('Publisher'))" "$version MasterMarvv" 'with version and author'
Assert-Equal "$(Get-ProductCount 'HKCU:\Software\Microsoft\Installer\Products') $(Get-ProductCount 'HKLM:\Software\Classes\Installer\Products')" '1 0' 'installed for the current user only'
Assert-Equal ([bool](Get-SetupWindow)) 'False' 'no window'
$notes = @(Get-Content (Join-Path $Logs 'quiet-install.log') | Where-Object { $_ -match '^WixQuietExec:.*(Not everything|run this installer again|only comes back)' })
Assert-Equal ($notes -join ' ') '' 'no part reports a problem'
Assert-Equal (Invoke-Msi 'quiet-remove' "/x `"$Msi`" /quiet") 0 'removal: exit code'
Assert-Equal "$(Test-Path $paths.App) $(Test-Path $paths.State) $(Test-Path $paths.Shortcut) $(Test-Path $folder) $(@(Get-Entry).Count)" 'False False False False 0' 'Glassy and the package are gone'

Assert-NoConsole 'no console or Windhawk window'

Write-Host 'A wrong value'
Assert-Equal (Invoke-Msi 'wrong' "/i `"$Msi`" /quiet MODE=Pink") 1603 'fails'
Assert-Equal "$(Test-Path $folder) $(@(Get-Entry).Count)" 'False 0' 'and leaves nothing behind'

Write-Host 'With the Glassy window'
Start-WindowWatch
Assert-Equal (Invoke-Msi 'window-install' "/i `"$Msi`"") 0 'exit code'
$window = $null
for ($i = 0; $i -lt 60 -and -not $window; $i++) { Start-Sleep -Milliseconds 500; $window = Get-SetupWindow }
Assert-Equal ([bool]$window) 'True' 'the window opens'
Assert-Equal (Test-Path $paths.App) 'False' 'nothing is installed before the click'
if ($window -and $Skip -eq 'None') {      # a real installation, because the saved choice went with the removal
    function Find-ById([string]$Id) {
        return $window.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::AutomationIdProperty), $Id))
    }
    function Test-Button { $b = Find-ById 'UpdateButton'; return [bool]($b -and -not $b.Current.IsOffscreen) }
    function Get-Name([string]$Id) { $e = Find-ById $Id; if ($e) { return $e.Current.Name } }
    for ($i = 0; $i -lt 40 -and -not (Test-Button); $i++) { Start-Sleep -Milliseconds 500 }
    (Find-ById 'UpdateButton').GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Seconds 2
    for ($i = 0; $i -lt 600 -and -not (Test-Button); $i++) { Start-Sleep -Milliseconds 500 }
    Assert-Equal "$(Get-Name 'StatusTitle') $(Get-Name 'NotesText')".Trim() "Version $version is installed" 'the window installs everything'
}
if ($window) { Start-Sleep -Seconds 1; $window.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close(); Start-Sleep -Seconds 2 }
Assert-Equal (Invoke-Msi 'window-remove' "/x `"$Msi`" /quiet") 0 'removal'
Assert-Equal "$(Test-Path $folder) $(@(Get-Entry).Count)" 'False 0' 'the package is gone'
Assert-NoConsole 'no console or Windhawk window'

if ($script:failures) { Write-Host "$($script:failures) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All passed' -ForegroundColor Green
