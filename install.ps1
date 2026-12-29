<#
.SYNOPSIS
    Installs the Glassy look for Windows 11.
.PARAMETER Mode
    Dark or Light. Without it, the last choice is used again (the first time: Dark).
.PARAMETER Skip
    Parts to leave out: Theme, AutoHide, Terminal, Widgets, Windhawk. Also remembered; -Skip None installs everything.
.PARAMETER ModeOnly
    Only switches between dark and light (theme and widgets) and leaves everything else alone.
.EXAMPLE
    .\install.ps1 -Mode Light -Skip Widgets,Windhawk
#>
param(
    [ValidateSet('Dark', 'Light')][string]$Mode = 'Dark',
    [string[]]$Skip = @(),
    [switch]$ModeOnly
)

. (Join-Path $PSScriptRoot 'scripts\common.ps1')
trap { Write-InstallLog 'error' $_.Exception.Message; break }
$paths = Get-GlassyPath
Start-InstallLog $paths.Log "Install $((Read-JsonFile (Join-Path $PSScriptRoot 'glassy.json')).version)"

if (Test-Path $paths.Settings) {
    $saved = Read-JsonFile $paths.Settings
    if (-not $PSBoundParameters.ContainsKey('Mode')) { $Mode = $saved.mode }
    if (-not $PSBoundParameters.ContainsKey('Skip')) { $Skip = @($saved.skip) }
}
# "-File install.ps1 -Skip A,B" arrives as one string, so split it here.
$Skip = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne 'None' })
$parts = 'Theme', 'AutoHide', 'Terminal', 'Widgets', 'Windhawk'
foreach ($s in $Skip) { if ($parts -notcontains $s) { throw "Unknown part '$s'. Valid: $($parts -join ', ')" } }

$build = [int](Get-RegistryValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'CurrentBuildNumber')
if ($build -lt 22621) { throw "Glassy needs Windows 11 22H2 (build 22621) or later. This is build $build." }

New-Item -ItemType Directory -Force -Path $paths.Root, $paths.Backup, $paths.Themes | Out-Null
$choice = @{ mode = $Mode; skip = $Skip }
if ($ModeOnly) { $Skip = @($Skip + 'AutoHide', 'Terminal', 'Windhawk') }

# ---- remember the current look (first run only) -------------------------------------------------
if (-not (Test-Path $paths.State)) {
    Write-Step 'Saving your current look'
    $state = @{
        version            = 1
        enableTransparency = Get-RegistryValue $PersonalizeKey 'EnableTransparency'
        colorPrevalence    = Get-RegistryValue $PersonalizeKey 'ColorPrevalence'
        taskbarAutoHide    = Get-TaskbarAutoHide
        previousTheme      = $null
    }
    $current = Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes' 'CurrentTheme'
    if ($current -and (Test-Path $current)) {
        $text = Read-IniFile $current
        # The wallpaper may live somewhere temporary, so keep our own copy of it.
        $wallpaper = Get-IniValue $text 'Control Panel\Desktop' 'Wallpaper'
        if ($wallpaper) {
            $source = [Environment]::ExpandEnvironmentVariables($wallpaper)
            if (-not (Test-Path $source)) { $source = Join-Path $env:APPDATA 'Microsoft\Windows\Themes\TranscodedWallpaper' }
            if (Test-Path $source) {
                $ext = [System.IO.Path]::GetExtension($source); if (-not $ext) { $ext = '.jpg' }
                $copy = Join-Path $paths.Backup "wallpaper$ext"
                if ($source -ne $copy) { Copy-Item $source $copy -Force }
                $text = Set-IniValue $text 'Control Panel\Desktop' 'Wallpaper' $copy
            }
        }
        $text = Set-IniValue (Remove-IniPart $text 'Theme' '^(ThemeId|DisplayName)$') 'Theme' 'DisplayName' 'Before Glassy'
        $state.previousTheme = Join-Path $paths.Backup 'Before Glassy.theme'
        Write-IniFile $state.previousTheme $text
    }
    Write-JsonFile $paths.State $state
    Write-Ok "Saved to $($paths.Backup)"
}
$state = Read-JsonFile $paths.State

# ---- theme: wallpaper, dark/light, accent colour, transparency ----------------------------------
if ($Skip -notcontains 'Theme') {
    Write-Step "Theme: Glassy $Mode"
    $wallpaper = Join-Path $paths.Root "glassy-$($Mode.ToLower()).jpg"
    Copy-Item (Join-Path $PSScriptRoot "wallpaper\glassy-$($Mode.ToLower()).jpg") $wallpaper -Force
    Set-RegistryDword $PersonalizeKey 'EnableTransparency' 1
    Set-RegistryDword $PersonalizeKey 'ColorPrevalence' 0      # a solid accent colour would hide the glass

    $base = $state.previousTheme
    if (-not $base -or -not (Test-Path $base) -or (Get-IniValue (Read-IniFile $base) 'VisualStyles' 'HighContrast')) {
        $base = Join-Path $env:SystemRoot 'Resources\Themes\aero.theme'
    }
    $accent = @{ Dark = '1F9FB3'; Light = '007E94' }[$Mode]
    $theme = Join-Path $paths.Themes "Glassy $Mode.theme"
    Write-IniFile $theme (ConvertTo-GlassyTheme (Read-IniFile $base) $wallpaper $Mode $accent)
    Write-Host '  Applying in the background, this takes a few seconds ...'
    if (Set-WindowsTheme $PSScriptRoot $theme) { Write-Ok 'Applied' }
    else { Write-Ok 'Applied (wallpaper, colours and mode were set directly)' }
}

Write-JsonFile $paths.Settings $choice      # after the theme, so the saved mode is the one on screen

# ---- taskbar slides away and comes back on hover --------------------------------------------------
if ($Skip -notcontains 'AutoHide') {
    Write-Step 'Taskbar'
    Set-TaskbarAutoHide $true
    Write-Ok 'Hides itself. Move the mouse to the bottom edge to bring it back.'
}

# ---- Windows Terminal -------------------------------------------------------------------------------
if ($Skip -notcontains 'Terminal') {
    Write-Step 'Windows Terminal'
    New-Item -ItemType Directory -Force -Path $paths.Terminal | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'terminal\glassy.json') $paths.Terminal -Force
    Write-Ok 'Colours and acrylic added. They show up after restarting Terminal.'
}

# ---- widgets ---------------------------------------------------------------------------------------
if ($Skip -notcontains 'Widgets') {
    Write-Step 'Desktop widgets (Rainmeter)'
    $exe = Get-RainmeterExe
    $fresh = $false
    # Started by the MSI, the search path of the user is missing.
    $winget = @('winget', "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe" | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue })
    if (-not $exe -and $winget) {
        Write-Host '  Installing Rainmeter with winget ...'
        & $winget[0] install --id Rainmeter.Rainmeter --exact --silent --accept-package-agreements --accept-source-agreements | Out-Host
        $exe = Get-RainmeterExe
        $fresh = [bool]$exe
    }
    if (-not $exe) {
        Write-Note 'Rainmeter is missing. Install it from https://www.rainmeter.net and run this installer again.'
    } elseif ((Get-Item $exe).VersionInfo.FileMajorPart -lt 5) {
        Write-Note 'The widgets need Rainmeter 5.0 or later. Please update Rainmeter and run this installer again.'
    } else {
        $target = Join-Path (Get-RainmeterSkinPath) 'Glassy'
        $vars = Join-Path $target '@Resources\Variables.inc'
        $keep = if (Test-Path $vars) { [System.IO.File]::ReadAllBytes($vars) } else { $null }
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        Copy-Item (Join-Path $PSScriptRoot 'skins\Glassy\*') $target -Recurse -Force
        if ($keep) { [System.IO.File]::WriteAllBytes($vars, $keep) }       # your own settings survive updates
        elseif ((Get-Culture).TwoLetterISOLanguageName -eq 'de') {
            Write-IniFile $vars (Set-IniValue (Read-IniFile $vars) 'Variables' 'DateFormat' '%A, %#d. %B')
        }
        Copy-Item (Join-Path $target "@Resources\Theme-$Mode.inc") (Join-Path $target '@Resources\Theme.inc') -Force

        if (-not (Get-Process Rainmeter -ErrorAction SilentlyContinue)) { Start-Process $exe; Start-Sleep -Seconds 4 }
        if ($fresh) { & $exe '!Skin:Unload' '*'; Start-Sleep -Seconds 1 }      # Rainmeter's own demo skins
        & $exe '!RefreshApp'; Start-Sleep -Seconds 2
        $y = 40
        foreach ($skin in @(@('Clock', 156), @('System', 200), @('Media', 104))) {
            $config = "Glassy\$($skin[0])"
            & $exe '!ActivateConfig' $config "$($skin[0]).ini"
            Start-Sleep -Milliseconds 700
            if (-not $keep) { & $exe '!SetWindowPosition' '360R' "$y" '0' '0' $config }
            $y += $skin[1] + 16
        }
        Write-Ok 'Clock, system and media widgets are on the desktop. Drag them wherever you like.'
    }
}

# ---- taskbar, Start, Explorer, Settings, windows ----------------------------------------------------
if ($Skip -notcontains 'Windhawk') {
    Write-Step 'Glass for taskbar, Start, notifications, Explorer, Settings and windows (Windhawk)'
    Write-Host '  Windows asks for administrator rights now. After that this takes a few minutes.'
    $code = Invoke-WindhawkScript $PSScriptRoot @('-Action', 'Install', '-StatePath', ('"{0}"' -f $paths.Windhawk))
    if ($code -eq 0) { Write-Ok 'All Windhawk mods are active.' }
    else { Write-Note "Not everything worked (code $code). You can run the installer again at any time. Details: $($paths.Log)" }

    try {
        Install-TaskbarEdge $PSScriptRoot $paths.Edge
        Write-Ok 'The hidden taskbar comes back along the whole bottom edge.'
    } catch { Write-Note "The hidden taskbar only comes back in the middle of the bottom edge: $($_.Exception.Message)" }
}

# ---- app: updates, dark/light, removal ----------------------------------------------------------------
Write-Step 'Glassy app'
Copy-GlassyApp $PSScriptRoot $paths.App
New-GlassyShortcut $paths.Shortcut $paths.App
Write-Ok "Version $((Read-JsonFile (Join-Path $PSScriptRoot 'glassy.json')).version). Look for Glassy in the start menu to update, switch or remove it."

Write-Host "`nDone." -ForegroundColor Cyan
Write-Host 'Classic windows that were already open (Control Panel, Registry Editor, ...) can be hard to read now:'
Write-Host 'close and open them once. If something still looks old after that, sign out and in.'
Write-Host 'To go back: Uninstall.cmd, or the Glassy app in the start menu'
