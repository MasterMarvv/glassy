<#
.SYNOPSIS
    Removes Glassy and restores the look saved by install.ps1.
#>
param()

. (Join-Path $PSScriptRoot 'scripts\common.ps1')
trap { Write-InstallLog 'error' $_.Exception.Message; break }
$paths = Get-GlassyPath
if (-not (Test-Path $paths.State)) { Write-Note 'Glassy is not installed for this user.'; exit 1 }
Start-InstallLog $paths.Log 'Remove'
$state = Read-JsonFile $paths.State
$complete = $true

try { Remove-TaskbarEdge $paths.Edge }
catch { $complete = $false; Write-Note "Taskbar helper: $($_.Exception.Message)" }

if (Test-Path $paths.Windhawk) {
    Write-Step 'Windhawk mods'
    $code = Invoke-WindhawkScript $PSScriptRoot @('-Action', 'Remove', '-StatePath', ('"{0}"' -f $paths.Windhawk))
    if ($code -eq 0) { Write-Ok 'Removed' } else { $complete = $false; Write-Note "Not everything was removed (code $code). Open Windhawk to check." }
}

Write-Step 'Widgets'
$exe = Get-RainmeterExe
$skins = Join-Path (Get-RainmeterSkinPath) 'Glassy'
if ($exe -and (Get-Process Rainmeter -ErrorAction SilentlyContinue)) {
    foreach ($skin in 'Clock', 'System', 'Media') { & $exe '!DeactivateConfig' "Glassy\$skin" }
    Start-Sleep -Seconds 2
}
if (Test-Path $skins) { Remove-Item $skins -Recurse -Force }
Write-Ok 'Removed. Rainmeter itself stays installed.'

Write-Step 'Windows Terminal'
if (Test-Path $paths.Terminal) { Remove-Item $paths.Terminal -Recurse -Force }
Write-Ok 'Removed'

Write-Step 'Taskbar and theme'
Set-TaskbarAutoHide ([bool]$state.taskbarAutoHide)
Set-RegistryDword $PersonalizeKey 'EnableTransparency' $state.enableTransparency
Set-RegistryDword $PersonalizeKey 'ColorPrevalence' $state.colorPrevalence
if ($state.previousTheme -and (Test-Path $state.previousTheme)) {
    # Keep theme and wallpaper: Windows goes on using both files.
    Write-Host '  Restoring in the background, this takes a few seconds ...'
    if (Set-WindowsTheme $PSScriptRoot $state.previousTheme) { Write-Ok 'Your previous theme is back.' }
    else { Write-Ok 'Your previous wallpaper, colours and mode are back.' }
} else {
    Write-Note 'No saved theme. Pick one under Settings > Personalization > Themes.'
}
foreach ($m in 'Dark', 'Light') {
    Remove-Item (Join-Path $paths.Themes "Glassy $m.theme"), (Join-Path $paths.Root "glassy-$($m.ToLower()).jpg") -Force -ErrorAction SilentlyContinue
}

if ($complete) {
    Remove-Item $paths.State, $paths.Windhawk, $paths.Settings, $paths.Shortcut, $paths.Log -Force -ErrorAction SilentlyContinue
    # A virus scanner may hold on to a file for a moment, so try more than once.
    for ($i = 0; $i -lt 10; $i++) {
        $left = @($paths.App, $paths.Update | Where-Object { Test-Path $_ })
        if (-not $left) { break }
        if ($i) { Start-Sleep -Milliseconds 300 }
        Remove-Item $left -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "`nDone." -ForegroundColor Cyan
    Write-Host "Your old wallpaper and theme file stay in $($paths.Backup) because Windows uses them."
} else {
    Write-Host "`nFinished with warnings. The backup is kept in $($paths.Backup), so you can run this again." -ForegroundColor Yellow
}
