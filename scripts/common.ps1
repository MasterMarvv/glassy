# Shared helpers. Dot-sourced by install.ps1, uninstall.ps1 and scripts/windhawk.ps1.
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII only.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:PersonalizeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'

function Write-Step([string]$Text) { Write-Host "`n$Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text) { Write-Host "  [ok] $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "  [!]  $Text" -ForegroundColor Yellow }

# ---- INI / .theme text (pure functions, covered by tests/run.ps1) ---------------------------

function Set-IniValue([string]$Text, [string]$Section, [string]$Key, [string]$Value) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($Text -split "`r?`n")) { $lines.Add($l) }
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq "[$Section]") { $start = $i; break }
    }
    if ($start -lt 0) {
        while ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -eq '') { $lines.RemoveAt($lines.Count - 1) }
        if ($lines.Count -gt 0) { $lines.Add('') }
        $lines.Add("[$Section]"); $lines.Add("$Key=$Value"); $lines.Add('')
        return ($lines -join "`r`n")
    }
    $last = $start
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i].Trim()
        if ($line.StartsWith('[')) { break }
        if ($line -match '^([^=;]+)=' -and $Matches[1].Trim() -eq $Key) {
            $lines[$i] = "$Key=$Value"
            return ($lines -join "`r`n")
        }
        if ($line -ne '') { $last = $i }
    }
    $lines.Insert($last + 1, "$Key=$Value")
    return ($lines -join "`r`n")
}

function Get-IniValue([string]$Text, [string]$Section, [string]$Key) {
    $inside = $false
    foreach ($l in ($Text -split "`r?`n")) {
        $line = $l.Trim()
        if ($line.StartsWith('[')) { $inside = ($line -eq "[$Section]"); continue }
        if ($inside -and $line -match '^([^=;]+)=(.*)$' -and $Matches[1].Trim() -eq $Key) { return $Matches[2].Trim() }
    }
    return $null
}

# Removes a whole section, or only the keys of it that match -KeyPattern.
function Remove-IniPart([string]$Text, [string]$Section, [string]$KeyPattern) {
    $out = New-Object System.Collections.Generic.List[string]
    $inside = $false
    foreach ($l in ($Text -split "`r?`n")) {
        $line = $l.Trim()
        if ($line.StartsWith('[')) { $inside = ($line -eq "[$Section]") }
        if ($inside) {
            if (-not $KeyPattern) { continue }
            if ($line -match '^([^=;]+)=' -and $Matches[1].Trim() -match $KeyPattern) { continue }
        }
        $out.Add($l)
    }
    return ($out -join "`r`n")
}

# Turns the user's current theme into the Glassy theme. Cursors, sounds and desktop icons stay as they are.
function ConvertTo-GlassyTheme([string]$BaseText, [string]$Wallpaper, [string]$Mode, [string]$Accent) {
    $t = $BaseText
    $t = Remove-IniPart $t 'Slideshow' ''
    $t = Remove-IniPart $t 'Theme' '^(ThemeId|BrandImage)$'
    $t = Remove-IniPart $t 'Control Panel\Desktop' '^Wallpaper\d+(\..+)?$'
    $t = Set-IniValue $t 'Theme' 'DisplayName' "Glassy $Mode"
    $t = Set-IniValue $t 'Control Panel\Desktop' 'Wallpaper' $Wallpaper
    $t = Set-IniValue $t 'Control Panel\Desktop' 'TileWallpaper' '0'
    $t = Set-IniValue $t 'Control Panel\Desktop' 'WallpaperStyle' '10'
    foreach ($k in 'MultimonBackgrounds', 'WindowsSpotlight') {
        if ($null -ne (Get-IniValue $t 'Control Panel\Desktop' $k)) { $t = Set-IniValue $t 'Control Panel\Desktop' $k '0' }
    }
    $t = Set-IniValue $t 'VisualStyles' 'AutoColorization' '0'
    $t = Set-IniValue $t 'VisualStyles' 'ColorizationColor' "0XC4$Accent"
    $t = Set-IniValue $t 'VisualStyles' 'SystemMode' $Mode
    $t = Set-IniValue $t 'VisualStyles' 'AppMode' $Mode
    return $t
}

# .theme and Rainmeter files are read through the Windows INI API: ANSI, or UTF-16 for other characters.
function Write-IniFile([string]$Path, [string]$Text) {
    if ($Text -match '[^\x00-\x7F]') { $enc = New-Object System.Text.UnicodeEncoding($false, $true) }
    else { $enc = New-Object System.Text.ASCIIEncoding }
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Read-IniFile([string]$Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $ms = New-Object System.IO.MemoryStream(, $bytes)
    $reader = New-Object System.IO.StreamReader($ms, [System.Text.Encoding]::Default, $true)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Write-JsonFile([string]$Path, $Data) {
    $json = ConvertTo-Json -InputObject $Data -Depth 12
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-JsonFile([string]$Path) {
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

# ---- Windows ----------------------------------------------------------------------------------

function Get-RegistryValue([string]$Path, [string]$Name) {
    $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $null }
    return $item.$Name
}

function Set-RegistryDword([string]$Path, [string]$Name, $Value) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    if ($null -eq $Value) { Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue }
    else { New-ItemProperty -Path $Path -Name $Name -Value ([int]$Value) -PropertyType DWord -Force | Out-Null }
}

function Initialize-AppBarApi {
    if ('Glassy.AppBar' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Glassy {
    public static class AppBar {
        [StructLayout(LayoutKind.Sequential)]
        struct RECT { public int left, top, right, bottom; }
        [StructLayout(LayoutKind.Sequential)]
        struct APPBARDATA {
            public uint cbSize; public IntPtr hWnd; public uint uCallbackMessage; public uint uEdge;
            public RECT rc; public IntPtr lParam;
        }
        [DllImport("shell32.dll")]
        static extern UIntPtr SHAppBarMessage(uint message, ref APPBARDATA data);
        const uint ABM_GETSTATE = 4, ABM_SETSTATE = 10;
        const int ABS_AUTOHIDE = 1;
        static APPBARDATA New() {
            APPBARDATA d = new APPBARDATA();
            d.cbSize = (uint)Marshal.SizeOf(typeof(APPBARDATA));
            return d;
        }
        public static bool AutoHide {
            get { APPBARDATA d = New(); return ((ulong)SHAppBarMessage(ABM_GETSTATE, ref d) & ABS_AUTOHIDE) != 0; }
            set { APPBARDATA d = New(); d.lParam = (IntPtr)(value ? ABS_AUTOHIDE : 0); SHAppBarMessage(ABM_SETSTATE, ref d); }
        }
    }
}
'@
}

function Get-TaskbarAutoHide { Initialize-AppBarApi; return [Glassy.AppBar]::AutoHide }
function Set-TaskbarAutoHide([bool]$Enabled) { Initialize-AppBarApi; [Glassy.AppBar]::AutoHide = $Enabled }

function Get-RainmeterExe {
    foreach ($dir in $env:ProgramFiles, $env:ProgramW6432) {
        if ($dir) { $exe = Join-Path $dir 'Rainmeter\Rainmeter.exe'; if (Test-Path $exe) { return $exe } }
    }
    return $null
}

function Get-RainmeterSkinPath {
    $ini = Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini'
    if (Test-Path $ini) {
        $p = Get-IniValue (Read-IniFile $ini) 'Rainmeter' 'SkinPath'
        if ($p) { return [Environment]::ExpandEnvironmentVariables($p) }
    }
    return (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins')
}

function Get-GlassyPath {
    $root = Join-Path $env:LOCALAPPDATA 'Glassy'
    return @{
        Root     = $root
        Backup   = Join-Path $root 'backup'
        State    = Join-Path $root 'backup\state.json'
        Windhawk = Join-Path $root 'backup\windhawk.json'
        Themes   = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Themes'
        Terminal = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\Glassy'
    }
}

# Windhawk needs administrator rights, everything else does not. Only that part is elevated.
function Invoke-WindhawkScript([string]$ScriptRoot, [string[]]$Arguments) {
    $file = Join-Path $ScriptRoot 'scripts\windhawk.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $file, ($Arguments -join ' ')
    try {
        $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argLine -Verb RunAs -Wait -PassThru
        return $p.ExitCode
    } catch {
        Write-Note "Not elevated: $($_.Exception.Message)"
        return 1223
    }
}
