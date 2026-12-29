# Shared helpers. Dot-sourced by install.ps1, uninstall.ps1 and scripts/windhawk.ps1.
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII only.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:PersonalizeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'

# The Glassy app runs the installer without a window and follows it through this file.
# Everything is kept in install.log as well, because a silent installation has no other place to report a problem.
$script:InstallLog = $null
function Write-InstallLog([string]$Kind, [string]$Text) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        if ($env:GLASSY_LOG) { [System.IO.File]::AppendAllText($env:GLASSY_LOG, "$Kind|$Text`n", $utf8) }
        if ($InstallLog) { [System.IO.File]::AppendAllText($InstallLog, "$(Get-Date -Format 's')  $($Kind.PadRight(5)) $Text`r`n", $utf8) }
    } catch { Write-Verbose "Log: $($_.Exception.Message)" }
}

function Start-InstallLog([string]$Path, [string]$Title) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent) | Out-Null
    if ((Test-Path $Path) -and (Get-Item $Path).Length -gt 200KB) { Remove-Item $Path -Force -ErrorAction SilentlyContinue }
    $script:InstallLog = $Path
    Write-InstallLog 'start' $Title
}

function Write-Step([string]$Text) { Write-Host "`n$Text" -ForegroundColor Cyan; Write-InstallLog 'step' $Text }
function Write-Ok([string]$Text) { Write-Host "  [ok] $Text" -ForegroundColor Green; Write-InstallLog 'ok' $Text }
function Write-Note([string]$Text) { Write-Host "  [!]  $Text" -ForegroundColor Yellow; Write-InstallLog 'note' $Text }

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

# ---- applying a theme in the background ---------------------------------------------------------

# The style numbers of a theme file -> center 0, tile 1, stretch 2, fit 3, fill 4, span 5
function Get-WallpaperPosition([string]$Style, [string]$Tile) {
    if ($Tile -eq '1') { return 1 }
    switch ($Style) { '0' { return 0 } '2' { return 2 } '6' { return 3 } '22' { return 5 } default { return 4 } }
}

# What a .theme file asks for, as far as Glassy can check it or set it on its own.
function Get-ThemeLook([string]$Text) {
    $wallpaper = Get-IniValue $Text 'Control Panel\Desktop' 'Wallpaper'
    if ($wallpaper) { $wallpaper = [Environment]::ExpandEnvironmentVariables($wallpaper) }
    $accent = $null
    if ("$(Get-IniValue $Text 'VisualStyles' 'ColorizationColor')" -match '^0x[0-9a-f]{2}([0-9a-f]{6})$') { $accent = $Matches[1].ToUpperInvariant() }
    return @{
        AppMode    = Get-IniValue $Text 'VisualStyles' 'AppMode'
        SystemMode = Get-IniValue $Text 'VisualStyles' 'SystemMode'
        Accent     = $accent
        AutoAccent = ((Get-IniValue $Text 'VisualStyles' 'AutoColorization') -eq '1')
        Wallpaper  = $wallpaper
        Position   = Get-WallpaperPosition (Get-IniValue $Text 'Control Panel\Desktop' 'WallpaperStyle') (Get-IniValue $Text 'Control Panel\Desktop' 'TileWallpaper')
        # Windows manages the picture itself for a slideshow or Spotlight.
        Managed    = ($Text -match '(?m)^\s*\[Slideshow\]') -or ((Get-IniValue $Text 'Control Panel\Desktop' 'WindowsSpotlight') -eq '1')
    }
}

# Eight shades as Windows stores them (red, green, blue, 0): three lighter, the accent, three darker, one spare.
function Get-AccentPalette([string]$Accent) {
    $rgb = foreach ($i in 0, 2, 4) { [Convert]::ToInt32($Accent.Substring($i, 2), 16) }
    $bytes = New-Object System.Collections.Generic.List[byte]
    foreach ($mix in 0.65, 0.42, 0.2, 0, -0.2, -0.4, -0.6, 0) {
        foreach ($c in $rgb) {
            if ($mix -ge 0) { $v = $c + (255 - $c) * $mix } else { $v = $c * (1 + $mix) }
            $bytes.Add([byte][Math]::Round($v))
        }
        $bytes.Add([byte]0)
    }
    return , $bytes.ToArray()
}

# "AARRGGBB" -> the signed number the registry provider expects for a DWORD
function ConvertTo-Dword([string]$Hex) { return [BitConverter]::ToInt32([BitConverter]::GetBytes([Convert]::ToUInt32($Hex, 16)), 0) }

function Initialize-DesktopApi {
    if ('Glassy.Desktop' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Glassy {
    [ComImport, Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDesktopWallpaper {
        void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitor, [MarshalAs(UnmanagedType.LPWStr)] string path);
        void GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitor, [MarshalAs(UnmanagedType.LPWStr)] out string path);
        void GetMonitorDevicePathAt(uint index, out IntPtr path);
        void GetMonitorDevicePathCount(out uint count);
        void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string monitor, IntPtr rect);
        void SetBackgroundColor(uint color);
        void GetBackgroundColor(out uint color);
        void SetPosition(int position);
    }
    public static class Desktop {
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam, string lParam, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool SystemParametersInfo(uint action, uint param, string value, uint flags);

        static IDesktopWallpaper Open() {
            return (IDesktopWallpaper)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD"), true));
        }
        // Empty when the monitors show different pictures.
        public static string GetWallpaper() { string path; Open().GetWallpaper(null, out path); return path ?? ""; }
        public static void SetWallpaper(string path, int position) {
            try {
                IDesktopWallpaper d = Open();
                d.SetPosition(position);
                d.SetWallpaper(null, path);
            } catch (Exception) {
                if (!SystemParametersInfo(0x14, 0, path, 3)) throw;
            }
        }
        // Tells the taskbar, Explorer and all open windows to read mode, colours and transparency again.
        public static void Refresh() {
            IntPtr result;
            SendMessageTimeout((IntPtr)0xffff, 0x1A, IntPtr.Zero, "ImmersiveColorSet", 2, 1000, out result);
        }
    }
}
'@
}

function Get-DesktopWallpaper { Initialize-DesktopApi; try { return [Glassy.Desktop]::GetWallpaper() } catch { return '' } }
function Set-DesktopWallpaper([string]$Path, [int]$Position) { Initialize-DesktopApi; [Glassy.Desktop]::SetWallpaper($Path, $Position) }
function Update-DesktopColor { Initialize-DesktopApi; [Glassy.Desktop]::Refresh() }

function Test-ThemeMode($Look) {
    foreach ($pair in @('AppMode', 'AppsUseLightTheme'), @('SystemMode', 'SystemUsesLightTheme')) {
        $want = $Look[$pair[0]]
        if (-not $want) { continue }
        if ([string](Get-RegistryValue $PersonalizeKey $pair[1]) -ne [string][int]($want -eq 'Light')) { return $false }
    }
    return $true
}

function Test-ThemeWallpaper($Look) {
    if ($Look.Managed -or -not $Look.Wallpaper) { return $true }
    return ((Get-DesktopWallpaper) -eq $Look.Wallpaper)
}

function Start-ThemeHelper([string]$ScriptRoot, [string]$Path) {
    $argLine = '-NoProfile -Sta -ExecutionPolicy Bypass -File "{0}" -Path "{1}"' -f (Join-Path $ScriptRoot 'scripts\apply-theme.ps1'), $Path
    try {
        $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argLine -WindowStyle Hidden -PassThru
        if (-not $p.WaitForExit(45000)) { $p.Kill() }
    } catch { Write-Verbose "Theme helper: $($_.Exception.Message)" }
}

function Set-ThemeModeDirectly($Look) {
    if ($Look.AppMode) { Set-RegistryDword $PersonalizeKey 'AppsUseLightTheme' ([int]($Look.AppMode -eq 'Light')) }
    if ($Look.SystemMode) { Set-RegistryDword $PersonalizeKey 'SystemUsesLightTheme' ([int]($Look.SystemMode -eq 'Light')) }
    Set-RegistryDword 'HKCU:\Control Panel\Desktop' 'AutoColorization' ([int]$Look.AutoAccent)
    if (-not $Look.Accent -or $Look.AutoAccent) { return }
    $palette = Get-AccentPalette $Look.Accent
    $abgr = { param($i) ConvertTo-Dword ('FF{0:X2}{1:X2}{2:X2}' -f $palette[$i + 2], $palette[$i + 1], $palette[$i]) }
    $dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
    $explorer = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    Set-RegistryDword $dwm 'AccentColor' (& $abgr 12)
    Set-RegistryDword $dwm 'ColorizationColor' (ConvertTo-Dword "C4$($Look.Accent)")
    Set-RegistryDword $dwm 'ColorizationAfterglow' (ConvertTo-Dword "C4$($Look.Accent)")
    Set-RegistryDword $explorer 'AccentColorMenu' (& $abgr 12)
    Set-RegistryDword $explorer 'StartColorMenu' (& $abgr 16)
    New-ItemProperty -Path $explorer -Name 'AccentPalette' -Value ([byte[]]$palette) -PropertyType Binary -Force | Out-Null
}

# Applies a .theme file without any window. Returns $true if Windows took over the theme as a whole,
# $false if Glassy had to set wallpaper, colours or mode itself.
function Set-WindowsTheme([string]$ScriptRoot, [string]$Path) {
    $look = Get-ThemeLook (Read-IniFile $Path)
    Start-ThemeHelper $ScriptRoot $Path
    for ($i = 0; $i -lt 16 -and -not ((Test-ThemeMode $look) -and (Test-ThemeWallpaper $look)); $i++) { Start-Sleep -Milliseconds 500 }

    $active = [System.IO.Path]::GetFileName([string](Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes' 'CurrentTheme'))
    $whole = ($active -eq [System.IO.Path]::GetFileName($Path)) -and (Test-ThemeMode $look)
    if (-not $whole) { Set-ThemeModeDirectly $look }
    if (-not (Test-ThemeWallpaper $look)) {
        $whole = $false
        try { Set-DesktopWallpaper $look.Wallpaper $look.Position }
        catch { Write-Note "Windows refused the wallpaper. You can set it yourself: $($look.Wallpaper)" }
    }
    Update-DesktopColor
    return $whole
}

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
        Settings = Join-Path $root 'settings.json'
        App      = Join-Path $root 'app'
        Update   = Join-Path $root 'update'
        Log      = Join-Path $root 'install.log'
        Edge     = Join-Path $root 'bin\GlassyTaskbarEdge.exe'
        Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Glassy.lnk'
        Themes   = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Themes'
        Terminal = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\Glassy'
    }
}

# ---- the Glassy app (start menu entry, updates) -----------------------------------------------------

# Copies everything the app and a later repair or removal need. Files that no longer exist are dropped.
function Copy-GlassyApp([string]$Source, [string]$Target) {
    $from = [System.IO.Path]::GetFullPath($Source).TrimEnd('\', '/')
    $to = [System.IO.Path]::GetFullPath($Target).TrimEnd('\', '/')
    if ($from -eq $to) { return }
    $keep = @{}
    foreach ($item in 'app', 'scripts', 'skins', 'terminal', 'wallpaper', 'windhawk', 'glassy.json', 'install.ps1', 'uninstall.ps1', 'LICENSE') {
        $path = Join-Path $from $item
        foreach ($file in @(Get-Item $path) + @(Get-ChildItem $path -Recurse -Force)) {
            if ($file.PSIsContainer) { continue }
            $relative = $file.FullName.Substring($from.Length + 1)
            $copy = Join-Path $to $relative
            $keep[$relative] = $true
            New-Item -ItemType Directory -Force -Path (Split-Path $copy -Parent) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $copy -Force
        }
    }
    foreach ($file in Get-ChildItem $to -Recurse -Force) {
        if (-not $file.PSIsContainer -and -not $keep.ContainsKey($file.FullName.Substring($to.Length + 1))) { Remove-Item -LiteralPath $file.FullName -Force }
    }
}

# conhost --headless starts PowerShell without a console window flashing up.
function New-GlassyShortcut([string]$Path, [string]$AppFolder) {
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($Path)
    $link.TargetPath = "$env:SystemRoot\System32\conhost.exe"
    $link.Arguments = '--headless "{0}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Sta -ExecutionPolicy Bypass -File "{1}"' -f $env:SystemRoot, (Join-Path $AppFolder 'app\Glassy.ps1')
    $link.WorkingDirectory = $env:SystemRoot
    $link.IconLocation = "$(Join-Path $AppFolder 'app\glassy.ico'),0"
    $link.Description = 'Glassy'
    $link.Save()
}

# ---- taskbar edge: a small background program, see taskbar-edge.cs --------------------------------------

$script:RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Stop-TaskbarEdge([string]$Exe) {
    if (-not (Test-Path $Exe)) { return }
    $running = @(Get-Process GlassyTaskbarEdge -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe })
    $p = Start-Process -FilePath $Exe -ArgumentList '-stop' -PassThru
    if (-not $p.WaitForExit(10000)) { $p.Kill() }
    # It says goodbye a moment before Windows lets go of the file.
    foreach ($r in $running) { [void]$r.WaitForExit(5000) }
}

# Compiled here instead of downloaded, so that the source is all there is to trust.
function Install-TaskbarEdge([string]$ScriptRoot, [string]$Exe) {
    $csc = 'Framework64', 'FrameworkArm64', 'Framework' | ForEach-Object { Join-Path $env:SystemRoot "Microsoft.NET\$_\v4.0.30319\csc.exe" } |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $csc) { throw 'The C# compiler of Windows is missing.' }
    Stop-TaskbarEdge $Exe
    New-Item -ItemType Directory -Force -Path (Split-Path $Exe -Parent) | Out-Null
    $source = Join-Path $ScriptRoot 'scripts\taskbar-edge.cs'
    $result = & $csc /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ "/out:$Exe" $source
    if ($LASTEXITCODE) { throw "The taskbar helper could not be compiled: $($result -join ' ')" }
    if (-not (Test-Path $RunKey)) { New-Item -Path $RunKey -Force | Out-Null }      # missing on a fresh account
    New-ItemProperty -Path $RunKey -Name 'GlassyTaskbarEdge' -Value "`"$Exe`"" -PropertyType String -Force | Out-Null
    Start-Process -FilePath $Exe
}

function Remove-TaskbarEdge([string]$Exe) {
    Remove-ItemProperty -Path $RunKey -Name 'GlassyTaskbarEdge' -ErrorAction SilentlyContinue
    Stop-TaskbarEdge $Exe
    $folder = Split-Path $Exe -Parent
    # A virus scanner may hold on to the file as well, so try more than once.
    for ($i = 0; $i -lt 10 -and (Test-Path $folder); $i++) {
        if ($i) { Start-Sleep -Milliseconds 300 }
        Remove-Item $folder -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $folder) { Write-Note "This folder is still in use. You can delete it later: $folder" }
}

# Reports the lines that were added to a log since the last call. Returns how far it got.
function Copy-InstallLog([string]$Path, [int]$Done) {
    if (-not (Test-Path $Path)) { return $Done }
    try {
        $stream = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
        try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } catch { return $Done }
    $lines = @($text -split "`n")      # the last one is empty or not complete yet
    for (; $Done -lt $lines.Count - 1; $Done++) {
        $kind, $message = $lines[$Done] -split '\|', 2
        switch ($kind) {
            'step' { Write-Step $message }
            'ok' { Write-Ok $message }
            'note' { Write-Note $message }
        }
    }
    return $Done
}

# Windhawk needs administrator rights, everything else does not. Only that part is elevated.
# It runs without a window. An elevated process does not get our environment, so it is told where to report to.
function Invoke-WindhawkScript([string]$ScriptRoot, [string[]]$Arguments) {
    $file = Join-Path $ScriptRoot 'scripts\windhawk.ps1'
    $log = Join-Path ([System.IO.Path]::GetTempPath()) ('glassy-' + [guid]::NewGuid().ToString('N') + '.log')
    $argLine = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" {1} -LogPath "{2}"' -f $file, ($Arguments -join ' '), $log
    $done = 0
    try {
        $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argLine -Verb RunAs -WindowStyle Hidden -PassThru
        $null = $p.Handle      # otherwise the exit code is lost
        while (-not $p.WaitForExit(300)) { $done = Copy-InstallLog $log $done }
        $done = Copy-InstallLog $log $done
        return $p.ExitCode
    } catch {
        Write-Note "Not elevated: $($_.Exception.Message)"
        return 1223
    } finally { Remove-Item $log -Force -ErrorAction SilentlyContinue }
}
