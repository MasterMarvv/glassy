# Tests that need neither Windhawk nor Rainmeter. They run on Windows PowerShell 5.1 and PowerShell 7 (any OS):
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/common.ps1')
$script:failures = 0
function Assert-Equal($Actual, $Expected, [string]$What) {
    if ("$Actual" -ceq "$Expected") { Write-Host "  ok    $What" }
    else { $script:failures++; Write-Host "  FAIL  $What`n        expected: $Expected`n        actual:   $Actual" -ForegroundColor Red }
}

Write-Host 'Syntax and encoding'
foreach ($f in Get-ChildItem $repo -Recurse -Include *.ps1) {
    $errors = $null; $tokens = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    Assert-Equal (@($errors).Count) 0 "$($f.Name) parses"
    $bad = @([System.IO.File]::ReadAllBytes($f.FullName) | Where-Object { $_ -gt 127 }).Count
    Assert-Equal $bad 0 "$($f.Name) is ASCII (5.1 would misread anything else)"
}

Write-Host 'Theme conversion'
$base = @'
; Custom theme
[Theme]
DisplayName=My theme
ThemeId={11111111-2222-3333-4444-555555555555}

[Control Panel\Cursors]
Arrow=%SystemRoot%\cursors\mine.cur

[Control Panel\Desktop]
Wallpaper=C:\old.jpg
Wallpaper0=C:\second.jpg
MultimonBackgrounds=1
TileWallpaper=0
WallpaperStyle=2

[Slideshow]
Interval=1800000
ImagesRootPath=C:\pics

[VisualStyles]
Path=%SystemRoot%\resources\themes\Aero\Aero.msstyles
AutoColorization=1
ColorizationColor=0XC40078D7
SystemMode=Light
AppMode=Light

[MasterThemeSelector]
MTSM=RJSPBS
'@
$t = ConvertTo-GlassyTheme $base 'C:\new.jpg' 'Dark' '1F9FB3'
Assert-Equal (Get-IniValue $t 'Theme' 'DisplayName') 'Glassy Dark' 'name'
Assert-Equal (Get-IniValue $t 'Theme' 'ThemeId') '' 'theme id dropped'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'Wallpaper') 'C:\new.jpg' 'wallpaper'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'Wallpaper0') '' 'per-monitor wallpaper dropped'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'MultimonBackgrounds') '0' 'one wallpaper for all monitors'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'WallpaperStyle') '10' 'wallpaper fills the screen'
Assert-Equal ($t -match 'Slideshow|ImagesRootPath') 'False' 'slideshow dropped'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'ColorizationColor') '0XC41F9FB3' 'accent colour'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'AutoColorization') '0' 'accent is not taken from the wallpaper'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'SystemMode') 'Dark' 'system mode'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'AppMode') 'Dark' 'app mode'
Assert-Equal (Get-IniValue $t 'Control Panel\Cursors' 'Arrow') '%SystemRoot%\cursors\mine.cur' 'cursors kept'
Assert-Equal (Get-IniValue $t 'MasterThemeSelector' 'MTSM') 'RJSPBS' 'theme marker kept'
Assert-Equal (ConvertTo-GlassyTheme $t 'C:\new.jpg' 'Dark' '1F9FB3') $t 'converting twice changes nothing'
$min = ConvertTo-GlassyTheme "[Theme]`r`n" 'C:\n.jpg' 'Light' '007E94'
Assert-Equal (Get-IniValue $min 'VisualStyles' 'AppMode') 'Light' 'missing sections are added'

Write-Host 'Applying without Settings'
$look = Get-ThemeLook $t
Assert-Equal "$($look.AppMode) $($look.SystemMode) $($look.Accent) $($look.AutoAccent) $($look.Wallpaper) $($look.Position) $($look.Managed)" 'Dark Dark 1F9FB3 False C:\new.jpg 4 False' 'look of the Glassy theme'
$look = Get-ThemeLook $base
Assert-Equal "$($look.Accent) $($look.AutoAccent) $($look.Position) $($look.Managed)" '0078D7 True 2 True' 'look of a slideshow theme'
Assert-Equal (Get-WallpaperPosition '0' '1') 1 'tiled wallpaper'
$palette = Get-AccentPalette '1F9FB3'
Assert-Equal $palette.Count 32 'palette size'
Assert-Equal ($palette[12..15] -join ' ') '31 159 179 0' 'palette contains the accent colour'
Assert-Equal (ConvertTo-Dword 'FFB39F1F') -5005537 'DWORD above 0x7FFFFFFF'
$opens = @(Get-ChildItem $repo -Recurse -Include *.ps1 -Exclude run.ps1 | Select-String 'Start-Process.*(\.theme|\$theme|previousTheme)|ms-settings:|control\.exe')
Assert-Equal $opens.Count 0 'nothing opens the Settings window'

Write-Host 'Reopening Control Panel pages'
$script:log = @()
function New-TestWindow([string]$Path) {
    $w = [pscustomobject]@{ Document = [pscustomobject]@{ Folder = [pscustomobject]@{ Self = [pscustomobject]@{ Path = $Path } } } }
    return ($w | Add-Member -MemberType ScriptMethod -Name Quit -Value { $script:log += 'quit' } -PassThru)
}
$programs = '::{26EE0668-A00A-44D7-9371-BEB064C98683}\0\::{7B81BE6A-CE2B-4676-A29E-EB907A5126C5}'
function Get-ShellWindow { return @((New-TestWindow 'C:\Users'), (New-TestWindow $programs), [pscustomobject]@{ Document = $null }, (New-TestWindow '::{20D04FE0-3AEA-1069-A2D8-08002B30309D}')) }
function Open-ShellPath([string]$Path) { $script:log += "open $Path" }
Update-ControlPanelWindow | Out-Null
Assert-Equal ($script:log -join '; ') "quit; open $programs" 'only Control Panel pages are reopened'

Write-Host 'File encoding'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$umlaut = 'Wallpaper=C:\Users\J' + [char]0xFC + 'rgen\a.jpg'
foreach ($text in 'Wallpaper=C:\a.jpg', $umlaut) { Write-IniFile $tmp $text; Assert-Equal (Read-IniFile $tmp) $text "round trip ($($text.Length) characters)" }
Remove-Item $tmp

Write-Host 'Data files'
$mods = Read-JsonFile (Join-Path $repo 'windhawk/mods.json')
Assert-Equal (@($mods.mods | Select-Object -ExpandProperty id -Unique).Count) (@($mods.mods).Count) 'mod ids are unique'
Assert-Equal ($mods.windhawk.sha256 -match '^[0-9a-f]{64}$') 'True' 'checksum format'
$term = Read-JsonFile (Join-Path $repo 'terminal/glassy.json')
$names = @($term.schemes | ForEach-Object { $_.name })
foreach ($p in $term.profiles) { foreach ($n in $p.colorScheme.dark, $p.colorScheme.light) { if ($names -notcontains $n) { Assert-Equal $n 'a defined scheme' 'terminal profile' } } }
$need = 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white', 'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan', 'brightWhite'
foreach ($s in $term.schemes) { Assert-Equal (@($need | Where-Object { -not $s.PSObject.Properties[$_] }).Count) 0 "$($s.name) has all 16 colours" }

Write-Host ''
if ($script:failures) { Write-Host "$($script:failures) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All passed' -ForegroundColor Green
